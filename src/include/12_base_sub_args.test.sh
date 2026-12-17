#!/usr/bin/env bash

set -Eeuo pipefail

__PRIVATE_TEST_SUB_ARGS_RES="true"

function _sub_args_test_ok() {
    local msg="$1"
    echo_info "OK: ${msg}"
    return 0
}

function _sub_args_test_fail() {
    local msg="$1"
    echo_error "FAIL: ${msg}"
    __PRIVATE_TEST_SUB_ARGS_RES="false"
    return 0
}

function _sub_args_assert_str_eq() {
    local actual="$1"
    local expected="$2"
    local desc="$3"

    if [[ "$actual" == "$expected" ]]; then
        _sub_args_test_ok "$desc"
    else
        _sub_args_test_fail "${desc} (expected '${expected}', got '${actual}')"
    fi
    return 0
}

function _sub_args_assert_ret() {
    local expected_ret="$1"
    local desc="$2"
    shift
    shift

    local ret_code="0"
    if parse_arg_with_sub_args "$@" 2> /dev/null; then
        ret_code="0"
    else
        ret_code="$?"
    fi

    _sub_args_assert_str_eq "$ret_code" "$expected_ret" "$desc"
    return 0
}

# shellcheck disable=SC2329,SC2317
function _sub_args_upper_validator() {
    local val="${1:-}"
    local passed="${2:-}"

    if [[ "$passed" != "$CONST_ARG_PASSED" ]]; then
        echo -n ""
        return 0
    fi

    if [ -z "$val" ]; then
        return 1
    fi

    echo -n "${val^^}"
    return 0
}

function _run_sub_args_parse_happy_tests() {
    echo_green "Run 'parse_arg_with_sub_args' happy path tests"

    local sub_args_yaml=$'name:\n  dest_dict: t_users\n  is_dict_key: true\n  env: NAME\n  help: User name\nsudo:\n  dest_dict: t_sudo\n  env: SUDO\n  is_flag: true\n  default: "false"\n  help: Add to sudo\npassword:\n  dest_dict: t_pass\n  env: PASSWORD\n  validation: _sub_args_upper_validator\n  help: User password\nrole:\n  dest_dict: t_role\n  env: ROLE\n  default: user\n  help: User role\nno-pass:\n  dest_dict: t_nopass\n  env: NO_PASS\n  is_flag: true\n  help: Remove password\n'

    local -A t_users=()
    local -A t_sudo=()
    local -A t_pass=()
    local -A t_role=()
    local -A t_nopass=()
    local -a t_keys=()

    if parse_arg_with_sub_args "add-user" "ADD_USER" "$sub_args_yaml" "t_keys" \
        --add-user -- --name alice -- --sudo -- --password secret \
        --ignore-me skipped \
        --add-user -- --name bob -- --role admin -- --no-pass; then
        _sub_args_assert_str_eq "${#t_keys[@]}" "2" "CLI parse stores two keys"
        _sub_args_assert_str_eq "${t_keys[0]:-}" "alice" "CLI parse first key"
        _sub_args_assert_str_eq "${t_keys[1]:-}" "bob" "CLI parse second key"

        _sub_args_assert_str_eq "${t_users[alice]:-}" "alice" "CLI parse key arg value in dest dict"
        _sub_args_assert_str_eq "${t_users[bob]:-}" "bob" "CLI parse second key arg value in dest dict"

        _sub_args_assert_str_eq "${t_sudo[alice]:-}" "$CONST_FLAG_SET" "CLI parse passed flag set to CONST_FLAG_SET"
        _sub_args_assert_str_eq "${t_sudo[bob]:-}" "false" "CLI parse unset flag gets default"
        _sub_args_assert_str_eq "${t_nopass[alice]:-}" "" "CLI parse unset flag without default is empty"
        _sub_args_assert_str_eq "${t_nopass[bob]:-}" "$CONST_FLAG_SET" "CLI parse second flag set"

        _sub_args_assert_str_eq "${t_pass[alice]:-}" "SECRET" "CLI parse validator transforms value"
        _sub_args_assert_str_eq "${t_pass[bob]:-}" "" "CLI parse validator not passed returns empty"

        _sub_args_assert_str_eq "${t_role[alice]:-}" "user" "CLI parse unset value arg gets default"
        _sub_args_assert_str_eq "${t_role[bob]:-}" "admin" "CLI parse passed value arg"
    else
        _sub_args_test_fail "CLI parse happy path failed"
    fi

    t_users=()
    t_sudo=()
    t_pass=()
    t_role=()
    t_nopass=()
    t_keys=()

    export ADD_USER_0_NAME="eve"
    export ADD_USER_0_SUDO="$CONST_FLAG_SET"
    export ADD_USER_0_PASSWORD="envpass"
    export ADD_USER_0_NO_PASS="$CONST_FLAG_SET"
    export ADD_USER_1_NAME="frank"
    export ADD_USER_1_ROLE="guest"
    export ADD_USER_2_SUDO="$CONST_FLAG_SET"

    local env_ret_code="0"
    if parse_arg_with_sub_args "add-user" "ADD_USER" "$sub_args_yaml" "t_keys"; then
        env_ret_code="0"
    else
        env_ret_code="$?"
    fi

    unset ADD_USER_0_NAME || true
    unset ADD_USER_0_SUDO || true
    unset ADD_USER_0_PASSWORD || true
    unset ADD_USER_0_NO_PASS || true
    unset ADD_USER_1_NAME || true
    unset ADD_USER_1_ROLE || true
    unset ADD_USER_2_SUDO || true

    if [[ "$env_ret_code" == "0" ]]; then
        _sub_args_assert_str_eq "${#t_keys[@]}" "2" "Env parse stops on missing key env and stores two keys"
        _sub_args_assert_str_eq "${t_keys[0]:-}" "eve" "Env parse first key"
        _sub_args_assert_str_eq "${t_keys[1]:-}" "frank" "Env parse second key"

        _sub_args_assert_str_eq "${t_users[eve]:-}" "eve" "Env parse key arg value in dest dict"
        _sub_args_assert_str_eq "${t_sudo[eve]:-}" "$CONST_FLAG_SET" "Env parse flag set from env"
        _sub_args_assert_str_eq "${t_nopass[eve]:-}" "$CONST_FLAG_SET" "Env parse second flag set from env"
        _sub_args_assert_str_eq "${t_pass[eve]:-}" "ENVPASS" "Env parse validator transforms env value"
        _sub_args_assert_str_eq "${t_role[eve]:-}" "user" "Env parse unset value gets default"

        _sub_args_assert_str_eq "${t_sudo[frank]:-}" "false" "Env parse unset flag gets default"
        _sub_args_assert_str_eq "${t_nopass[frank]:-}" "" "Env parse unset flag without default is empty"
        _sub_args_assert_str_eq "${t_pass[frank]:-}" "" "Env parse unset validator arg is empty"
        _sub_args_assert_str_eq "${t_role[frank]:-}" "guest" "Env parse passed role value"
    else
        _sub_args_test_fail "Env parse happy path failed with code ${env_ret_code}"
    fi

    return 0
}

function _run_sub_args_parse_validation_tests() {
    echo_green "Run 'parse_arg_with_sub_args' validation and error tests"

    local -A t_users=()
    # shellcheck disable=SC2034
    local -A t_ok1=()
    # shellcheck disable=SC2034
    local -A t_ok2=()
    # shellcheck disable=SC2034
    local -a t_arr_not_dict=()
    # shellcheck disable=SC2034
    local -A t_not_arr=()
    local -a t_keys=()

    local valid_schema_yaml=$'name:\n  dest_dict: t_users\n  is_dict_key: true\n  env: NAME\n'

    _sub_args_assert_ret "255" "parse returns 255 when no args passed"
    _sub_args_assert_ret "255" "parse returns 255 when base arg name empty" "" "ADD_USER" "$valid_schema_yaml" "t_keys"
    _sub_args_assert_ret "255" "parse returns 255 when env prefix empty" "add-user" "" "$valid_schema_yaml" "t_keys"
    _sub_args_assert_ret "255" "parse returns 255 when yaml empty" "add-user" "ADD_USER" "" "t_keys"
    _sub_args_assert_ret "255" "parse returns 255 when dest keys not array" "add-user" "ADD_USER" "$valid_schema_yaml" "t_not_arr"
    _sub_args_assert_ret "255" "parse returns 255 on invalid yaml" "add-user" "ADD_USER" $'name: [unclosed\n  bad' "t_keys"
    _sub_args_assert_ret "255" "parse returns 255 on yaml list instead of dict" "add-user" "ADD_USER" $'- a\n- b\n' "t_keys"
    _sub_args_assert_ret "255" "parse returns 255 on empty yaml dict" "add-user" "ADD_USER" "{}" "t_keys"

    local zero_key_yaml=$'name:\n  dest_dict: t_ok1\n  env: NAME\n'
    _sub_args_assert_ret "255" "parse rejects yaml without is_dict_key=true" "add-user" "ADD_USER" "$zero_key_yaml" "t_keys"

    local two_keys_yaml=$'name:\n  dest_dict: t_ok1\n  is_dict_key: true\n  env: NAME\nother:\n  dest_dict: t_ok2\n  is_dict_key: true\n  env: OTHER\n'
    _sub_args_assert_ret "255" "parse rejects yaml with two is_dict_key=true sub-args" "add-user" "ADD_USER" "$two_keys_yaml" "t_keys"

    local key_flag_yaml=$'name:\n  dest_dict: t_ok1\n  is_dict_key: true\n  is_flag: true\n  env: NAME\n'
    _sub_args_assert_ret "255" "parse rejects is_dict_key=true that is flag" "add-user" "ADD_USER" "$key_flag_yaml" "t_keys"

    local no_dest_dict_yaml=$'name:\n  is_dict_key: true\n  env: NAME\n'
    _sub_args_assert_ret "255" "parse rejects sub-arg without dest_dict" "add-user" "ADD_USER" "$no_dest_dict_yaml" "t_keys"

    local dup_dest_dict_yaml=$'name:\n  dest_dict: t_ok1\n  is_dict_key: true\n  env: NAME\nother:\n  dest_dict: t_ok1\n  env: OTHER\n'
    _sub_args_assert_ret "255" "parse rejects duplicate dest_dict" "add-user" "ADD_USER" "$dup_dest_dict_yaml" "t_keys"

    local not_dict_dest_yaml=$'name:\n  dest_dict: t_arr_not_dict\n  is_dict_key: true\n  env: NAME\n'
    _sub_args_assert_ret "255" "parse rejects non-dict dest_dict" "add-user" "ADD_USER" "$not_dict_dest_yaml" "t_keys"

    local no_env_yaml=$'name:\n  dest_dict: t_ok1\n  is_dict_key: true\n'
    _sub_args_assert_ret "255" "parse rejects sub-arg without env" "add-user" "ADD_USER" "$no_env_yaml" "t_keys"

    local undeclared_validator_yaml=$'name:\n  dest_dict: t_ok1\n  is_dict_key: true\n  env: NAME\n  validation: _sub_args_no_such_validator\n'
    _sub_args_assert_ret "255" "parse rejects undeclared validation function" "add-user" "ADD_USER" "$undeclared_validator_yaml" "t_keys"

    local flag_validator_yaml=$'name:\n  dest_dict: t_ok1\n  is_dict_key: true\n  env: NAME\nsudo:\n  dest_dict: t_ok2\n  env: SUDO\n  is_flag: true\n  validation: _sub_args_no_such_validator\n'
    _sub_args_assert_ret "0" "parse skips validation check for flag sub-arg" "add-user" "ADD_USER" "$flag_validator_yaml" "t_keys" --add-user -- --name alice -- --sudo

    local bad_bool_yaml=$'name:\n  dest_dict: t_ok1\n  is_dict_key: true\n  env: NAME\n  is_flag: maybe\n'
    _sub_args_assert_ret "255" "parse rejects invalid boolean field" "add-user" "ADD_USER" "$bad_bool_yaml" "t_keys"

    return 0
}


function _run_sub_args_parse_error_tests() {
    echo_green "Run 'parse_arg_with_sub_args' parse error collection tests"

    local sub_args_yaml=$'name:\n  dest_dict: t_users\n  is_dict_key: true\n  env: NAME\nsudo:\n  dest_dict: t_sudo\n  env: SUDO\n  is_flag: true\n  default: "false"\npassword:\n  dest_dict: t_pass\n  env: PASSWORD\n  validation: _sub_args_upper_validator\n'

    local -A t_users=()
    local -A t_sudo=()
    local -A t_pass=()
    local -a t_keys=()

    t_users=()
    t_sudo=()
    t_pass=()
    t_keys=()
    _sub_args_assert_ret "1" "parse returns 1 when dict key value is missing" "add-user" "ADD_USER" "$sub_args_yaml" "t_keys" --add-user -- --sudo
    _sub_args_assert_str_eq "${#t_keys[@]}" "0" "parse does not store occurrence without key"

    t_users=()
    t_sudo=()
    t_pass=()
    t_keys=()
    _sub_args_assert_ret "1" "parse returns 1 on duplicate key" "add-user" "ADD_USER" "$sub_args_yaml" "t_keys" --add-user -- --name alice --add-user -- --name alice
    _sub_args_assert_str_eq "${#t_keys[@]}" "1" "parse stores only first occurrence of duplicate key"
    _sub_args_assert_str_eq "${t_keys[0]:-}" "alice" "parse duplicate test keeps first key"

    t_users=()
    t_sudo=()
    t_pass=()
    t_keys=("alice")
    _sub_args_assert_ret "1" "parse returns 1 when key already present in dest keys array" "add-user" "ADD_USER" "$sub_args_yaml" "t_keys" --add-user -- --name alice
    _sub_args_assert_str_eq "${#t_keys[@]}" "1" "parse does not duplicate key already in dest keys array"

    t_users=()
    t_sudo=()
    t_pass=()
    t_keys=()
    _sub_args_assert_ret "1" "parse returns 1 on unknown sub-argument" "add-user" "ADD_USER" "$sub_args_yaml" "t_keys" --add-user -- --name alice -- --unknown value

    t_users=()
    t_sudo=()
    t_pass=()
    t_keys=()
    _sub_args_assert_ret "1" "parse returns 1 when value sub-argument value is missing" "add-user" "ADD_USER" "$sub_args_yaml" "t_keys" --add-user -- --name
    _sub_args_assert_str_eq "${#t_keys[@]}" "0" "parse missing value test stores no key"

    t_users=()
    t_sudo=()
    t_pass=()
    t_keys=()
    _sub_args_assert_ret "1" "parse collects validation errors across multiple occurrences" "add-user" "ADD_USER" "$sub_args_yaml" "t_keys" \
        --add-user -- --name a -- --password "" \
        --add-user -- --name b -- --password ""
    _sub_args_assert_str_eq "${#t_keys[@]}" "2" "parse continues after validation error and processes second occurrence"
    _sub_args_assert_str_eq "${t_sudo[a]:-}" "" "parse does not fill defaults when errors exist"

    return 0
}

if ! command -v "${YQ_BIN:-yq}" > /dev/null 2>&1; then
    echo_warn "SKIP: yq binary not found, skipping sub-args tests"
    exit 0
fi

_run_sub_args_parse_happy_tests
_run_sub_args_parse_validation_tests
_run_sub_args_parse_error_tests

if [[ "$__PRIVATE_TEST_SUB_ARGS_RES" == "true" ]]; then
    echo_info "PASSED: sub-args tests"
    exit 0
fi

echo_error "FAIL: sub-args tests"
exit 1

