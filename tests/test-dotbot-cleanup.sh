#!/usr/bin/env bash
# ==============================================================================
# Tests for dotbot.yaml & post-create.sh cleanup (Step 1.3c)
# ==============================================================================
# Ensures removed opencode references and broken symlink entries are gone, and
# that every dev-configs link target in dotbot.yaml resolves cleanly.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOTBOT_YAML="${REPO_ROOT}/.devcontainer/dotbot.yaml"
POST_CREATE="${REPO_ROOT}/.devcontainer/scripts/post-create.sh"

mkdir -p "${REPO_ROOT}/tmp"
TEST_TMP="$(mktemp -d "${REPO_ROOT}/tmp/dotbot-cleanup-test.XXXXXX")"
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

# 1. No opencode leftovers in dotbot.yaml or post-create.sh
if grep -qi "opencode" "${DOTBOT_YAML}" "${POST_CREATE}"; then
    fail "found leftover opencode references in dotbot.yaml or post-create.sh"
else
    pass "no leftover opencode references in dotbot.yaml or post-create.sh"
fi

# 2. Broken pi-mcp.json link is removed from dotbot.yaml
if grep -q "pi-mcp\.json" "${DOTBOT_YAML}"; then
    fail "dotbot.yaml still references missing agentic/mcp/pi-mcp.json"
else
    pass "dotbot.yaml does not reference missing pi-mcp.json"
fi

# 3. Running dotbot in an isolated HOME produces no dangling symlinks into /opt/dev-configs
fake_home="${TEST_TMP}/home"
mkdir -p "${fake_home}"
if HOME="${fake_home}" dotbot -c "${DOTBOT_YAML}" -d /opt/dev-configs >/dev/null 2>&1; then
    broken_dev_config_links="$(
        find "${fake_home}" -xtype l -print0 2>/dev/null \
            | xargs -0 -r -I{} sh -c 't="$(readlink "$1")"; case "$t" in /opt/dev-configs/*) echo "$1 -> $t" ;; esac' _ {}
    )"
    if [[ -z "${broken_dev_config_links}" ]]; then
        pass "all dotbot symlinks targeting /opt/dev-configs resolve cleanly"
    else
        fail "found broken /opt/dev-configs symlinks: ${broken_dev_config_links}"
    fi
else
    fail "dotbot run failed in isolated HOME"
fi

# 4. dotbot replaces pre-existing regular files at managed config paths (force: true)
fake_home_force="${TEST_TMP}/home-force"
mkdir -p "${fake_home_force}/.gemini/config"
printf '%s\n' '{"temporary": true}' > "${fake_home_force}/.gemini/config/hooks.json"

if HOME="${fake_home_force}" dotbot -c "${DOTBOT_YAML}" -d /opt/dev-configs >/dev/null 2>&1; then
    hooks_target="$(readlink "${fake_home_force}/.gemini/config/hooks.json" 2>/dev/null || true)"
    if [[ "${hooks_target}" == "/opt/dev-configs/agentic/.gemini/config/hooks.json" ]]; then
        pass "dotbot force-relinks pre-existing regular file at ~/.gemini/config/hooks.json"
    else
        fail "expected ~/.gemini/config/hooks.json symlink after dotbot, got '${hooks_target}'"
    fi
else
    fail "dotbot failed when ~/.gemini/config/hooks.json already existed as a regular file"
fi

echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[[ "${FAIL_COUNT}" -eq 0 ]]
