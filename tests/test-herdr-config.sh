#!/usr/bin/env bash
# ==============================================================================
# Tests for centralized Herdr configuration & agent integrations (Step 1.3b)
# ==============================================================================
# Ensures:
# - devcontainer.json no longer overrides HERDR_CONFIG_PATH to a workspace-local
#   .local/herdr/herdr.toml file or creates .local/herdr.
# - dotbot.yaml links ~/.config/herdr/config.toml to terminal/herdr/config.toml.
# - post-create.sh installs Herdr's pi and antigravity-cli integrations cleanly
#   even when ~/.gemini/config/hooks.json is a read-only symlink.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DEVCONTAINER_JSON="${REPO_ROOT}/.devcontainer/devcontainer.json"
DOTBOT_YAML="${REPO_ROOT}/.devcontainer/dotbot.yaml"
POST_CREATE="${REPO_ROOT}/.devcontainer/scripts/post-create.sh"

mkdir -p "${REPO_ROOT}/tmp"
TEST_TMP="$(mktemp -d "${REPO_ROOT}/tmp/herdr-config-test.XXXXXX")"
trap 'rm -rf "${TEST_TMP}"' EXIT

PASS_COUNT=0
FAIL_COUNT=0

pass() {
    echo "PASS: $1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    echo "FAIL: $1" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

# 1. devcontainer.json must be valid JSON
if jq empty "${DEVCONTAINER_JSON}" >/dev/null 2>&1; then
    pass "devcontainer.json is valid JSON"
else
    fail "devcontainer.json is invalid JSON"
fi

# 2. HERDR_CONFIG_PATH must not be set in containerEnv
if jq -e '.containerEnv | has("HERDR_CONFIG_PATH")' "${DEVCONTAINER_JSON}" >/dev/null 2>&1; then
    fail "containerEnv still sets HERDR_CONFIG_PATH"
else
    pass "containerEnv does not override HERDR_CONFIG_PATH"
fi

# 3. initializeCommand must not create unused .local/herdr directory
init_cmd="$(jq -r '.initializeCommand // ""' "${DEVCONTAINER_JSON}")"
if [[ "${init_cmd}" == *".local/herdr"* ]]; then
    fail "initializeCommand still creates unused .local/herdr directory"
else
    pass "initializeCommand does not create .local/herdr"
fi

# 4. Named volume for ~/.config/herdr remains configured
if jq -e '.mounts[] | select(contains("target=/home/vscode/.config/herdr,type=volume"))' "${DEVCONTAINER_JSON}" >/dev/null 2>&1; then
    pass "named Docker volume mount for /home/vscode/.config/herdr is preserved"
else
    fail "named Docker volume mount for /home/vscode/.config/herdr is missing"
fi

# 5. dotbot.yaml keeps the central Herdr config symlink
if grep -qE '^[[:space:]]*~/.config/herdr/config\.toml:[[:space:]]*terminal/herdr/config\.toml$' "${DOTBOT_YAML}"; then
    pass "dotbot.yaml links ~/.config/herdr/config.toml to terminal/herdr/config.toml"
else
    fail "dotbot.yaml is missing the central Herdr config symlink"
fi

# 6. post-create.sh defines install_herdr_integrations and guards main execution
if bash -n "${POST_CREATE}" \
    && grep -qE '^install_herdr_integrations\(\)' "${POST_CREATE}" \
    && grep -qE '^[[:space:]]*install_herdr_integrations$' "${POST_CREATE}" \
    && grep -q 'BASH_SOURCE\[0\]' "${POST_CREATE}"; then
    pass "post-create.sh defines and invokes install_herdr_integrations"

    # 7. Behavioral test: install_herdr_integrations installs pi + antigravity-cli
    # cleanly even when ~/.gemini/config/hooks.json is a read-only symlink.
    fake_home="${TEST_TMP}/home"
    mkdir -p "${fake_home}/.pi/agent/extensions" "${fake_home}/.gemini/config"
    ln -s /opt/dev-configs/agentic/.gemini/config/hooks.json "${fake_home}/.gemini/config/hooks.json"

    if (
        # shellcheck source=/dev/null
        source "${POST_CREATE}"
        HOME="${fake_home}" install_herdr_integrations >/dev/null 2>&1
    ); then
        status_out="$(HOME="${fake_home}" herdr integration status 2>&1 || true)"
        hooks_target="$(readlink "${fake_home}/.gemini/config/hooks.json" 2>/dev/null || true)"
        if [[ "${status_out}" == *"pi: current"* ]] \
            && [[ "${status_out}" == *"antigravity-cli: current"* ]] \
            && [[ -x "${fake_home}/.gemini/config/hooks/herdr-agent-state.sh" ]] \
            && [[ "${hooks_target}" == "/opt/dev-configs/agentic/.gemini/config/hooks.json" ]]; then
            pass "install_herdr_integrations installs current pi & antigravity-cli integrations while preserving read-only hooks.json symlink"
        else
            fail "unexpected integration state: status='${status_out}', hooks_target='${hooks_target}'"
        fi
    else
        fail "install_herdr_integrations failed with read-only hooks.json symlink"
    fi
else
    fail "post-create.sh does not define and invoke install_herdr_integrations safely"
fi

echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[[ "${FAIL_COUNT}" -eq 0 ]]
