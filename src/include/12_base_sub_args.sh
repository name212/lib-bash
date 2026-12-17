#!/usr/bin/env bash

set -Eeuo pipefail

# Extract ordered sub-arg names from sub-args yaml description into indexed array.
#
#   Arguments:
#     $1 - YAML string describing sub-args as dict of sub-arg name -> object.
#          Required.
#     $2 - Name of destination indexed array variable (declare -a).
#          Required.
#     $3 - Description label used in error messages.
#          Optional. Default: "sub-args"
#
#   Return errors:
#     1 - YAML value extraction or splitting failed.
#     255 - Invalid arguments, destination is not array, yaml is invalid, not a dict, or empty.
# shellcheck disable=SC2329
function __sub_args_get_names() {
    local sub_args_yaml="${1:-}"
    local dest_arr_name="${2:-}"
    local desc="${3:-sub-args}"

    if [ -z "$sub_args_yaml" ]; then
        echo_error "sub-args yaml is empty for ${desc}"
        return 255
    fi

    if ! is_array_var "$dest_arr_name"; then
        echo_error "sub-args names destination '${dest_arr_name}' is not array"
        return 255
    fi

    if ! yaml_check_valid "$sub_args_yaml" "$desc"; then
        echo_error "sub-args yaml is invalid for ${desc}"
        return 255
    fi

    local yaml_type=""
    if ! yaml_type="$(yaml_extract_val "$sub_args_yaml" " | type")"; then
        echo_error "cannot determine yaml type for ${desc}"
        return 1
    fi

    if [[ "$yaml_type" != "!!map" ]] && [[ "$yaml_type" != "object" ]]; then
        echo_error "sub-args yaml for ${desc} should be dict, but got '${yaml_type}'"
        return 255
    fi

    local keys_raw=""
    if ! keys_raw="$(yaml_extract_val "$sub_args_yaml" " | keys[]")"; then
        echo_error "cannot extract sub-arg names for ${desc}"
        return 1
    fi

    local -a tmp_names=()
    if [ -n "$keys_raw" ]; then
        if ! split_by_new_line "tmp_names" "$keys_raw"; then
            echo_error "cannot split sub-arg names for ${desc}"
            return 1
        fi
    fi

    local -n __sub_args_get_names_dest_arr="$dest_arr_name"
    __sub_args_get_names_dest_arr=()

    local nm=""
    for nm in "${tmp_names[@]}"; do
        if [ -n "$nm" ]; then
            __sub_args_get_names_dest_arr+=("$nm")
        fi
    done

    if [ "${#__sub_args_get_names_dest_arr[@]}" -eq "0" ]; then
        echo_error "sub-args yaml for ${desc} contains no sub-args"
        return 255
    fi

    return 0
}

# Extract a field value for one sub-arg from sub-args yaml description.
# Missing or null fields are returned as empty string.
#
#   Arguments:
#     $1 - YAML string describing sub-args.
#          Required.
#     $2 - Sub-arg key name.
#          Required.
#     $3 - Field name to extract (e.g. "dest_dict", "env", "is_flag").
#          Required.
#
#   Envs:
#     OPTIONAL=true - Passed to yaml_extract_val to allow missing/null fields.
#
#   Return errors:
#     1 - Field extraction failed.
#     255 - Invalid arguments or yaml content error.
# shellcheck disable=SC2329
function __sub_args_get_field() {
    local sub_args_yaml="${1:-}"
    local sub_arg_name="${2:-}"
    local field_name="${3:-}"

    local field_val=""
    if ! field_val="$(OPTIONAL="true" yaml_extract_val "$sub_args_yaml" "[\"${sub_arg_name}\"].${field_name}")"; then
        echo_error "cannot extract field '${field_name}' for sub-arg '${sub_arg_name}'"
        return 1
    fi

    echo -n "$field_val"
    return 0
}

# Set a key-value pair in an associative array variable by name.
#
#   Arguments:
#     $1 - Name of destination associative array variable (declare -A).
#          Required.
#     $2 - Key string.
#          Required.
#     $3 - Value string.
#          Optional. Default: ""
#
#   Return errors:
#     0 - Always succeeds.
# shellcheck disable=SC2329
function __sub_args_dict_set() {
    local dict_name="${1:-}"
    local key="${2:-}"
    local val="${3:-}"

    local -n __sub_args_dict_set_ref="$dict_name"
    __sub_args_dict_set_ref["$key"]="$val"
    return 0
}

# Get a value by key from an associative array variable by name.
# Outputs an empty string when key is not present.
#
#   Arguments:
#     $1 - Name of associative array variable (declare -A).
#          Required.
#     $2 - Key string.
#          Required.
#
#   Return errors:
#     0 - Always succeeds.
# shellcheck disable=SC2329
function __sub_args_dict_get() {
    local dict_name="${1:-}"
    local key="${2:-}"

    local -n __sub_args_dict_get_ref="$dict_name"
    echo -n "${__sub_args_dict_get_ref[$key]:-}"
    return 0
}

# Validate sub-args yaml description schema and runtime dependencies.
# Checks that yaml is a non-empty dict, has exactly one non-flag `is_dict_key: true`
# sub-arg, all sub-args declare unique existing dict `dest_dict` and `env`, and
# validation callbacks (for non-flag sub-args) are declared.
#
#   Arguments:
#     $1 - YAML string describing sub-args as dict of sub-arg name -> object.
#          Required.
#     $2 - Description label used in error messages.
#          Optional. Default: "sub-args"
#
#   Return errors:
#     1 - Failed to extract yaml fields.
#     255 - Invalid yaml or sub-args schema.
# shellcheck disable=SC2329
function validate_arg_with_sub_args_yaml() {
    local sub_args_yaml="${1:-}"
    local desc="${2:-sub-args}"

    if [ -z "$sub_args_yaml" ]; then
        echo_error "sub-args yaml is empty for ${desc}"
        return 255
    fi

    if ! yaml_check_valid "$sub_args_yaml" "$desc"; then
        echo_error "sub-args yaml is invalid for ${desc}"
        return 255
    fi

    local -a sub_names=()
    if ! __sub_args_get_names "$sub_args_yaml" "sub_names" "$desc"; then
        return 255
    fi

    local failed="false"
    local dict_key_count="0"
    local -A seen_dest_dicts=()

    local sk=""
    for sk in "${sub_names[@]}"; do
        local dest_dict=""
        local is_dict_key=""
        local is_flag=""
        local env_name=""
        local validation=""

        if ! dest_dict="$(__sub_args_get_field "$sub_args_yaml" "$sk" "dest_dict")"; then
            return 1
        fi
        if ! is_dict_key="$(__sub_args_get_field "$sub_args_yaml" "$sk" "is_dict_key")"; then
            return 1
        fi
        if ! is_flag="$(__sub_args_get_field "$sub_args_yaml" "$sk" "is_flag")"; then
            return 1
        fi
        if ! env_name="$(__sub_args_get_field "$sub_args_yaml" "$sk" "env")"; then
            return 1
        fi
        if ! validation="$(__sub_args_get_field "$sub_args_yaml" "$sk" "validation")"; then
            return 1
        fi

        if [ -z "$dest_dict" ]; then
            echo_error "sub-arg '${sk}' for ${desc} has no dest_dict"
            failed="true"
        else
            if [[ -v seen_dest_dicts["$dest_dict"] ]]; then
                local prev_sk="${seen_dest_dicts[$dest_dict]}"
                echo_error "sub-arg '${sk}' for ${desc} uses dest_dict '${dest_dict}' already used by '${prev_sk}'"
                failed="true"
            else
                seen_dest_dicts["$dest_dict"]="$sk"
            fi

            if ! is_dict_var "$dest_dict"; then
                echo_error "dest_dict '${dest_dict}' for sub-arg '${sk}' in ${desc} is not dict"
                failed="true"
            fi
        fi

        if [ -z "$env_name" ]; then
            echo_error "sub-arg '${sk}' for ${desc} has no env"
            failed="true"
        fi

        if [ -n "$is_dict_key" ] && [[ "$is_dict_key" != "true" && "$is_dict_key" != "false" ]]; then
            echo_error "sub-arg '${sk}' for ${desc} has invalid is_dict_key '${is_dict_key}' (expected true or false)"
            failed="true"
        fi

        if [ -n "$is_flag" ] && [[ "$is_flag" != "true" && "$is_flag" != "false" ]]; then
            echo_error "sub-arg '${sk}' for ${desc} has invalid is_flag '${is_flag}' (expected true or false)"
            failed="true"
        fi

        if [[ "$is_dict_key" == "true" ]]; then
            ((dict_key_count++)) || true
            if [[ "$is_flag" == "true" ]]; then
                echo_error "sub-arg '${sk}' for ${desc} has is_dict_key=true and is_flag=true, but dict key cannot be flag"
                failed="true"
            fi
        fi

        if [[ "$is_flag" != "true" ]] && [ -n "$validation" ]; then
            if ! is_function_declared "$validation"; then
                echo_error "validation function '${validation}' for sub-arg '${sk}' in ${desc} is not declared"
                failed="true"
            fi
        fi
    done

    if [ "$dict_key_count" -ne "1" ]; then
        echo_error "sub-args yaml for ${desc} should contain exactly one sub-arg with is_dict_key=true, but found ${dict_key_count}"
        failed="true"
    fi

    if [[ "$failed" == "true" ]]; then
        return 255
    fi

    return 0
}


# Parse CLI args and env variables with sub-arguments as described by yaml config.
# Base argument is passed as `--<base_arg_name>` and can appear multiple times.
# Each sub-argument is separated by `--` and passed as `--<sub_arg_name>`
# (value args consume the next token, flag args take no value).
# Env variables are read in `${env_prefix}_${INDEX}_${env}` format starting at INDEX=0
# and stop on first empty dict-key env value.
# All parse errors are collected and reported together; defaults are filled only on success.
#
#   Arguments:
#     $1 - Base argument name without leading `--` (e.g. "add-user").
#          Required.
#     $2 - Env prefix without trailing `_` (e.g. "ADD_USER").
#          Required.
#     $3 - YAML string with sub-args description dict (key -> object).
#          Required.
#     $4 - Name of destination indexed array variable (declare -a) to store arg keys.
#          Required.
#     $... - Arguments to scan for `--<base_arg_name>` occurrences (usually "$@").
#            Optional.
#
#   Envs:
#     ${env_prefix}_${INDEX}_${env} - Env representation of each sub-arg value.
#
#   Return errors:
#     1 - One or more parsing or validation errors occurred.
#     255 - Invalid arguments, destination type error, or invalid sub-args yaml schema.
# shellcheck disable=SC2329
function parse_arg_with_sub_args() {
    local base_arg_name="${1:-}"
    local env_prefix="${2:-}"
    local sub_args_yaml="${3:-}"
    local keys_dest_arr_name="${4:-}"

    if [ -z "$base_arg_name" ]; then
        echo_error "base argument name not passed for parse_arg_with_sub_args"
        return 255
    fi

    if [ -z "$env_prefix" ]; then
        echo_error "env prefix not passed for parse_arg_with_sub_args of '--${base_arg_name}'"
        return 255
    fi

    if [ -z "$sub_args_yaml" ]; then
        echo_error "sub-args yaml not passed for '--${base_arg_name}'"
        return 255
    fi

    if ! is_array_var "$keys_dest_arr_name"; then
        echo_error "destination keys array '${keys_dest_arr_name}' for '--${base_arg_name}' is not array"
        return 255
    fi

    local desc="--${base_arg_name} sub-args"
    if ! validate_arg_with_sub_args_yaml "$sub_args_yaml" "$desc"; then
        return 255
    fi

    shift 4

    local -a sub_names=()
    if ! __sub_args_get_names "$sub_args_yaml" "sub_names" "$desc"; then
        return 255
    fi

    local -A cfg_dest_dict=()
    local -A cfg_is_flag=()
    local -A cfg_env=()
    local -A cfg_validation=()
    local -A cfg_default=()
    local -A sub_arg_by_flag=()
    local dict_key_arg=""

    local sk=""
    for sk in "${sub_names[@]}"; do
        local field_val=""

        if ! field_val="$(__sub_args_get_field "$sub_args_yaml" "$sk" "dest_dict")"; then
            return 1
        fi
        cfg_dest_dict["$sk"]="$field_val"

        if ! field_val="$(__sub_args_get_field "$sub_args_yaml" "$sk" "is_flag")"; then
            return 1
        fi
        cfg_is_flag["$sk"]="$field_val"

        if ! field_val="$(__sub_args_get_field "$sub_args_yaml" "$sk" "env")"; then
            return 1
        fi
        cfg_env["$sk"]="$field_val"

        if ! field_val="$(__sub_args_get_field "$sub_args_yaml" "$sk" "validation")"; then
            return 1
        fi
        cfg_validation["$sk"]="$field_val"

        if ! field_val="$(__sub_args_get_field "$sub_args_yaml" "$sk" "default")"; then
            return 1
        fi
        cfg_default["$sk"]="$field_val"

        if ! field_val="$(__sub_args_get_field "$sub_args_yaml" "$sk" "is_dict_key")"; then
            return 1
        fi
        if [[ "$field_val" == "true" ]]; then
            dict_key_arg="$sk"
        fi

        sub_arg_by_flag["--${sk}"]="$sk"
    done

    local -a errors=()
    local occ_sep=$'\x1f'
    local -A occ_vals=()
    local -A occ_passed=()
    local occ_count="0"


    local env_index="0"
    while true; do
        echo_debug "Try to extract --${base_arg_name} from envs with index ${env_index} ..."

        local key_env_name="${env_prefix}_${env_index}_${cfg_env[$dict_key_arg]}"
        local key_env_val=""
        key_env_val="$(get_env_value_or_default "$key_env_name" "")"
        if [ -z "$key_env_val" ]; then
            echo_debug "No value for env '${key_env_name}' with index ${env_index}. Done getting --${base_arg_name} from envs"
            break
        fi

        local cur_rel_occ="$occ_count"
        ((occ_count++)) || true

        occ_vals["${cur_rel_occ}${occ_sep}${dict_key_arg}"]="$key_env_val"
        occ_passed["${cur_rel_occ}${occ_sep}${dict_key_arg}"]="true"

        for sk in "${sub_names[@]}"; do
            if [[ "$sk" == "$dict_key_arg" ]]; then
                continue
            fi

            local sub_env_name="${env_prefix}_${env_index}_${cfg_env[$sk]}"
            local sub_env_val=""
            sub_env_val="$(get_env_value_or_default "$sub_env_name" "")"

            if [[ "${cfg_is_flag[$sk]}" == "true" ]]; then
                if [[ "$sub_env_val" == "$CONST_FLAG_SET" ]]; then
                    occ_vals["${cur_rel_occ}${occ_sep}${sk}"]="$CONST_FLAG_SET"
                    occ_passed["${cur_rel_occ}${occ_sep}${sk}"]="true"
                else
                    occ_vals["${cur_rel_occ}${occ_sep}${sk}"]=""
                    occ_passed["${cur_rel_occ}${occ_sep}${sk}"]="false"
                fi
            else
                if [ -v "$sub_env_name" ]; then
                    occ_vals["${cur_rel_occ}${occ_sep}${sk}"]="$sub_env_val"
                    occ_passed["${cur_rel_occ}${occ_sep}${sk}"]="true"
                else
                    occ_vals["${cur_rel_occ}${occ_sep}${sk}"]=""
                    occ_passed["${cur_rel_occ}${occ_sep}${sk}"]="false"
                fi
            fi
        done

        ((env_index++)) || true
    done


    echo_debug "Try to extract --${base_arg_name} from args..."
    while true; do
        if [ "$#" -eq "0" ]; then
            break
        fi

        if [[ "${1-}" != "--${base_arg_name}" ]]; then
            shift
            continue
        fi

        shift

        local cur_cli_occ="$occ_count"
        ((occ_count++)) || true

        local arg="${1-}"
        while [[ "$arg" == "--" ]]; do
            shift

            local sub_flag="${1-}"
            if [ -z "$sub_flag" ]; then
                errors+=("Missing sub-argument after '--' for --${base_arg_name}")
                arg=""
                break
            fi

            local sub_name="${sub_arg_by_flag[$sub_flag]:-}"
            if [ -z "$sub_name" ]; then
                errors+=("Invalid sub-argument '${sub_flag}' for --${base_arg_name}")
                shift
                arg="${1-}"
                continue
            fi

            if [[ "${cfg_is_flag[$sub_name]}" == "true" ]]; then
                occ_vals["${cur_cli_occ}${occ_sep}${sub_name}"]="$CONST_FLAG_SET"
                occ_passed["${cur_cli_occ}${occ_sep}${sub_name}"]="true"
                shift
            else
                if [ "$#" -lt "2" ]; then
                    errors+=("Value for sub-argument '${sub_flag}' of --${base_arg_name} is not passed")
                    shift
                    arg=""
                    break
                fi

                local sub_val="${2-}"
                if [[ "$sub_val" == "--" ]]; then
                    errors+=("Value for sub-argument '${sub_flag}' of --${base_arg_name} is missing")
                    shift
                    shift
                    arg="${1-}"
                    continue
                fi

                occ_vals["${cur_cli_occ}${occ_sep}${sub_name}"]="$sub_val"
                occ_passed["${cur_cli_occ}${occ_sep}${sub_name}"]="true"
                shift
                shift
            fi

            arg="${1-}"
        done
    done


    local -n __parse_arg_with_sub_args_keys_arr="$keys_dest_arr_name"
    local -A seen_keys=()
    local -A skip_default=()
    local -a parsed_keys=()

    local occ="0"
    while [ "$occ" -lt "$occ_count" ]; do
        for sk in "${sub_names[@]}"; do
            local val="${occ_vals["${occ}${occ_sep}${sk}"]:-}"
            local passed_flag="${occ_passed["${occ}${occ_sep}${sk}"]:-false}"

            if [[ "${cfg_is_flag[$sk]}" == "true" ]]; then
                if [[ "$passed_flag" == "true" ]]; then
                    val="$CONST_FLAG_SET"
                else
                    val=""
                fi
            else
                local validator="${cfg_validation[$sk]}"
                if [ -n "$validator" ]; then
                    local passed_marker="$CONST_ARG_NOT_PASSED"
                    if [[ "$passed_flag" == "true" ]]; then
                        passed_marker="$CONST_ARG_PASSED"
                    fi

                    local prepared=""
                    if ! prepared="$("$validator" "$val" "$passed_marker")"; then
                        errors+=("Validation failed from validator '${validator}' for sub-arg '${sk}' of --${base_arg_name}")
                    else
                        val="$prepared"
                    fi
                fi
            fi

            occ_vals["${occ}${occ_sep}${sk}"]="$val"
            if [[ "$passed_flag" == "true" ]]; then
                skip_default["${occ}${occ_sep}${sk}"]="true"
            fi
        done

        local record_key="${occ_vals["${occ}${occ_sep}${dict_key_arg}"]:-}"
        if [ -z "$record_key" ]; then
            errors+=("Value for key sub-arg '${dict_key_arg}' of --${base_arg_name} is not passed")
            ((occ++)) || true
            continue
        fi

        if [[ -v seen_keys["$record_key"] ]]; then
            errors+=("Key '${record_key}' for --${base_arg_name} already present")
            ((occ++)) || true
            continue
        fi

        if is_array_has_val "$keys_dest_arr_name" "$record_key"; then
            errors+=("Key '${record_key}' for --${base_arg_name} already present in '${keys_dest_arr_name}'")
            ((occ++)) || true
            continue
        fi

        seen_keys["$record_key"]="true"
        parsed_keys+=("$record_key")

        local cur_keys_len="${#__parse_arg_with_sub_args_keys_arr[@]}"
        __parse_arg_with_sub_args_keys_arr["$cur_keys_len"]="$record_key"

        for sk in "${sub_names[@]}"; do
            local dest_dict="${cfg_dest_dict[$sk]}"
            local val="${occ_vals["${occ}${occ_sep}${sk}"]:-}"
            __sub_args_dict_set "$dest_dict" "$record_key" "$val"
        done

        ((occ++)) || true
    done

    if [ "${#errors[@]}" -gt "0" ]; then
        local err=""
        for err in "${errors[@]}"; do
            echo_error "$err"
        done
        return 1
    fi

    for sk in "${sub_names[@]}"; do
        local def_val="${cfg_default[$sk]}"
        if [ -z "$def_val" ]; then
            continue
        fi

        local dest_dict="${cfg_dest_dict[$sk]}"
        local pk=""
        for pk in "${parsed_keys[@]}"; do
            if [[ -v skip_default["${pk}${occ_sep}${sk}"] ]]; then
                continue
            fi

            local cur_val=""
            cur_val="$(__sub_args_dict_get "$dest_dict" "$pk")"
            if [ -z "$cur_val" ]; then
                __sub_args_dict_set "$dest_dict" "$pk" "$def_val"
            fi
        done
    done

    return 0
}


# Output help for an argument with sub-arguments in users_configuration_help-like format.
# Validates yaml structure and that every sub-arg has a `help` key before printing anything.
#
#   Arguments:
#     $1 - Base argument name without leading `--` (e.g. "add-user").
#          Required.
#     $2 - Env prefix without trailing `_` (e.g. "ADD_USER").
#          Required.
#     $3 - YAML string with sub-args description dict (key -> object).
#          Required.
#
#   Return errors:
#     1 - Failed to extract yaml fields.
#     255 - Invalid arguments, invalid yaml/schema, or some sub-arg has no `help` key.
# shellcheck disable=SC2329
function help_arg_with_sub_args() {
    local base_arg_name="${1:-}"
    local env_prefix="${2:-}"
    local sub_args_yaml="${3:-}"

    if [ -z "$base_arg_name" ]; then
        echo_error "base argument name not passed for help_arg_with_sub_args"
        return 255
    fi

    if [ -z "$env_prefix" ]; then
        echo_error "env prefix not passed for help_arg_with_sub_args of '--${base_arg_name}'"
        return 255
    fi

    if [ -z "$sub_args_yaml" ]; then
        echo_error "sub-args yaml not passed for '--${base_arg_name}'"
        return 255
    fi

    local desc="--${base_arg_name} sub-args"
    if ! yaml_check_valid "$sub_args_yaml" "$desc"; then
        echo_error "sub-args yaml is invalid for ${desc}"
        return 255
    fi

    local -a sub_names=()
    if ! __sub_args_get_names "$sub_args_yaml" "sub_names" "$desc"; then
        return 255
    fi

    local -A help_vals=()
    local -A is_flag_vals=()
    local -A env_vals=()
    local dict_key_arg=""
    local dict_key_count="0"
    local failed="false"

    local sk=""
    for sk in "${sub_names[@]}"; do
        local has_help=""
        if ! has_help="$(yaml_extract_val "$sub_args_yaml" "[\"${sk}\"] | has(\"help\")")"; then
            echo_error "cannot check help key for sub-arg '${sk}' of ${desc}"
            return 1
        fi
        if [[ "$has_help" != "true" ]]; then
            echo_error "sub-arg '${sk}' for ${desc} has no help key"
            failed="true"
        fi

        local help_val=""
        if ! help_val="$(__sub_args_get_field "$sub_args_yaml" "$sk" "help")"; then
            return 1
        fi
        help_vals["$sk"]="$help_val"

        local is_flag=""
        if ! is_flag="$(__sub_args_get_field "$sub_args_yaml" "$sk" "is_flag")"; then
            return 1
        fi
        is_flag_vals["$sk"]="$is_flag"

        local is_dict_key=""
        if ! is_dict_key="$(__sub_args_get_field "$sub_args_yaml" "$sk" "is_dict_key")"; then
            return 1
        fi
        if [[ "$is_dict_key" == "true" ]]; then
            ((dict_key_count++)) || true
            dict_key_arg="$sk"
        fi

        local env_name=""
        if ! env_name="$(__sub_args_get_field "$sub_args_yaml" "$sk" "env")"; then
            return 1
        fi
        if [ -z "$env_name" ]; then
            echo_error "sub-arg '${sk}' for ${desc} has no env"
            failed="true"
        fi
        env_vals["$sk"]="$env_name"
    done

    if [ "$dict_key_count" -ne "1" ]; then
        echo_error "sub-args yaml for ${desc} should contain exactly one sub-arg with is_dict_key=true, but found ${dict_key_count}"
        failed="true"
    fi

    if [[ "$failed" == "true" ]]; then
        return 255
    fi


    local usage_line="      --${base_arg_name} -- --${dict_key_arg} VALUE"
    local max_sub_len="0"
    local max_env_len="0"
    local cur_sk=""
    for cur_sk in "${sub_names[@]}"; do
        if [[ "$cur_sk" != "$dict_key_arg" ]]; then
            if [[ "${is_flag_vals[$cur_sk]}" == "true" ]]; then
                usage_line="${usage_line} [-- --${cur_sk}]"
            else
                usage_line="${usage_line} [-- --${cur_sk} VALUE]"
            fi
        fi

        local cur_sub_len="${#cur_sk}"
        if [ "$cur_sub_len" -gt "$max_sub_len" ]; then
            max_sub_len="$cur_sub_len"
        fi

        local env_label="${env_prefix}_\${INDEX}_${env_vals[$cur_sk]}"
        local cur_env_len="${#env_label}"
        if [ "$cur_env_len" -gt "$max_env_len" ]; then
            max_env_len="$cur_env_len"
        fi
    done

    echo ""
    echo "    Options:"
    echo "${usage_line}"
    echo "        Provide '--${base_arg_name}' settings."
    echo "        Can be multiple time."
    echo "        Sub args:"
    for cur_sk in "${sub_names[@]}"; do
        printf '          --%-*s - %s\n' "$max_sub_len" "$cur_sk" "${help_vals[$cur_sk]}"
    done
    echo "    You can use next envs for '--${base_arg_name}'."
    echo "    every env should has prefix ${env_prefix}_\${INDEX}_ when INDEX index for '--${base_arg_name}' started from 0"
    echo "    Script can try to get env ${env_prefix}_\${INDEX}_${env_vals[$dict_key_arg]} and if next index env is not found stop adding"
    echo "    Envs:"
    for cur_sk in "${sub_names[@]}"; do
        local env_label="${env_prefix}_\${INDEX}_${env_vals[$cur_sk]}"
        printf '      %-*s - %s\n' "$max_env_len" "$env_label" "${help_vals[$cur_sk]}"
    done

    return 0
}

