#!/usr/bin/env bash
# ==============================================================================
# Tests for .devcontainer/scripts/firewall-verbose.fish
# ==============================================================================
# Verifies interactive prompt display, atomic queue draining, opt-out via
# FIREWALL_VERBOSE=false, ANSI/control-character sanitization, symlink
# protection, flood capping, and Dockerfile installation wiring.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
HOOK_FILE="${REPO_ROOT}/.devcontainer/scripts/firewall-verbose.fish"
DOCKERFILE="${REPO_ROOT}/.devcontainer/Dockerfile"

mkdir -p "${REPO_ROOT}/tmp"
TEST_TMP="$(mktemp -d "${REPO_ROOT}/tmp/fw-fish-test.XXXXXX")"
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

# Helper to invoke the fish hook function against an isolated runtime directory.
run_hook() {
    local runtime_dir="$1"
    local verbose_val="${2:-true}"
    FIREWALL_RUNTIME_DIR="${runtime_dir}" \
    FIREWALL_VERBOSE="${verbose_val}" \
        fish --no-config -c "source '${HOOK_FILE}'; __firewall_display_blocks"
}

# 1. Hook file must exist and pass fish syntax check
if [[ -f "${HOOK_FILE}" ]] && fish -n "${HOOK_FILE}"; then
    pass "hook file exists and passes fish syntax check"
else
    fail "hook file missing or invalid fish syntax: ${HOOK_FILE}"
    echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
    exit 1
fi

# 2. Normal display and atomic drain of display-queue
dir_normal="${TEST_TMP}/normal"
mkdir -p "${dir_normal}"
printf '%s\n' "[FIREWALL] Blocked: 93.184.216.34:443 (example.com) TCP @ 12:00:00" \
    > "${dir_normal}/display-queue"
touch "${dir_normal}/queue.lock"

stderr_out="$(run_hook "${dir_normal}" true 2>&1 >/dev/null)"
if [[ "${stderr_out}" == *"[FIREWALL] Blocked: 93.184.216.34:443 (example.com) TCP @ 12:00:00"* ]] \
    && [[ ! -s "${dir_normal}/display-queue" ]]; then
    pass "displays blocked entry on stderr and clears display-queue"
else
    fail "expected blocked entry on stderr and empty queue, got: '${stderr_out}'"
fi

# 3. FIREWALL_VERBOSE=false suppresses output and leaves queue intact
dir_disabled="${TEST_TMP}/disabled"
mkdir -p "${dir_disabled}"
printf '%s\n' "[FIREWALL] Blocked: 1.2.3.4:443 (blocked.test) TCP @ 12:01:00" \
    > "${dir_disabled}/display-queue"
touch "${dir_disabled}/queue.lock"

stderr_disabled="$(run_hook "${dir_disabled}" false 2>&1 >/dev/null)"
if [[ -z "${stderr_disabled}" ]] && [[ -s "${dir_disabled}/display-queue" ]]; then
    pass "FIREWALL_VERBOSE=false suppresses output without clearing queue"
else
    fail "expected empty output and intact queue when disabled, got: '${stderr_disabled}'"
fi

# 4. Security: control characters and ANSI/OSC escape sequences are stripped
dir_inject="${TEST_TMP}/inject"
mkdir -p "${dir_inject}"
printf '[FIREWALL] Blocked: \033]52;c;cHduZWQ=\007\033[31m1.2.3.4:443\rFAKE\n' \
    > "${dir_inject}/display-queue"
touch "${dir_inject}/queue.lock"

# Strip only the hook's own outer yellow wrapper (\033[1;33m ... \033[0m)
# and verify no ESC, BEL, or CR characters remain in the payload.
raw_inject_out="$(run_hook "${dir_inject}" true 2>&1 >/dev/null)"
payload_only="${raw_inject_out#$'\033[1;33m'}"
payload_only="${payload_only%$'\033[0m'}"
if [[ "${payload_only}" != *$'\033'* ]] \
    && [[ "${payload_only}" != *$'\007'* ]] \
    && [[ "${payload_only}" != *$'\r'* ]] \
    && [[ "${payload_only}" == *"[FIREWALL] Blocked:"* ]]; then
    pass "strips ESC, BEL, and CR control sequences from untrusted queue lines"
else
    fail "unsanitized control characters leaked into terminal output"
fi

# 5. Security: refuses to read or truncate symlinked display-queue
dir_symlink="${TEST_TMP}/symlink"
mkdir -p "${dir_symlink}"
secret_file="${TEST_TMP}/secret.txt"
printf '%s\n' "TOP_SECRET_CONTENT" > "${secret_file}"
ln -s "${secret_file}" "${dir_symlink}/display-queue"
touch "${dir_symlink}/queue.lock"

symlink_out="$(run_hook "${dir_symlink}" true 2>&1 >/dev/null)"
if [[ -z "${symlink_out}" ]] && grep -q "TOP_SECRET_CONTENT" "${secret_file}"; then
    pass "refuses to read or truncate symlinked display-queue"
else
    fail "symlinked display-queue was followed or modified"
fi

# 6. Flood protection: caps output lines while still draining the queue
dir_flood="${TEST_TMP}/flood"
mkdir -p "${dir_flood}"
for i in $(seq 1 35); do
    printf '[FIREWALL] Blocked: 10.0.0.%d:443 (host%d.test) TCP @ 12:00:00\n' "$i" "$i"
done > "${dir_flood}/display-queue"
touch "${dir_flood}/queue.lock"

flood_out="$(run_hook "${dir_flood}" true 2>&1 >/dev/null)"
flood_lines="$(printf '%s\n' "${flood_out}" | wc -l)"
if [[ "${flood_lines}" -le 22 ]] \
    && [[ "${flood_out}" == *"15"* ]] \
    && [[ ! -s "${dir_flood}/display-queue" ]]; then
    pass "caps flooded queue output (<=22 lines) with truncation notice and drains queue"
else
    fail "expected capped flood output with truncation notice and drained queue (lines=${flood_lines})"
fi

# 7. Dockerfile installs firewall-verbose.fish into /etc/fish/conf.d as root-owned 0644
if grep -qE '^COPY --chown=root:root --chmod=0644 scripts/firewall-verbose\.fish /etc/fish/conf\.d/firewall-verbose\.fish$' "${DOCKERFILE}"; then
    pass "Dockerfile installs firewall-verbose.fish into /etc/fish/conf.d with root:root 0644"
else
    fail "Dockerfile does not install scripts/firewall-verbose.fish into /etc/fish/conf.d/firewall-verbose.fish"
fi

echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
[[ "${FAIL_COUNT}" -eq 0 ]]
