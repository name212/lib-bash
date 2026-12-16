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
