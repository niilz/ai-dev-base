#!/usr/bin/env bash
# ==============================================================================
# Tests for Dockerfile LuaLS ARM64 support, trash-cli, and resilient curl flags
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKERFILE="${REPO_ROOT}/.devcontainer/Dockerfile"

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

# 1. trash-cli is installed via apt-get
if grep -qE 'apt-get install.*\btrash-cli\b' "${DOCKERFILE}"; then
    pass "Dockerfile installs trash-cli via apt-get"
else
    fail "Dockerfile does not install trash-cli"
fi

# 2. LuaLS selects arm64 vs x64 dynamically (not hardcoded linux-x64)
if grep -q 'linux-x64\.tar\.gz' "${DOCKERFILE}"; then
    fail "Dockerfile still hardcodes linux-x64.tar.gz for Lua Language Server"
elif grep -q 'LUA_LS_ARCH="arm64"' "${DOCKERFILE}" \
    && grep -q 'linux-\${LUA_LS_ARCH}\.tar\.gz' "${DOCKERFILE}"; then
    pass "Dockerfile selects arm64/x64 dynamically for Lua Language Server"
else
    fail "Dockerfile does not dynamically select arm64/x64 for Lua Language Server"
fi

# 3. Every curl call in Dockerfile uses -fsSL and --retry 3 (no bare curl -sL / -sS)
bad_curls="$(grep -n 'curl ' "${DOCKERFILE}" | grep -v -- '-fsSL' || true)"
no_retry_curls="$(grep -n 'curl ' "${DOCKERFILE}" | grep -v -- '--retry 3' || true)"
if [[ -z "${bad_curls}" ]] && [[ -z "${no_retry_curls}" ]]; then
    pass "all curl commands use -fsSL and --retry 3"
else
    fail "found curl calls missing -fsSL or --retry 3: ${bad_curls} ${no_retry_curls}"
fi

# 4. Binary downloads emit explicit error logging on failure
if grep -q 'ERROR: Failed to download Neovim' "${DOCKERFILE}" \
    && grep -q 'ERROR: Failed to download Lua Language Server' "${DOCKERFILE}" \
    && grep -q 'ERROR: Failed to download JADX Headless MCP' "${DOCKERFILE}"; then
    pass "binary downloads emit explicit failure logs"
else
    fail "missing explicit failure log messages for binary downloads"
fi

echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[[ "${FAIL_COUNT}" -eq 0 ]]
