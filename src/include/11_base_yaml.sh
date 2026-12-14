#!/usr/bin/env bash

set -Eeuo pipefail

# Default transform callback that outputs the value unchanged.
#
#   Arguments:
#     $1 - Input value string.
#          Optional. Default: ""
#
#   Return errors:
#     0 - Always succeeds.
# shellcheck disable=SC2329
function __yaml_no_transform() {
    local val="${1:-}"
    echo -n "$val"
    return 0
}

# Resolve path to the yq binary and verify it is executable.
# Outputs the resolved binary path to stdout.
#
#   Arguments:
#     No arguments
#
#   Envs:
#     YQ_BIN=path - Optional custom path or command name for yq binary.
#                   Default: "yq"
#
#   Return errors:
#     1 - yq binary is not found or not executable.
# shellcheck disable=SC2329
function __yq_get_bin() {
    local yq_cmd="${YQ_BIN:-yq}"
    local yq_path=""

    if ! yq_path="$(command -v "$yq_cmd" 2> /dev/null)"; then
        echo_error "yq binary '${yq_cmd}' not found in PATH"
        return 1
    fi

    if [ ! -x "$yq_path" ]; then
        echo_error "yq binary '${yq_path}' is not executable"
        return 1
    fi

    echo -n "$yq_path"
    return 0
}

# Execute yq against a YAML/JSON content string passed via stdin.
#
#   Arguments:
#     $1 - YAML or JSON content string.
#          Required.
#     $... - Additional arguments forwarded directly to yq.
#            Optional.
#
#   Envs:
#     YQ_BIN=path - Optional custom path or command name for yq binary.
#
#   Return errors:
#     [1-254] - yq binary missing or yq command execution failed.
#     255 - Content argument is missing.
# shellcheck disable=SC2329
function __yq_run_content() {
    if [ "$#" -lt "1" ]; then
        echo_error "yaml content argument is required"
        return 255
    fi

    local content="$1"
    shift

    local yq_b=""
    if ! yq_b="$(__yq_get_bin)"; then
        return 1
    fi

    local ret_code="0"
    if printf '%s\n' "$content" | "$yq_b" "$@"; then
        return 0
    else
        ret_code="$?"
        return "$ret_code"
    fi
}

# Execute yq against a YAML/JSON file on disk.
#
#   Arguments:
#     $1 - Path to YAML or JSON file.
#          Required.
#     $... - Additional arguments forwarded directly to yq before the file path.
#            Optional.
#
#   Envs:
#     YQ_BIN=path - Optional custom path or command name for yq binary.
#
#   Return errors:
#     [1-254] - yq binary missing or yq command execution failed.
#     255 - File path argument is empty.
# shellcheck disable=SC2329
function __yq_run_file() {
    local yaml_file="${1:-}"
    if [ -z "$yaml_file" ]; then
        echo_error "yaml file path is empty"
        return 255
    fi
    shift

    local yq_b=""
    if ! yq_b="$(__yq_get_bin)"; then
        return 1
    fi

    local ret_code="0"
    if "$yq_b" "$@" "$yaml_file"; then
        return 0
    else
        ret_code="$?"
        return "$ret_code"
    fi
}

# Validate that a string contains syntactically valid YAML or JSON.
#
#   Arguments:
#     $1 - YAML or JSON content string.
#          Required.
#     $2 - Description or label used in error log messages.
#          Optional. Default: ""
#
#   Return errors:
#     1 - Content is not valid YAML/JSON.
#     255 - Content argument is missing.
# shellcheck disable=SC2329
function yaml_check_valid() {
    if [ "$#" -lt "1" ]; then
        echo_error "yaml content argument is required"
        return 255
    fi

    local content="$1"
    local desc="${2:-}"

    if ! __yq_run_content "$content" '.' > /dev/null; then
        echo_error "yaml ${desc} is invalid"
        return 1
    fi

    return 0
}

# Validate that a file exists and contains syntactically valid YAML or JSON.
#
#   Arguments:
#     $1 - Path to YAML or JSON file.
#          Required.
#     $2 - Allow empty file flag ("true" to treat an empty file as valid).
#          Optional. Default: ""
#
#   Return errors:
#     1 - File is missing, unexpectedly empty, or contains invalid YAML/JSON.
#     255 - File path argument is empty.
# shellcheck disable=SC2329
function yaml_check_valid_file() {
    local file_to_check="${1:-}"
    local can_empty_file="${2:-}"

    if [ -z "$file_to_check" ]; then
        echo_error "yaml file path is empty"
        return 255
    fi

    if [[ "$can_empty_file" == "true" ]]; then
        if [ ! -f "$file_to_check" ]; then
            echo_error "yaml file '${file_to_check}' not found"
            return 1
        fi
        if [ ! -s "$file_to_check" ]; then
            return 0
        fi
    else
        if [ ! -s "$file_to_check" ]; then
            echo_error "yaml file '${file_to_check}' not found or empty"
            return 1
        fi
    fi

    if ! __yq_run_file "$file_to_check" '.' > /dev/null; then
        echo_error "yaml file '${file_to_check}' is invalid"
        return 1
    fi

    return 0
}

# Extract a scalar value by key path from a YAML or JSON content string.
# Outputs the extracted value to stdout (or empty string when OPTIONAL=true and key is missing/null).
#
#   Arguments:
#     $1 - YAML or JSON content string.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "version", "services.api.image", "items[0].name").
#          Required.
#
#   Envs:
#     OPTIONAL=true - Return 0 and output empty string instead of failing when key is missing or null.
#
#   Return errors:
#     1 - Content is invalid YAML/JSON, key is missing/null (unless OPTIONAL=true), or extraction failed.
#     255 - Content argument is missing or key path is empty.
# shellcheck disable=SC2329
function yaml_extract_val() {
    if [ "$#" -lt "1" ]; then
        echo_error "yaml content argument is required"
        return 255
    fi

    local content="$1"
    local key_path="${2:-}"

    if [ -z "$key_path" ]; then
        echo_error "yaml key path is empty"
        return 255
    fi

    if ! yaml_check_valid "$content"; then
        echo_error "cannot extract val for key '${key_path}'"
        return 1
    fi

    local val=""
    if ! val="$(__yq_run_content "$content" -r ".${key_path}")"; then
        echo_error "cannot extract val for key '${key_path}'"
        return 1
    fi

    if [[ "$val" == "null" ]]; then
        if [[ "${OPTIONAL:-}" == "true" ]]; then
            return 0
        fi
        echo_error "key '${key_path}' is missing or null"
        return 1
    fi

    echo -n "$val"
    return 0
}

# Extract a scalar value by key path from a YAML or JSON file.
# Outputs the extracted value to stdout (or empty string when OPTIONAL=true and key is missing/null).
#
#   Arguments:
#     $1 - Path to YAML or JSON file.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "version", "services.api.image", "items[0].name").
#          Required.
#
#   Envs:
#     OPTIONAL=true - Return 0 and output empty string instead of failing when key is missing or null.
#
#   Return errors:
#     1 - File is missing/invalid YAML/JSON, key is missing/null (unless OPTIONAL=true), or extraction failed.
#     255 - File path or key path is empty.
# shellcheck disable=SC2329
function yaml_extract_val_from_file() {
    local file_path="${1:-}"
    local key_path="${2:-}"

    if [ -z "$file_path" ]; then
        echo_error "yaml file path is empty"
        return 255
    fi

    if [ -z "$key_path" ]; then
        echo_error "yaml key path is empty"
        return 255
    fi

    if ! yaml_check_valid_file "$file_path"; then
        echo_error "cannot extract val for key '${key_path}' from yaml file '${file_path}'"
        return 1
    fi

    local val=""
    if ! val="$(__yq_run_file "$file_path" -r ".${key_path}")"; then
        echo_error "cannot extract val for key '${key_path}' from yaml file '${file_path}'"
        return 1
    fi

    if [[ "$val" == "null" ]]; then
        if [[ "${OPTIONAL:-}" == "true" ]]; then
            return 0
        fi
        echo_error "key '${key_path}' is missing or null in yaml file '${file_path}'"
        return 1
    fi

    echo -n "$val"
    return 0
}

# Internal helper to extract top-level key-value pairs into a destination associative array.
# Do not call inside a subshell because the destination variable is mutated via nameref.
#
#   Arguments:
#     $1 - Runner function name ("__yq_run_content" or "__yq_run_file").
#          Required.
#     $2 - YAML/JSON content string or file path.
#          Required.
#     $3 - Name of destination associative array variable (declare -A).
#          Required.
#     $4 - Optional value transform callback function name.
#          Optional. Default: "__yaml_no_transform"
#          Arguments:
#            $1 - Extracted value string
#            $2 - Key string
#          Function can return next codes:
#            0 - Success; transformed value written to stdout.
#            [1-255] - Transform failed; abort extraction.
#
#   Envs:
#     OPTIONAL=true - Return 0 without modifying destination dict when document has no keys.
#
#   Return errors:
#     1 - Key or value extraction or transformation failed, or document has no keys (unless OPTIONAL=true).
#     255 - Invalid arguments, destination is not dict, or callback is undeclared.
# shellcheck disable=SC2329
function __yaml_extract_key_val() {
    local run_fun="${1:-}"
    local yaml_str_or_file="${2:-}"
    local dest_dict_name="${3:-}"
    local transform_vals_fun="${4:-}"

    if [ -z "$run_fun" ]; then
        echo_error "yaml runner function name is empty"
        return 255
    fi

    if ! is_dict_var "$dest_dict_name"; then
        echo_error "yaml kv dest dict name '${dest_dict_name}' is not dict"
        return 255
    fi

    if [ -z "$transform_vals_fun" ]; then
        transform_vals_fun="__yaml_no_transform"
    fi

    if ! is_function_declared "$transform_vals_fun"; then
        echo_error "yaml kv transform vals func '${transform_vals_fun}' is not declared"
        return 255
    fi

    local keys_raw=""
    if ! keys_raw="$("$run_fun" "$yaml_str_or_file" -r '. | keys[]')"; then
        echo_error "cannot extract keys from yaml"
        return 1
    fi

    local -a keys=()
    if [ -n "$keys_raw" ]; then
        readarray -t keys <<< "$keys_raw"
    fi

    if [ "${#keys[@]}" -eq "0" ]; then
        if [[ "${OPTIONAL:-}" == "true" ]]; then
            return 0
        fi
        echo_error "yaml document contains no keys"
        return 1
    fi

    local -n __yaml_extract_key_val_dest_dict="$dest_dict_name"
    local k=""
    for k in "${keys[@]}"; do
        local v_pat=".[\"${k}\"]"
        local v=""
        if ! v="$("$run_fun" "$yaml_str_or_file" -r "$v_pat")"; then
            echo_error "cannot extract value for key '${k}'"
            return 1
        fi
        if ! v="$("$transform_vals_fun" "$v" "$k")"; then
            echo_error "cannot transform value for key '${k}'"
            return 1
        fi
        __yaml_extract_key_val_dest_dict["$k"]="$v"
    done

    return 0
}

# Extract top-level key-value pairs from a YAML or JSON string into a Bash associative array.
# Do not call inside a subshell because the destination variable is mutated via nameref.
#
#   Arguments:
#     $1 - YAML or JSON content string.
#          Required.
#     $2 - Name of destination associative array variable (declare -A).
#          Required.
#     $3 - Value transform callback function name.
#          Optional. Default: "__yaml_no_transform"
#          Arguments:
#            $1 - Extracted value string
#            $2 - Key string
#          Function can return next codes:
#            0 - Success; transformed value written to stdout.
#            [1-255] - Transform failed; abort extraction.
#
#   Envs:
#     OPTIONAL=true - Return 0 without modifying destination dict when document has no keys.
#
#   Return errors:
#     1 - Content is invalid YAML/JSON, document has no keys (unless OPTIONAL=true), or extraction/transform failed.
#     255 - Invalid arguments, destination is not dict, or callback is undeclared.
# shellcheck disable=SC2329
function yaml_extract_key_val() {
    if [ "$#" -lt "1" ]; then
        echo_error "yaml content argument is required"
        return 255
    fi

    local content="$1"
    local dest_dict_name="${2:-}"
    local transform_vals_fun="${3:-}"

    if ! yaml_check_valid "$content"; then
        echo_error "cannot extract dict from yaml"
        return 1
    fi

    local ret_code="0"
    if __yaml_extract_key_val "__yq_run_content" "$content" "$dest_dict_name" "$transform_vals_fun"; then
        return 0
    else
        ret_code="$?"
        return "$ret_code"
    fi
}

# Extract top-level key-value pairs from a YAML or JSON file into a Bash associative array.
# Do not call inside a subshell because the destination variable is mutated via nameref.
#
#   Arguments:
#     $1 - Path to YAML or JSON file.
#          Required.
#     $2 - Name of destination associative array variable (declare -A).
#          Required.
#     $3 - Value transform callback function name.
#          Optional. Default: "__yaml_no_transform"
#          Arguments:
#            $1 - Extracted value string
#            $2 - Key string
#          Function can return next codes:
#            0 - Success; transformed value written to stdout.
#            [1-255] - Transform failed; abort extraction.
#
#   Envs:
#     CAN_EMPTY_YAML_FILE=true - Allow empty YAML/JSON file without error (dest dict remains untouched).
#     OPTIONAL=true - Return 0 without modifying destination dict when document has no keys.
#
#   Return errors:
#     1 - File is missing/invalid YAML/JSON, document has no keys (unless OPTIONAL=true), or extraction/transform failed.
#     255 - Invalid arguments, destination is not dict, or callback is undeclared.
# shellcheck disable=SC2329
function yaml_extract_key_val_from_file() {
    local file_path="${1:-}"
    local dest_dict_name="${2:-}"
    local transform_vals_fun="${3:-}"

    if [ -z "$file_path" ]; then
        echo_error "yaml file path is empty"
        return 255
    fi

    if ! yaml_check_valid_file "$file_path" "${CAN_EMPTY_YAML_FILE:-}"; then
        echo_error "cannot extract dict from yaml file '${file_path}'"
        return 1
    fi

    if [ ! -s "$file_path" ]; then
        return 0
    fi

    local ret_code="0"
    if __yaml_extract_key_val "__yq_run_file" "$file_path" "$dest_dict_name" "$transform_vals_fun"; then
        return 0
    else
        ret_code="$?"
        echo_error "cannot extract dict from yaml file '${file_path}'"
        return "$ret_code"
    fi
}

# Internal helper to extract array elements by key path into a destination indexed array.
# Do not call inside a subshell because the destination variable is mutated via nameref.
#
#   Arguments:
#     $1 - Runner function name ("__yq_run_content" or "__yq_run_file").
#          Required.
#     $2 - YAML/JSON content string or file path.
#          Required.
#     $3 - Key name or nested path without leading dot '.'.
#          Required.
#     $4 - Name of destination indexed array variable (declare -a).
#          Required.
#     $5 - Optional value transform callback function name.
#          Optional. Default: "__yaml_no_transform"
#          Arguments:
#            $1 - Extracted element value string
#          Function can return next codes:
#            0 - Success; transformed value written to stdout.
#            [1-255] - Transform failed; abort extraction.
#
#   Envs:
#     OPTIONAL=true - Return 0 without modifying destination array when key is missing, null, or empty array.
#
#   Return errors:
#     1 - Array extraction or transformation failed, or key is missing/empty (unless OPTIONAL=true).
#     255 - Invalid arguments, destination is not array, or callback is undeclared.
# shellcheck disable=SC2329
function __yaml_extract_array() {
    local run_fun="${1:-}"
    local yaml_str_or_file="${2:-}"
    local key_path="${3:-}"
    local dest_arr_name="${4:-}"
    local transform_vals_fun="${5:-}"

    if [ -z "$run_fun" ] || [ -z "$key_path" ]; then
        echo_error "yaml runner function or key path is empty"
        return 255
    fi

    if ! is_array_var "$dest_arr_name"; then
        echo_error "yaml array dest name '${dest_arr_name}' is not array"
        return 255
    fi

    if [ -z "$transform_vals_fun" ]; then
        transform_vals_fun="__yaml_no_transform"
    fi

    if ! is_function_declared "$transform_vals_fun"; then
        echo_error "yaml array transform vals func '${transform_vals_fun}' is not declared"
        return 255
    fi

    local key_type=""
    if ! key_type="$("$run_fun" "$yaml_str_or_file" -r ".${key_path} | type")"; then
        echo_error "cannot determine type for key '${key_path}'"
        return 1
    fi

    if [[ "$key_type" == "null" ]]; then
        if [[ "${OPTIONAL:-}" == "true" ]]; then
            return 0
        fi
        echo_error "array key '${key_path}' is missing or null"
        return 1
    fi

    local vals_raw=""
    if ! vals_raw="$("$run_fun" "$yaml_str_or_file" -r ".${key_path}[]")"; then
        echo_error "cannot extract array elements for key '${key_path}'"
        return 1
    fi

    local -a raw_items=()
    if [ -n "$vals_raw" ]; then
        readarray -t raw_items <<< "$vals_raw"
    fi

    if [ "${#raw_items[@]}" -eq "0" ]; then
        if [[ "${OPTIONAL:-}" == "true" ]]; then
            return 0
        fi
        echo_error "array for key '${key_path}' is empty"
        return 1
    fi

    local -n __yaml_extract_array_dest_arr="$dest_arr_name"
    local indx="-1"
    local v=""
    for v in "${raw_items[@]}"; do
        ((indx++)) || true
        if ! v="$("$transform_vals_fun" "$v")"; then
            echo_error "cannot transform value for index ${indx}"
            return 1
        fi
        __yaml_extract_array_dest_arr["$indx"]="$v"
    done

    return 0
}

# Extract array elements by key path from a YAML or JSON string into a Bash indexed array.
# Do not call inside a subshell because the destination variable is mutated via nameref.
#
#   Arguments:
#     $1 - YAML or JSON content string.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "tags", "services.web.ports").
#          Required.
#     $3 - Name of destination indexed array variable (declare -a).
#          Required.
#     $4 - Value transform callback function name.
#          Optional. Default: "__yaml_no_transform"
#          Arguments:
#            $1 - Extracted element value string
#          Function can return next codes:
#            0 - Success; transformed value written to stdout.
#            [1-255] - Transform failed; abort extraction.
#
#   Envs:
#     OPTIONAL=true - Return 0 without modifying destination array when key is missing, null, or empty array.
#
#   Return errors:
#     1 - Content is invalid YAML/JSON, key is missing/empty (unless OPTIONAL=true), or extraction/transform failed.
#     255 - Invalid arguments, destination is not array, or callback is undeclared.
# shellcheck disable=SC2329
function yaml_extract_array() {
    if [ "$#" -lt "1" ]; then
        echo_error "yaml content argument is required"
        return 255
    fi

    local content="$1"
    local key_path="${2:-}"
    local dest_arr_name="${3:-}"
    local transform_vals_fun="${4:-}"

    if ! yaml_check_valid "$content"; then
        echo_error "cannot extract array val for key '${key_path}'"
        return 1
    fi

    local ret_code="0"
    if __yaml_extract_array "__yq_run_content" "$content" "$key_path" "$dest_arr_name" "$transform_vals_fun"; then
        return 0
    else
        ret_code="$?"
        echo_error "cannot extract array for key '${key_path}'"
        return "$ret_code"
    fi
}

# Extract array elements by key path from a YAML or JSON file into a Bash indexed array.
# Do not call inside a subshell because the destination variable is mutated via nameref.
#
#   Arguments:
#     $1 - Path to YAML or JSON file.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "tags", "services.web.ports").
#          Required.
#     $3 - Name of destination indexed array variable (declare -a).
#          Required.
#     $4 - Value transform callback function name.
#          Optional. Default: "__yaml_no_transform"
#          Arguments:
#            $1 - Extracted element value string
#          Function can return next codes:
#            0 - Success; transformed value written to stdout.
#            [1-255] - Transform failed; abort extraction.
#
#   Envs:
#     OPTIONAL=true - Return 0 without modifying destination array when key is missing, null, or empty array.
#
#   Return errors:
#     1 - File is missing/invalid YAML/JSON, key is missing/empty (unless OPTIONAL=true), or extraction/transform failed.
#     255 - Invalid arguments, destination is not array, or callback is undeclared.
# shellcheck disable=SC2329
function yaml_extract_array_from_file() {
    local file_path="${1:-}"
    local key_path="${2:-}"
    local dest_arr_name="${3:-}"
    local transform_vals_fun="${4:-}"

    if [ -z "$file_path" ]; then
        echo_error "yaml file path is empty"
        return 255
    fi

    if ! yaml_check_valid_file "$file_path"; then
        echo_error "cannot extract array val for key '${key_path}' from yaml file '${file_path}'"
        return 1
    fi

    local ret_code="0"
    if __yaml_extract_array "__yq_run_file" "$file_path" "$key_path" "$dest_arr_name" "$transform_vals_fun"; then
        return 0
    else
        ret_code="$?"
        echo_error "cannot extract array for key '${key_path}' from yaml file '${file_path}'"
        return "$ret_code"
    fi
}

# Build a yq assignment expression string for a given key path, value, and value type.
# Outputs the yq expression to stdout.
#
#   Arguments:
#     $1 - Key name or nested path without leading dot '.'.
#          Required.
#     $2 - Value to assign (ignored when type is "null").
#          Optional. Default: ""
#     $3 - Value type: "str", "num", "bool", "null", or "raw".
#          Optional. Default: "${YAML_SET_TYPE:-str}"
#
#   Envs:
#     YAML_SET_TYPE=type - Default value type when $3 is omitted ("str", "num", "bool", "null", "raw").
#
#   Return errors:
#     1 - Value does not match requested type or type is unknown.
#     255 - Key path is empty.
# shellcheck disable=SC2329
function __yaml_build_set_expr() {
    local key_path="${1:-}"
    local val="${2:-}"
    local val_type="${3:-${YAML_SET_TYPE:-str}}"

    if [ -z "$key_path" ]; then
        echo_error "yaml key path is empty"
        return 255
    fi

    case "$val_type" in
        str)
            echo -n ".${key_path} = strenv(__YQ_SET_STR_VAL)"
            return 0
            ;;
        num)
            if ! [[ "$val" =~ ^-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$ ]]; then
                echo_error "value '${val}' for key '${key_path}' is not valid number"
                return 1
            fi
            echo -n ".${key_path} = ${val}"
            return 0
            ;;
        bool)
            if [[ "$val" != "true" && "$val" != "false" ]]; then
                echo_error "value '${val}' for key '${key_path}' is not valid bool (expected true or false)"
                return 1
            fi
            echo -n ".${key_path} = ${val}"
            return 0
            ;;
        null)
            echo -n ".${key_path} = null"
            return 0
            ;;
        raw)
            if [ -z "$val" ]; then
                echo_error "raw value for key '${key_path}' cannot be empty"
                return 1
            fi
            echo -n ".${key_path} = ${val}"
            return 0
            ;;
        *)
            echo_error "unknown val type '${val_type}' for key '${key_path}' (supported: str, num, bool, null, raw)"
            return 1
            ;;
    esac
}

# Set a value by key path in a YAML or JSON content string.
# Outputs updated YAML (or JSON when AS_JSON is non-empty) to stdout.
#
#   Arguments:
#     $1 - YAML or JSON content string.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "version", "services.api.replicas").
#          Required.
#     $3 - Value to set (ignored if type is "null").
#          Optional. Default: ""
#     $4 - Value type: "str", "num", "bool", "null", or "raw" (yq expression).
#          Optional. Default: "${YAML_SET_TYPE:-str}"
#
#   Envs:
#     AS_JSON=true - Output result in JSON format instead of YAML.
#     YAML_SET_TYPE=type - Default value type ("str", "num", "bool", "null", "raw").
#
#   Return errors:
#     [1-254] - Content is invalid YAML/JSON, value type validation failed, or yq failed.
#     255 - Content argument is missing or key path is empty.
# shellcheck disable=SC2329
function yaml_set_key() {
    if [ "$#" -lt "2" ]; then
        echo_error "yaml content and key path arguments are required"
        return 255
    fi

    local content="$1"
    local key_path="$2"
    local val="${3:-}"
    local val_type="${4:-${YAML_SET_TYPE:-str}}"

    if [ -z "$key_path" ]; then
        echo_error "yaml key path is empty"
        return 255
    fi

    if ! yaml_check_valid "$content"; then
        echo_error "cannot set val for key '${key_path}'"
        return 1
    fi

    local expr=""
    if ! expr="$(__yaml_build_set_expr "$key_path" "$val" "$val_type")"; then
        return 1
    fi

    local -a yq_args=()
    if [ -n "${AS_JSON:-}" ]; then
        yq_args+=("-o=json")
    else
        yq_args+=("-o=yaml")
    fi

    export __YQ_SET_STR_VAL="$val"
    local ret_code="0"
    if __yq_run_content "$content" "${yq_args[@]}" "$expr"; then
        unset __YQ_SET_STR_VAL
        return 0
    else
        ret_code="$?"
        unset __YQ_SET_STR_VAL
        echo_error "cannot set val for key '${key_path}'"
        return "$ret_code"
    fi
}

# Set a value by key path in a YAML or JSON file in-place.
# Creates the file initialized with '{}' if it does not exist or is empty.
#
#   Arguments:
#     $1 - Path to YAML or JSON file.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "version", "services.api.replicas").
#          Required.
#     $3 - Value to set (ignored if type is "null").
#          Optional. Default: ""
#     $4 - Value type: "str", "num", "bool", "null", or "raw" (yq expression).
#          Optional. Default: "${YAML_SET_TYPE:-str}"
#
#   Envs:
#     AS_JSON=true - Keep file in JSON format instead of YAML.
#     YAML_SET_TYPE=type - Default value type ("str", "num", "bool", "null", "raw").
#
#   Return errors:
#     [1-254] - File creation failed, file is invalid YAML/JSON, value type validation failed, or yq failed.
#     255 - File path or key path is empty.
# shellcheck disable=SC2329
function yaml_set_key_in_file() {
    local file_path="${1:-}"
    local key_path="${2:-}"
    local val="${3:-}"
    local val_type="${4:-${YAML_SET_TYPE:-str}}"

    if [ -z "$file_path" ] || [ -z "$key_path" ]; then
        echo_error "yaml file path or key path is empty"
        return 255
    fi

    if [ ! -f "$file_path" ]; then
        local parent_dir=""
        parent_dir="$(dirname "$file_path")"
        if [ -n "$parent_dir" ] && [ ! -d "$parent_dir" ]; then
            if ! mkdir -p "$parent_dir"; then
                echo_error "cannot create parent directory '${parent_dir}' for yaml file '${file_path}'"
                return 1
            fi
        fi
        if ! touch "$file_path"; then
            echo_error "cannot create yaml file '${file_path}'"
            return 1
        fi
    fi

    if [ ! -s "$file_path" ]; then
        if ! printf '{}\n' > "$file_path"; then
            echo_error "cannot initialize empty yaml file '${file_path}'"
            return 1
        fi
    fi

    if ! yaml_check_valid_file "$file_path"; then
        echo_error "cannot set val for key '${key_path}' in yaml file '${file_path}'"
        return 1
    fi

    local expr=""
    if ! expr="$(__yaml_build_set_expr "$key_path" "$val" "$val_type")"; then
        return 1
    fi

    local -a yq_args=("-i")
    if [ -n "${AS_JSON:-}" ]; then
        yq_args+=("-o=json")
    else
        yq_args+=("-o=yaml")
    fi

    export __YQ_SET_STR_VAL="$val"
    local ret_code="0"
    if __yq_run_file "$file_path" "${yq_args[@]}" "$expr" > /dev/null; then
        unset __YQ_SET_STR_VAL
        return 0
    else
        ret_code="$?"
        unset __YQ_SET_STR_VAL
        echo_error "cannot set val for key '${key_path}' in yaml file '${file_path}'"
        return "$ret_code"
    fi
}

# Delete a key by key path from a YAML or JSON content string.
# Outputs updated YAML (or JSON when AS_JSON is non-empty) to stdout.
#
#   Arguments:
#     $1 - YAML or JSON content string.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "debug", "services.api.env").
#          Required.
#
#   Envs:
#     AS_JSON=true - Output result in JSON format instead of YAML.
#
#   Return errors:
#     [1-254] - Content is invalid YAML/JSON or yq deletion failed.
#     255 - Content argument is missing or key path is empty.
# shellcheck disable=SC2329
function yaml_delete_key() {
    if [ "$#" -lt "2" ]; then
        echo_error "yaml content and key path arguments are required"
        return 255
    fi

    local content="$1"
    local key_path="$2"

    if [ -z "$key_path" ]; then
        echo_error "yaml key path is empty"
        return 255
    fi

    if ! yaml_check_valid "$content"; then
        echo_error "cannot delete key '${key_path}'"
        return 1
    fi

    local -a yq_args=()
    if [ -n "${AS_JSON:-}" ]; then
        yq_args+=("-o=json")
    else
        yq_args+=("-o=yaml")
    fi

    local ret_code="0"
    if __yq_run_content "$content" "${yq_args[@]}" "del(.${key_path})"; then
        return 0
    else
        ret_code="$?"
        echo_error "cannot delete key '${key_path}'"
        return "$ret_code"
    fi
}

# Delete a key by key path from a YAML or JSON file in-place.
#
#   Arguments:
#     $1 - Path to YAML or JSON file.
#          Required.
#     $2 - Key name or nested path without leading dot '.' (e.g. "debug", "services.api.env").
#          Required.
#
#   Envs:
#     AS_JSON=true - Keep file in JSON format instead of YAML.
#
#   Return errors:
#     [1-254] - File is missing/invalid YAML/JSON or yq deletion failed.
#     255 - File path or key path is empty.
# shellcheck disable=SC2329
function yaml_delete_key_in_file() {
    local file_path="${1:-}"
    local key_path="${2:-}"

    if [ -z "$file_path" ] || [ -z "$key_path" ]; then
        echo_error "yaml file path or key path is empty"
        return 255
    fi

    if ! yaml_check_valid_file "$file_path"; then
        echo_error "cannot delete key '${key_path}' in yaml file '${file_path}'"
        return 1
    fi

    local -a yq_args=("-i")
    if [ -n "${AS_JSON:-}" ]; then
        yq_args+=("-o=json")
    else
        yq_args+=("-o=yaml")
    fi

    local ret_code="0"
    if __yq_run_file "$file_path" "${yq_args[@]}" "del(.${key_path})" > /dev/null; then
        return 0
    else
        ret_code="$?"
        echo_error "cannot delete key '${key_path}' in yaml file '${file_path}'"
        return "$ret_code"
    fi
}
