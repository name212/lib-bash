#!/usr/bin/env bash

set -Eeuo pipefail

# shellcheck disable=SC2034
CONST_ARCH_AMD64="amd64"
# shellcheck disable=SC2034
CONST_ARCH_ARM64="arm64"

# shellcheck disable=SC2329
function trap_all() {
    local fn="${1:-}"
    
    if [ -z "$fn" ]; then
        return 0
    fi

    if ! is_function_declared "$fn"; then
        echo_error "Function '$fn' is not declared for trap"
        return 1
    fi

    # shellcheck disable=SC2086
    trap $fn EXIT
    # shellcheck disable=SC2086
    trap $fn SIGINT
    # shellcheck disable=SC2086
    trap $fn SIGTERM

    echo_debug "Set trap function '$fn' for EXIT SIGINT SIGTERM"

    return 0
}

# shellcheck disable=SC2329
function get_env_value_or_default() {
    local var_name="$1"
    local default_val="${2-}"

    if ! [[ -v "$var_name" ]]; then
        echo -n "$default_val"
        return 0
    fi

    echo -n "${!var_name}"
    return 0
}

# shellcheck disable=SC2329
function get_envs_dict() {
    local var_name="$1"
    
    local env_out=""
    if ! env_out="$(env)"; then
        echo_error "Cannot get current envs"
        return 1
    fi

    local -a envs_strings=()

    if ! split_by_new_line "envs_strings" "$env_out"; then
        echo_error "Cannot split env out by new line"
        return 1
    fi

    local -n get_envs_map_target="$var_name"

    local indx="-1"
    for one_env_str in "${envs_strings[@]}"; do
        ((indx++)) || true

        if [ -z "$one_env_str" ]; then
            continue
        fi

        local -a key_val=()
        if ! split_by_eq "key_val" "$one_env_str"; then
            echo_error "Cannot split one env str $indx by '='"
            return 1
        fi

        if is_array_has_len "key_val" "1"; then
            get_envs_map_target["${key_val[0]}"]=""
            continue
        fi

        local name="${key_val[0]}"
        local val=""

        local kv_indx="-1"
        for vv in "${key_val[@]}"; do
            ((kv_indx++)) || true
            if num_eq "$kv_indx" "0"; then
                continue
            fi
            val="$(append_str_with_separator "=" "$val" "$vv")"
        done

        # shellcheck disable=SC2034
        get_envs_map_target["$name"]="$val"
    done

    return 0
}


# shellcheck disable=SC2329
function load_envs_file() {
    local envs_file="$1"

    if [ -z "$envs_file" ]; then
        echo_error "envs file not passed"
        return 1
    fi

    if [ ! -f "$envs_file" ]; then
        echo_error "Envs file '$envs_file' not found or not file"
        return 1
    fi

    set -a  
    # shellcheck disable=SC1090
    if ! source "$envs_file"; then
        set +a
        echo_error "Cannot source envs file '$envs_file'"
        return 1 
    fi

    set +a

    return 0
}

# shellcheck disable=SC2329
function do_retry_func() {
    local sleep_time="$1"
    local attempts="$2"
    local action="$3"
    local fun_name="$4"

    shift
    shift
    shift
    shift

    if ! is_function_declared "$fun_name"; then
        echo_error "function '$fun_name' is not declared for do retry"
        return 255
    fi

    if ! is_number_positive_or_zero "$sleep_time" > /dev/null; then
        echo_error "Sleep time '$sleep_time' should be positive or zero for do retry"
        return 255 
    fi

    if ! is_number_positive "$attempts" > /dev/null; then
        echo_error "Attempts '$attempts' should be positive for do retry"
        return 255 
    fi

    local last_ret_code="0"
    for ii in $(seq 1 "$attempts"); do
        if ! num_eq "$ii" "1"; then
            echo_warn "[${ii}/${attempts}] $action failed with exit code '$last_ret_code'. Sleep '$sleep_time's before next attempt"
            sleep "$sleep_time"
        fi

        if "$fun_name" "$@"; then
            return 0
        else
            last_ret_code="$1"
        fi
    done

    echo_error "$action failed after $attempts attempts"
    return "$last_ret_code"
}

# Print normalized release archive architecture name for the current machine.
# Known architectures are mapped to CONST_ARCH_* constants. If the architecture
# is unknown and failing is disabled, the raw uname value is printed.
# Writes the architecture name to stdout without a trailing newline.
#
#   Arguments:
#     $1 - If passed true - fail with error on unknown arch.
#          Otherwise - print raw arch from uname for unknown arch.
#          Optional. Default: true
#
#   Return errors:
#     1 - Cannot detect machine architecture or architecture is unsupported when $1 is true.
# shellcheck disable=SC2329
function get_system_arch() {
    local should_fail="${1:-true}"
    local machine_arch=""
    if ! machine_arch="$(uname -m)"; then
        echo_error "Cannot detect machine architecture"
        return 1
    fi

    machine_arch="$(trim_spaces "$machine_arch")"

    if [ -z "$machine_arch" ]; then
        echo_error "Cannot detect machine architecture"
        return 1
    fi

    case "$machine_arch" in
        x86_64|amd64)
            echo -n "$CONST_ARCH_AMD64"
            return 0
            ;;
        aarch64|arm64)
            echo -n "$CONST_ARCH_ARM64"
            return 0
            ;;
        *)
            if [[ "$should_fail" == "true" ]]; then
                echo_error "Unsupported machine architecture '$machine_arch'"
                return 1
            fi
            echo -n "$machine_arch"
            return 0
            ;;
    esac
}
