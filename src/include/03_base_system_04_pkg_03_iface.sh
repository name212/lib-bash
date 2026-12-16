#!/usr/bin/env bash

set -Eeuo pipefail

# shellcheck disable=SC2329
function upgrade_all_packages() {
    local update_fun=""
    if ! update_fun="$(get_package_cmd update)"; then
        return 1
    fi

    local upgrade_fun=""
    if ! upgrade_fun="$(get_package_cmd upgrade)"; then
        return 1
    fi

    if ! "$update_fun"; then
        echo_error "Cannot run update"
        return 1
    fi

    if ! "$upgrade_fun"; then
        echo_error "Cannot run apt upgrade"
        return 1
    fi
}

# shellcheck disable=SC2329
function install_packages() {
    echo_info "Install packages '$*'..."

    local update_fun=""
    if ! update_fun="$(get_package_cmd update)"; then
        return 1
    fi

    local install_fun=""
    if ! install_fun="$(get_package_cmd install)"; then
        return 1
    fi

    if ! "$update_fun"; then 
        echo_error "Cannot run update indexes!"
        return 1
    fi

    if ! "$install_fun" "$@"; then
        echo_error "Cannot run install packages!"
        return 1
    fi

    echo_info "Packages $* installed!"
}

# shellcheck disable=SC2329
function check_packages_installed() {
    local search_fun=""
    if ! search_fun="$(get_package_cmd search)"; then
        return 1
    fi

    local all="true"
    while [[ $# -gt 0 ]]; do
        local name="$1"
        if ! "$search_fun" "$name"; then
            echo_warn "$name not installed..."
            all="false"
        fi
        shift
    done

    if [[ "$all" == "false" ]]; then
        return 1
    fi
    
    return 0
}

# Check for automatically installed packages that are no longer required and
# ask the user whether to remove them. Disallowing removal is not an error.
# For package managers that do not support the "no longer required" state,
# does nothing and returns 0.
#
#   Arguments:
#     $1 - Not-ask marker (CONST_NOT_ASK_VAL) to remove packages without asking user.
#          Optional. Default: CONST_ASK_VAL
#
#   Return errors:
#     1 - Cannot resolve package manager command, detect packages, or remove packages.
#     254 - Cannot read user answer.
#     255 - User answer timeout expired.
# shellcheck disable=SC2329
function autoremove_packages() {
    local not_ask="${1:-$CONST_ASK_VAL}"

    local autoremove_fun=""
    if ! autoremove_fun="$(get_package_cmd autoremove)"; then
        return 1
    fi

    if ! "$autoremove_fun" "$not_ask"; then
        echo_error "Cannot autoremove packages!"
        return 1
    fi

    return 0
}

# Cleanup package manager cache
#
#   Arguments:
#     No arguments
#
#   Return errors:
#     1 - Cannot resolve package manager command or clean packages cache.
# shellcheck disable=SC2329
function cleanup_packages_cache() {
    local cleanup_fun=""
    if ! cleanup_fun="$(get_package_cmd cleanup_cache)"; then
        return 1
    fi

    if ! "$cleanup_fun"; then
        echo_error "Cannot cleanup packages cache!"
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function remove_packages() {
    local search_fun=""
    if ! search_fun="$(get_package_cmd search)"; then
        return 1
    fi

    local remove_fun=""
    if ! remove_fun="$(get_package_cmd remove)"; then
        return 1
    fi

    local -a for_remove=()

    while [[ $# -gt 0 ]]; do
        local name="$1"
        if "$search_fun" "$name"; then
            for_remove+=("$name")
        fi
        shift
    done

    if is_array_empty "for_remove"; then
        echo_info "All passed packages already removed"
        return 0
    fi

    echo_info "Remove packages ${for_remove[*]}"
    
    if ! "$remove_fun" "${for_remove[@]}"; then
        echo_error "Some packages not removed!"
        return 1
    fi

    return 0
}
