#!/usr/bin/env bash

set -Eeuo pipefail

# shellcheck disable=SC2329
function apt_update() {
    if ! apt update; then 
        echo_error "Cannot run apt update!"
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function apt_upgrade() {
    if ! apt upgrade -y; then 
        echo_error "Cannot run apt upgrade!"
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function apt_install() {
    if ! apt install -y "$@"; then
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function apt_search() {
    if dpkg-query -s "$1" &> /dev/null; then
        return 0
    fi

    return 1
}

# shellcheck disable=SC2329
function apt_remove() {
    if ! apt purge -y --auto-remove "$@"; then
        return 1
    fi

    return 0
}

# Check for apt packages that were automatically installed and are no longer required.
# Writes newline-separated package names to stdout without a trailing newline.
#
#   Arguments:
#     No arguments
#
#   Return errors:
#     1 - Cannot simulate apt autoremove or parse its output.
# shellcheck disable=SC2329
function apt_get_autoremove_packages() {
    local simulate_out=""
    if ! simulate_out="$(LC_ALL=C apt -s autoremove 2>/dev/null)"; then
        echo_error "Cannot check packages for apt autoremove!"
        return 1
    fi

    local packages=""
    if ! packages="$(printf '%s\n' "$simulate_out" | awk '
        /^The following packages will be REMOVED:/ {
            collecting = "true"
            next
        }
        collecting == "true" {
            if ($0 ~ /^[[:space:]]+[^[:space:]]/) {
                for (i = 1; i <= NF; i++) {
                    print $i
                }
                next
            }
            collecting = "false"
            if (NF > 0) {
                exit
            }
        }
    ')"; then
        echo_error "Cannot parse apt autoremove packages!"
        return 1
    fi

    echo -n "$packages"
    return 0
}

# Remove apt packages that were automatically installed and are no longer required.
# Checks whether such packages exist first and asks the user before removing them
# unless the not-ask marker CONST_NOT_ASK_VAL is passed as the first argument.
# Disallowing removal is not an error.
#
#   Arguments:
#     $1 - Not-ask marker (CONST_NOT_ASK_VAL) to remove without asking user.
#          Optional. Default: CONST_ASK_VAL
#
#   Return errors:
#     1 - Cannot detect packages for autoremove or apt autoremove failed.
#     254 - Cannot read user answer.
#     255 - User answer timeout expired.
# shellcheck disable=SC2329
function apt_autoremove() {
    local not_ask="${1:-$CONST_ASK_VAL}"

    local packages_str=""
    if ! packages_str="$(apt_get_autoremove_packages)"; then
        return 1
    fi

    local -a packages=()
    local pkg_name=""
    while IFS= read -r pkg_name; do
        pkg_name="$(trim_spaces "$pkg_name")"
        if ! str_empty "$pkg_name"; then
            packages+=("$pkg_name")
        fi
    done <<< "$packages_str"

    if is_array_empty "packages"; then
        echo_debug "No apt packages to autoremove"
        return 0
    fi

    echo_info "The following packages were automatically installed and are no longer required:"
    echo_info "  ${packages[*]}"

    local ask_ret_code="0"
    if ask_user "Remove packages '${packages[*]}'?" "$not_ask"; then
        true
    else
        ask_ret_code="$?"
        if num_eq "$ask_ret_code" "1"; then
            echo_info "Skip removing packages"
            return 0
        fi
        echo_error "Cannot ask user about removing packages"
        return "$ask_ret_code"
    fi

    if ! apt autoremove -y; then
        echo_error "Cannot run apt autoremove!"
        return 1
    fi

    echo_info "Packages removed"
    return 0
}

# Clean apt package cache
#
#   Arguments:
#     No arguments
#
#   Return errors:
#     1 - Cannot clean apt package cache.
# shellcheck disable=SC2329
function apt_cleanup_cache() {
    if ! apt clean; then
        echo_error "Cannot run apt clean!"
        return 1
    fi

    return 0
}

# Stop apt unattended upgrades
#
#   Arguments:
#     $1 - Timeout for waiting finish unattended upgrades in seconds.
#          Optional. By default: 30
#
#   Return errors:
#     [1..255] - Failed to reconfigure dpkg packages.
# shellcheck disable=SC2329
function apt_stop_unattended_upgrades() {
    local timeout_sec="${1:-30}"
    local elapsed=0
    local pids=""

    function __get_uu_pids() {
        # find unattended-upgrade (exclude grep/awk)
        ps -eo pid=,args= | awk '
            /unattended-upgrade/ && !/awk/ {
                print $1
            }
        '
    }
    trap 'unset -f __get_uu_pids' RETURN

    pids="$(__get_uu_pids)"
    if [[ -z "${pids}" ]]; then
        return 0
    fi

    echo_info "Waiting up to ${timeout_sec}s for unattended-upgrades (PIDs: ${pids//$'\n'/ })..."

    # wait finish with timeout
    while [[ ${elapsed} -lt ${timeout_sec} ]]; do
        pids="$(__get_uu_pids)"
        [[ -z "${pids}" ]] && return 0
        sleep 2
        elapsed=$((elapsed + 2))
    done

    # soft SIGTERM
    pids="$(__get_uu_pids)"
    if [[ -n "${pids}" ]]; then
        echo_warn "Timeout reached. Sending SIGTERM to unattended-upgrades..."
        # shellcheck disable=SC2086
        kill -TERM ${pids} 2>/dev/null || true
        echo_info "Sleep 5s after killing with TERM (PIDs: ${pids//$'\n'/ })..."
        sleep 5
    fi

    # SIGKILL + kill apt/dpkg
    pids="$(__get_uu_pids)"
    if [[ -n "${pids}" ]]; then
        echo_warn "Force killing unattended-upgrades and child apt/dpkg processes (SIGKILL)..."
        # shellcheck disable=SC2086
        kill -KILL ${pids} 2>/dev/null || true

        local child_pids=""
        child_pids="$(ps -eo pid=,comm= | awk '$2 ~ /^(apt|apt-get|dpkg)$/ { print $1 }')"
        if [[ -n "${child_pids}" ]]; then
            # shellcheck disable=SC2086
            kill -KILL ${child_pids} 2>/dev/null || true
        fi
        echo_info "Sleep 2s after killing with KILL (uu PIDs: ${pids//$'\n'/ }) (apt PIDs: ${child_pids//$'\n'/ })..."
        sleep 2
    fi

    echo_info "Remove dpkg locks..."

    # cleanup lock-files and fix stopped package configuration
    local -a lock_files=(
        "/var/lib/dpkg/lock-frontend"
        "/var/lib/dpkg/lock"
        "/var/cache/apt/archives/lock"
        "/var/lib/apt/lists/lock"
    )

    if ! rm -fv "${lock_files[@]}"; then
        echo_warn "Cannot remove lock files '${lock_files[*]}', but try reconfigure dpkg"
    fi

    echo_info "dpkg configure..."

    DEBIAN_FRONTEND=noninteractive dpkg --configure -a
}
