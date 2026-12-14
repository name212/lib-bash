#!/usr/bin/env bash

set -Eeuo pipefail

__PRIVATE_TEST_YAML_RES="true"
__PRIVATE_TEST_YAML_TMP_DIR=""

# shellcheck disable=SC2329
# shellcheck disable=SC2317
function __cleanup_yaml_test_tmp() {
    local target="${__PRIVATE_TEST_YAML_TMP_DIR:-}"
    if [ -n "$target" ] && [ -d "$target" ]; then
        rm -rf "$target" || true
    fi
}
trap __cleanup_yaml_test_tmp EXIT SIGINT SIGTERM

function _yaml_test_fail() {
    local msg="$1"
    echo_error "FAIL: ${msg}"
    __PRIVATE_TEST_YAML_RES="false"
    return 0
}

function _yaml_test_ok() {
    local msg="$1"
    echo_info "OK: ${msg}"
    return 0
}

function _yaml_assert_str_eq() {
    local actual="$1"
    local expected="$2"
    local desc="$3"

    if [[ "$actual" == "$expected" ]]; then
        _yaml_test_ok "$desc"
    else
        _yaml_test_fail "${desc} (expected '${expected}', got '${actual}')"
    fi
    return 0
}

# shellcheck disable=SC2329
# shellcheck disable=SC2317
function _yaml_upper_transform() {
    local val="${1:-}"
    local key="${2:-}"
    if [ -n "$key" ]; then
        echo -n "${key}:${val^^}"
    else
        echo -n "${val^^}"
    fi
    return 0
}

function _run_yaml_valid_tests() {
    echo_green "Run 'yaml_check_valid' and 'yaml_check_valid_file' tests"

    local valid_yaml=$'name: app\nversion: "1.0.0"\n'
    local valid_json='{"name":"app","version":"1.0.0"}'
    local invalid_yaml=$'key: [unclosed\n  bad: : :'

    if yaml_check_valid "$valid_yaml" "valid yaml"; then
        _yaml_test_ok "yaml_check_valid accepts valid yaml"
    else
        _yaml_test_fail "yaml_check_valid rejected valid yaml"
    fi

    if yaml_check_valid "$valid_json" "valid json"; then
        _yaml_test_ok "yaml_check_valid accepts valid json"
    else
        _yaml_test_fail "yaml_check_valid rejected valid json"
    fi

    if yaml_check_valid "$invalid_yaml" "invalid yaml" 2> /dev/null; then
        _yaml_test_fail "yaml_check_valid accepted invalid yaml"
    else
        _yaml_test_ok "yaml_check_valid rejected invalid yaml"
    fi

    local valid_file="${__PRIVATE_TEST_YAML_TMP_DIR}/valid.yaml"
    local empty_file="${__PRIVATE_TEST_YAML_TMP_DIR}/empty.yaml"
    local missing_file="${__PRIVATE_TEST_YAML_TMP_DIR}/missing.yaml"

    printf '%s' "$valid_yaml" > "$valid_file"
    : > "$empty_file"

    if yaml_check_valid_file "$valid_file"; then
        _yaml_test_ok "yaml_check_valid_file accepts non-empty valid file"
    else
        _yaml_test_fail "yaml_check_valid_file rejected valid file"
    fi

    if yaml_check_valid_file "$empty_file" 2> /dev/null; then
        _yaml_test_fail "yaml_check_valid_file accepted empty file by default"
    else
        _yaml_test_ok "yaml_check_valid_file rejected empty file by default"
    fi

    if yaml_check_valid_file "$empty_file" "true"; then
        _yaml_test_ok "yaml_check_valid_file accepts empty file when allow_empty=true"
    else
        _yaml_test_fail "yaml_check_valid_file rejected empty file with allow_empty=true"
    fi

    if yaml_check_valid_file "$missing_file" "true" 2> /dev/null; then
        _yaml_test_fail "yaml_check_valid_file accepted missing file"
    else
        _yaml_test_ok "yaml_check_valid_file rejected missing file"
    fi
    return 0
}

function _run_yaml_extract_val_tests() {
    echo_green "Run 'yaml_extract_val' and 'yaml_extract_val_from_file' tests"

    local sample_yaml=$'version: "2.1"\nservices:\n  api:\n    image: nginx:alpine\nitems:\n  - name: first\n'
    local sample_file="${__PRIVATE_TEST_YAML_TMP_DIR}/vals.yaml"
    printf '%s' "$sample_yaml" > "$sample_file"

    local out=""
    if out="$(yaml_extract_val "$sample_yaml" "services.api.image")"; then
        _yaml_assert_str_eq "$out" "nginx:alpine" "yaml_extract_val nested path"
    else
        _yaml_test_fail "yaml_extract_val failed on valid nested path"
    fi

    if out="$(yaml_extract_val_from_file "$sample_file" "items[0].name")"; then
        _yaml_assert_str_eq "$out" "first" "yaml_extract_val_from_file array index path"
    else
        _yaml_test_fail "yaml_extract_val_from_file failed on valid path"
    fi

    if yaml_extract_val "$sample_yaml" "missing.key" > /dev/null 2>&1; then
        _yaml_test_fail "yaml_extract_val succeeded on missing key without OPTIONAL=true"
    else
        _yaml_test_ok "yaml_extract_val failed on missing key by default"
    fi

    out="sentinel"
    if out="$(OPTIONAL="true" yaml_extract_val "$sample_yaml" "missing.key")"; then
        _yaml_assert_str_eq "$out" "" "yaml_extract_val with OPTIONAL=true returns empty string"
    else
        _yaml_test_fail "yaml_extract_val with OPTIONAL=true failed on missing key"
    fi

    out="sentinel"
    if out="$(OPTIONAL="true" yaml_extract_val_from_file "$sample_file" "missing.key")"; then
        _yaml_assert_str_eq "$out" "" "yaml_extract_val_from_file with OPTIONAL=true returns empty string"
    else
        _yaml_test_fail "yaml_extract_val_from_file with OPTIONAL=true failed on missing key"
    fi
    return 0
}

function _run_yaml_extract_dict_tests() {
    echo_green "Run 'yaml_extract_key_val' and 'yaml_extract_key_val_from_file' tests"

    local kv_yaml=$'host: localhost\nport: "8080"\nwith_space: hello world\n'
    local kv_file="${__PRIVATE_TEST_YAML_TMP_DIR}/kv.yaml"
    local empty_kv_file="${__PRIVATE_TEST_YAML_TMP_DIR}/empty_kv.yaml"
    printf '%s' "$kv_yaml" > "$kv_file"
    : > "$empty_kv_file"

    local -A parsed_dict=()
    if yaml_extract_key_val "$kv_yaml" "parsed_dict"; then
        _yaml_assert_str_eq "${parsed_dict[host]:-}" "localhost" "yaml_extract_key_val host"
        _yaml_assert_str_eq "${parsed_dict[port]:-}" "8080" "yaml_extract_key_val port"
        _yaml_assert_str_eq "${parsed_dict[with_space]:-}" "hello world" "yaml_extract_key_val value with space"
    else
        _yaml_test_fail "yaml_extract_key_val failed on valid yaml"
    fi

    local -A transformed_dict=()
    if yaml_extract_key_val_from_file "$kv_file" "transformed_dict" "_yaml_upper_transform"; then
        _yaml_assert_str_eq "${transformed_dict[host]:-}" "host:LOCALHOST" "yaml_extract_key_val_from_file transform"
    else
        _yaml_test_fail "yaml_extract_key_val_from_file with transform failed"
    fi

    # shellcheck disable=SC2034
    local -A empty_obj_dict=()
    if yaml_extract_key_val "{}" "empty_obj_dict" 2> /dev/null; then
        _yaml_test_fail "yaml_extract_key_val succeeded on empty object without OPTIONAL=true"
    else
        _yaml_test_ok "yaml_extract_key_val failed on empty object by default"
    fi

    local -A opt_dict=()
    opt_dict["keep"]="preserved"
    if OPTIONAL="true" yaml_extract_key_val "{}" "opt_dict"; then
        _yaml_assert_str_eq "${#opt_dict[@]}" "1" "yaml_extract_key_val OPTIONAL=true leaves dict untouched"
        _yaml_assert_str_eq "${opt_dict[keep]:-}" "preserved" "yaml_extract_key_val OPTIONAL=true preserves existing key"
    else
        _yaml_test_fail "yaml_extract_key_val OPTIONAL=true failed on empty object"
    fi

    if CAN_EMPTY_YAML_FILE="true" yaml_extract_key_val_from_file "$empty_kv_file" "opt_dict"; then
        _yaml_assert_str_eq "${#opt_dict[@]}" "1" "yaml_extract_key_val_from_file CAN_EMPTY_YAML_FILE=true leaves dict untouched"
    else
        _yaml_test_fail "yaml_extract_key_val_from_file CAN_EMPTY_YAML_FILE=true failed"
    fi

    # shellcheck disable=SC2034
    local -a not_a_dict=()
    local ret_code="0"
    if yaml_extract_key_val "$kv_yaml" "not_a_dict" 2> /dev/null; then
        _yaml_test_fail "yaml_extract_key_val accepted indexed array instead of dict"
    else
        ret_code="$?"
        _yaml_assert_str_eq "$ret_code" "255" "yaml_extract_key_val returns 255 on non-dict dest"
    fi
    return 0
}

function _run_yaml_extract_array_tests() {
    echo_green "Run 'yaml_extract_array' and 'yaml_extract_array_from_file' tests"

    local arr_yaml=$'tags:\n  - alpha\n  - beta two\n  - gamma\nempty_list: []\n'
    local arr_file="${__PRIVATE_TEST_YAML_TMP_DIR}/arr.yaml"
    printf '%s' "$arr_yaml" > "$arr_file"

    local -a parsed_arr=()
    if yaml_extract_array "$arr_yaml" "tags" "parsed_arr"; then
        _yaml_assert_str_eq "${#parsed_arr[@]}" "3" "yaml_extract_array length"
        _yaml_assert_str_eq "${parsed_arr[0]:-}" "alpha" "yaml_extract_array elem 0"
        _yaml_assert_str_eq "${parsed_arr[1]:-}" "beta two" "yaml_extract_array elem 1 with space"
    else
        _yaml_test_fail "yaml_extract_array failed on valid yaml"
    fi

    local -a transformed_arr=()
    if yaml_extract_array_from_file "$arr_file" "tags" "transformed_arr" "_yaml_upper_transform"; then
        _yaml_assert_str_eq "${transformed_arr[2]:-}" "GAMMA" "yaml_extract_array_from_file transform"
    else
        _yaml_test_fail "yaml_extract_array_from_file with transform failed"
    fi

    if yaml_extract_array "$arr_yaml" "missing_list" "parsed_arr" 2> /dev/null; then
        _yaml_test_fail "yaml_extract_array succeeded on missing key without OPTIONAL=true"
    else
        _yaml_test_ok "yaml_extract_array failed on missing key by default"
    fi

    if yaml_extract_array "$arr_yaml" "empty_list" "parsed_arr" 2> /dev/null; then
        _yaml_test_fail "yaml_extract_array succeeded on empty list without OPTIONAL=true"
    else
        _yaml_test_ok "yaml_extract_array failed on empty list by default"
    fi

    local -a opt_arr=("existing")
    if OPTIONAL="true" yaml_extract_array "$arr_yaml" "missing_list" "opt_arr"; then
        _yaml_assert_str_eq "${#opt_arr[@]}" "1" "yaml_extract_array OPTIONAL=true leaves array untouched on missing key"
        _yaml_assert_str_eq "${opt_arr[0]:-}" "existing" "yaml_extract_array OPTIONAL=true preserves existing item"
    else
        _yaml_test_fail "yaml_extract_array OPTIONAL=true failed on missing key"
    fi

    if OPTIONAL="true" yaml_extract_array_from_file "$arr_file" "empty_list" "opt_arr"; then
        _yaml_assert_str_eq "${#opt_arr[@]}" "1" "yaml_extract_array_from_file OPTIONAL=true leaves array untouched on empty list"
    else
        _yaml_test_fail "yaml_extract_array_from_file OPTIONAL=true failed on empty list"
    fi

    # shellcheck disable=SC2034
    local -A not_an_arr=()
    local ret_code="0"
    if yaml_extract_array "$arr_yaml" "tags" "not_an_arr" 2> /dev/null; then
        _yaml_test_fail "yaml_extract_array accepted associative array instead of indexed array"
    else
        ret_code="$?"
        _yaml_assert_str_eq "$ret_code" "255" "yaml_extract_array returns 255 on non-array dest"
    fi
    return 0
}

function _run_yaml_set_and_delete_tests() {
    echo_green "Run 'yaml_set_key', 'yaml_set_key_in_file', 'yaml_delete_key', 'yaml_delete_key_in_file' tests"

    local base_yaml=$'app:\n  name: demo\n  replicas: 1\n'
    local updated_yaml=""
    if updated_yaml="$(yaml_set_key "$base_yaml" "app.replicas" "3" "num")"; then
        local replicas=""
        replicas="$(yaml_extract_val "$updated_yaml" "app.replicas")"
        _yaml_assert_str_eq "$replicas" "3" "yaml_set_key numeric value"
    else
        _yaml_test_fail "yaml_set_key numeric value failed"
    fi

    if updated_yaml="$(yaml_set_key "$updated_yaml" "app.enabled" "true" "bool")"; then
        local enabled=""
        enabled="$(yaml_extract_val "$updated_yaml" "app.enabled")"
        _yaml_assert_str_eq "$enabled" "true" "yaml_set_key boolean value"
    else
        _yaml_test_fail "yaml_set_key boolean value failed"
    fi

    if updated_yaml="$(yaml_set_key "$updated_yaml" "app.nullable" "" "null")"; then
        if yaml_extract_val "$updated_yaml" "app.nullable" > /dev/null 2>&1; then
            _yaml_test_fail "yaml_set_key null value should cause non-optional extract to fail"
        else
            _yaml_test_ok "yaml_set_key null value stored null properly"
        fi
    else
        _yaml_test_fail "yaml_set_key null value failed"
    fi

    local json_out=""
    if json_out="$(AS_JSON="true" yaml_set_key '{"a":1}' "b" "two" "str")"; then
        local b_val=""
        b_val="$(yaml_extract_val "$json_out" "b")"
        _yaml_assert_str_eq "$b_val" "two" "yaml_set_key with AS_JSON=true"
    else
        _yaml_test_fail "yaml_set_key with AS_JSON=true failed"
    fi

    if yaml_set_key "$base_yaml" "app.replicas" "not_a_num" "num" > /dev/null 2>&1; then
        _yaml_test_fail "yaml_set_key accepted invalid number"
    else
        _yaml_test_ok "yaml_set_key rejected invalid number"
    fi

    local new_nested_file="${__PRIVATE_TEST_YAML_TMP_DIR}/nested/dir/created.yaml"
    if yaml_set_key_in_file "$new_nested_file" "service.host" "127.0.0.1" "str"; then
        local host_val=""
        host_val="$(yaml_extract_val_from_file "$new_nested_file" "service.host")"
        _yaml_assert_str_eq "$host_val" "127.0.0.1" "yaml_set_key_in_file creates missing file and parent dirs"
    else
        _yaml_test_fail "yaml_set_key_in_file failed to create missing file"
    fi

    local empty_target_file="${__PRIVATE_TEST_YAML_TMP_DIR}/empty_target.yaml"
    : > "$empty_target_file"
    if yaml_set_key_in_file "$empty_target_file" "init.flag" "true" "bool"; then
        local flag_val=""
        flag_val="$(yaml_extract_val_from_file "$empty_target_file" "init.flag")"
        _yaml_assert_str_eq "$flag_val" "true" "yaml_set_key_in_file initializes empty file"
    else
        _yaml_test_fail "yaml_set_key_in_file failed on empty file"
    fi

    local deleted_yaml=""
    if deleted_yaml="$(yaml_delete_key "$updated_yaml" "app.enabled")"; then
        if yaml_extract_val "$deleted_yaml" "app.enabled" > /dev/null 2>&1; then
            _yaml_test_fail "yaml_delete_key did not remove key"
        else
            _yaml_test_ok "yaml_delete_key removed key"
        fi
    else
        _yaml_test_fail "yaml_delete_key failed"
    fi

    if yaml_delete_key_in_file "$new_nested_file" "service.host"; then
        if yaml_extract_val_from_file "$new_nested_file" "service.host" > /dev/null 2>&1; then
            _yaml_test_fail "yaml_delete_key_in_file did not remove key"
        else
            _yaml_test_ok "yaml_delete_key_in_file removed key in-place"
        fi
    else
        _yaml_test_fail "yaml_delete_key_in_file failed"
    fi
    return 0
}

if ! command -v "${YQ_BIN:-yq}" > /dev/null 2>&1; then
    echo_warn "SKIP: yq binary not found, skipping yaml tests"
    exit 0
fi

__PRIVATE_TEST_YAML_TMP_DIR="$(mktemp -d)"

_run_yaml_valid_tests
_run_yaml_extract_val_tests
_run_yaml_extract_dict_tests
_run_yaml_extract_array_tests
_run_yaml_set_and_delete_tests

if [[ "$__PRIVATE_TEST_YAML_RES" == "true" ]]; then
    echo_info "PASSED: yaml tests"
    exit 0
fi

echo_error "FAIL: yaml tests"
exit 1
