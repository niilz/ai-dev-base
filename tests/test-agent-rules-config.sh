#!/usr/bin/env bash
# ==============================================================================
# Tests for global agent rules wiring (Step 1.3a)
# ==============================================================================
# Ensures AGENTS.md is no longer linked into the project root ($PWD/AGENTS.md),
# that combined read-only rule files are built in Dockerfile under
# /opt/agent-rules/, and that dotbot succeeds cleanly even when a target project
# already has its own AGENTS.md file.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKERFILE="${REPO_ROOT}/.devcontainer/Dockerfile"
DOTBOT_YAML="${REPO_ROOT}/.devcontainer/dotbot.yaml"

mkdir -p "${REPO_ROOT}/tmp"
TEST_TMP="$(mktemp -d "${REPO_ROOT}/tmp/agent-rules-test.XXXXXX")"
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

# 1. dotbot.yaml must not touch $PWD/AGENTS.md
if grep -q '\$PWD/AGENTS\.md' "${DOTBOT_YAML}"; then
    fail "dotbot.yaml still links \$PWD/AGENTS.md into the project root"
else
    pass "dotbot.yaml does not link \$PWD/AGENTS.md"
fi

# 2. dotbot.yaml links global rules for pi, agy (gemini), and claude
if grep -qE '^[[:space:]]*~/.pi/agent/AGENTS\.md:[[:space:]]*agentic/AGENTS\.md$' "${DOTBOT_YAML}" \
    && grep -qE '^[[:space:]]*~/.gemini/GEMINI\.md:[[:space:]]*/opt/agent-rules/GEMINI\.md$' "${DOTBOT_YAML}" \
    && grep -qE '^[[:space:]]*~/.claude/CLAUDE\.md:[[:space:]]*/opt/agent-rules/CLAUDE\.md$' "${DOTBOT_YAML}"; then
    pass "dotbot.yaml maps global rules for pi, gemini, and claude"
else
    fail "dotbot.yaml is missing one or more global rule links (pi/gemini/claude)"
fi

# 3. Dockerfile builds combined /opt/agent-rules/{GEMINI,CLAUDE}.md
if grep -q '/opt/agent-rules/GEMINI\.md' "${DOCKERFILE}" \
    && grep -q '/opt/agent-rules/CLAUDE\.md' "${DOCKERFILE}" \
    && grep -q 'chmod 0644 /opt/agent-rules/GEMINI\.md /opt/agent-rules/CLAUDE\.md' "${DOCKERFILE}"; then
    pass "Dockerfile generates combined 0644 rule files under /opt/agent-rules/"
else
    fail "Dockerfile does not generate combined 0644 rule files under /opt/agent-rules/"
fi

# 4. Behavioral dotbot test in an isolated HOME and project with existing AGENTS.md
fake_home="${TEST_TMP}/home"
fake_proj="${TEST_TMP}/project"
mkdir -p "${fake_home}" "${fake_proj}"
printf '%s\n' "# Project-specific AGENTS.md" > "${fake_proj}/AGENTS.md"

if (cd "${fake_proj}" && HOME="${fake_home}" dotbot -c "${DOTBOT_YAML}" -d /opt/dev-configs >/dev/null 2>&1); then
    pass "dotbot succeeds when target project already has a regular AGENTS.md"
else
    fail "dotbot failed when target project already has a regular AGENTS.md"
fi

# Project-local AGENTS.md must remain a regular file with its original content
if [[ -f "${fake_proj}/AGENTS.md" ]] \
    && [[ ! -L "${fake_proj}/AGENTS.md" ]] \
    && grep -q "Project-specific AGENTS.md" "${fake_proj}/AGENTS.md"; then
    pass "pre-existing project AGENTS.md stays untouched"
else
    fail "pre-existing project AGENTS.md was modified or replaced"
fi

# Verify created symlink targets in isolated HOME
pi_target="$(readlink "${fake_home}/.pi/agent/AGENTS.md" 2>/dev/null || true)"
gemini_target="$(readlink "${fake_home}/.gemini/GEMINI.md" 2>/dev/null || true)"
claude_target="$(readlink "${fake_home}/.claude/CLAUDE.md" 2>/dev/null || true)"

if [[ "${pi_target}" == "/opt/dev-configs/agentic/AGENTS.md" ]] \
    && [[ "${gemini_target}" == "/opt/agent-rules/GEMINI.md" ]] \
    && [[ "${claude_target}" == "/opt/agent-rules/CLAUDE.md" ]]; then
    pass "dotbot created expected symlinks for pi, gemini, and claude"
else
    fail "unexpected symlink targets: pi='${pi_target}' gemini='${gemini_target}' claude='${claude_target}'"
fi

echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[[ "${FAIL_COUNT}" -eq 0 ]]
