#!/usr/bin/env bash

set -Eeuo pipefail

# shellcheck disable=SC2034
CONST_ARCH_AMD64="amd64"
# shellcheck disable=SC2034
CONST_ARCH_ARM64="arm64"

# shellcheck disable=SC2329
function is_function_declared() {
    local fun="${1:-}"

    if [ -z "$fun" ]; then
        echo_error "Function is not passed"
        return 1
    fi

    if ! declare -F "$fun" > /dev/null; then
        echo_error "Function '$fun' is not declared"
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function is_array_var() {
    local var_name="$1"

    local declare_out=""
    if declare_out="$(declare -p -- "$var_name" 2>&1)"; then
        if [[ "$declare_out" == "declare -a "* ]]; then 
            return 0
        fi
    fi

    return 1
}

# shellcheck disable=SC2329
function is_dict_var() {
    local var_name="$1"

    local declare_out=""
    if declare_out="$(declare -p -- "$var_name" 2>&1)"; then
        if [[ "$declare_out" == "declare -A "* ]]; then 
            return 0
        fi
    fi
    
    return 1
}

# shellcheck disable=SC2329
function is_array_or_dict_var() {
    local var_name="$1"

    if is_array_var "$var_name"; then
        return 0
    elif is_dict_var "$var_name"; then
        return 0
    fi

    return 1
}

# Print release archive architecture name for the current machine.
# Returned value is one of CONST_ARCH_* constants.
#
#   Arguments:
#     $1 - if passed true - fail with error on unknown arch
#          Otherwise - print arch from uname
#          Optional. By default: true
#
#   Return errors:
#     1 - Cannot detect machine architecture or architecture is unsupported.
# shellcheck disable=SC2329
function get_system_arch() {
    local should_fail="${1:-true}"
    local machine_arch=""
    if ! machine_arch="$(uname -m)"; then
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
