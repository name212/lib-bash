#!/usr/bin/env bash

set -Eeuo pipefail

__PRIVATE_TEST_PKG_RES="true"
__PRIVATE_TEST_PKG_TMP_DIR=""
__PRIVATE_TEST_PKG_OLD_PATH="${PATH:-}"
__PRIVATE_TEST_PKG_OLD_ENGINE="${SYS_PACKAGES_ENGINE:-}"

# shellcheck disable=SC2329,SC2317
function __cleanup_pkg_test_tmp() {
    local target="${__PRIVATE_TEST_PKG_TMP_DIR:-}"
    if [ -n "$target" ] && [ -d "$target" ]; then
        rm -rf "$target" || true
    fi
    export PATH="$__PRIVATE_TEST_PKG_OLD_PATH"
    export SYS_PACKAGES_ENGINE="$__PRIVATE_TEST_PKG_OLD_ENGINE"
    unset FAKE_APT_NO_PACKAGES FAKE_APT_LOG || true
}
trap __cleanup_pkg_test_tmp EXIT SIGINT SIGTERM

function _pkg_test_ok() {
    local msg="$1"
    echo_info "OK: ${msg}"
    return 0
}

function _pkg_test_fail() {
    local msg="$1"
    echo_error "FAIL: ${msg}"
    __PRIVATE_TEST_PKG_RES="false"
    return 0
}

function _run_pkg_tests() {
    echo_green "Run 'pkg' tests"

    if ! __PRIVATE_TEST_PKG_TMP_DIR="$(mktemp -d)"; then
        __PRIVATE_TEST_PKG_TMP_DIR=""
        _pkg_test_fail "Cannot create temp dir"
        return 0
    fi

    local fake_bin_dir="${__PRIVATE_TEST_PKG_TMP_DIR}/bin"
    if ! mkdir -p "$fake_bin_dir"; then
        _pkg_test_fail "Cannot create fake bin dir"
        return 0
    fi

    cat > "${fake_bin_dir}/apt" <<'EOF'
#!/usr/bin/env bash
if [[ " $* " == *" -s "* || " $* " == *" --simulate "* ]]; then
    if [ "${FAKE_APT_NO_PACKAGES:-}" == "true" ]; then
        cat <<'OUT'
Reading package lists...
Building dependency tree...
Reading state information...
0 upgraded, 0 newly installed, 0 to remove and 0 not upgraded.
OUT
        exit 0
    fi

    cat <<'OUT'
Reading package lists...
Building dependency tree...
Reading state information...
The following packages will be REMOVED:
  libfoo1 libbar2
  libbaz3
0 upgraded, 0 newly installed, 3 to remove and 0 not upgraded.
OUT
    exit 0
fi

printf '%s\n' "$*" >> "${FAKE_APT_LOG}"
exit 0
EOF

    if ! chmod +x "${fake_bin_dir}/apt"; then
        _pkg_test_fail "Cannot chmod fake apt binary"
        return 0
    fi

    export PATH="${fake_bin_dir}:${__PRIVATE_TEST_PKG_OLD_PATH}"
    export FAKE_APT_LOG="${__PRIVATE_TEST_PKG_TMP_DIR}/apt.log"
    unset FAKE_APT_NO_PACKAGES || true

    local out=""
    if out="$(apk_get_autoremove_packages)"; then
        if [ -z "$out" ]; then
            _pkg_test_ok "apk_get_autoremove_packages returns empty output"
        else
            _pkg_test_fail "apk_get_autoremove_packages returned '${out}'"
        fi
    else
        _pkg_test_fail "apk_get_autoremove_packages failed"
    fi

    if apk_autoremove "$CONST_NOT_ASK_VAL"; then
        _pkg_test_ok "apk_autoremove returns success"
    else
        _pkg_test_fail "apk_autoremove failed"
    fi

    export SYS_PACKAGES_ENGINE="$SYS_PACKAGES_ENGINE_APK"
    if autoremove_packages "$CONST_NOT_ASK_VAL"; then
        _pkg_test_ok "autoremove_packages works with apk"
    else
        _pkg_test_fail "autoremove_packages failed with apk"
    fi

    export SYS_PACKAGES_ENGINE="$SYS_PACKAGES_ENGINE_APT"

    local expected_list=$'libfoo1\nlibbar2\nlibbaz3'
    if out="$(apt_get_autoremove_packages)"; then
        if [[ "$out" == "$expected_list" ]]; then
            _pkg_test_ok "apt_get_autoremove_packages parses packages"
        else
            _pkg_test_fail "apt_get_autoremove_packages returned '${out}'"
        fi
    else
        _pkg_test_fail "apt_get_autoremove_packages failed"
    fi

    : > "$FAKE_APT_LOG"
    if autoremove_packages "$CONST_NOT_ASK_VAL" 2> /dev/null; then
        if [[ "$(cat "$FAKE_APT_LOG")" == "autoremove -y" ]]; then
            _pkg_test_ok "autoremove_packages removes packages when not asking"
        else
            _pkg_test_fail "autoremove_packages called '$(cat "$FAKE_APT_LOG")'"
        fi
    else
        _pkg_test_fail "autoremove_packages with not-ask failed"
    fi

    : > "$FAKE_APT_LOG"
    if printf 'n\n' | autoremove_packages "$CONST_ASK_VAL" 2> /dev/null; then
        if [ ! -s "$FAKE_APT_LOG" ]; then
            _pkg_test_ok "autoremove_packages skips removal when disallowed"
        else
            _pkg_test_fail "autoremove_packages removed packages after disallow"
        fi
    else
        _pkg_test_fail "autoremove_packages failed after disallow"
    fi

    : > "$FAKE_APT_LOG"
    if printf 'y\n' | autoremove_packages "$CONST_ASK_VAL" 2> /dev/null; then
        if [[ "$(cat "$FAKE_APT_LOG")" == "autoremove -y" ]]; then
            _pkg_test_ok "autoremove_packages removes packages when allowed"
        else
            _pkg_test_fail "autoremove_packages called '$(cat "$FAKE_APT_LOG")' after allow"
        fi
    else
        _pkg_test_fail "autoremove_packages failed after allow"
    fi

    export FAKE_APT_NO_PACKAGES="true"
    : > "$FAKE_APT_LOG"
    if autoremove_packages "$CONST_NOT_ASK_VAL" 2> /dev/null; then
        if [ ! -s "$FAKE_APT_LOG" ]; then
            _pkg_test_ok "autoremove_packages does nothing when no packages found"
        else
            _pkg_test_fail "autoremove_packages removed packages when list is empty"
        fi
    else
        _pkg_test_fail "autoremove_packages failed when no packages found"
    fi

    return 0
}

_run_pkg_tests

if [[ "$__PRIVATE_TEST_PKG_RES" == "true" ]]; then
    echo_info "PASSED: pkg tests"
    exit 0
fi

echo_error "FAIL: pkg tests"
exit 1
