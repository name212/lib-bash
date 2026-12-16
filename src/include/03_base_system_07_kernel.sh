#!/usr/bin/env bash

set -Eeuo pipefail

# Get the version of the currently running kernel.
# Writes the version string to stdout without a trailing newline.
#
#   Arguments:
#     No arguments
#
#   Return errors:
#     1 - Cannot get running kernel version.
# shellcheck disable=SC2329
function get_running_kernel_version() {
    local kernel_version=""
    if ! kernel_version="$(uname -r)"; then
        echo_error "Cannot get running kernel version"
        return 1
    fi

    kernel_version="$(trim_spaces "$kernel_version")"

    if str_empty "$kernel_version"; then
        echo_error "Running kernel version is empty"
        return 1
    fi

    echo -n "$kernel_version"
    return 0
}

# Find the latest installed kernel version.
# Looks at /boot/vmlinuz-* first and falls back to installed dpkg linux-image packages.
# Writes the version string to stdout without a trailing newline.
#
#   Arguments:
#     No arguments
#
#   Return errors:
#     1 - Cannot find installed kernel versions or sort them.
# shellcheck disable=SC2329
function get_latest_installed_kernel_version() {
    local -a installed_kernel_versions=()

    local kernel_file=""
    for kernel_file in /boot/vmlinuz-*; do
        if [ ! -e "$kernel_file" ]; then
            continue
        fi

        local kernel_version="${kernel_file#/boot/vmlinuz-}"
        if ! str_empty "$kernel_version"; then
            installed_kernel_versions+=("$kernel_version")
        fi
    done

    if is_array_empty "installed_kernel_versions" && command -v dpkg-query &> /dev/null; then
        local dpkg_out=""
        if dpkg_out="$(dpkg-query -W -f='${Package}\n' 'linux-image-*' 2>/dev/null)"; then
            local pkg_name=""
            while IFS= read -r pkg_name; do
                if [[ "$pkg_name" =~ ^linux-image-[0-9] ]]; then
                    installed_kernel_versions+=("${pkg_name#linux-image-}")
                fi
            done <<< "$dpkg_out"
        fi
    fi

    if is_array_empty "installed_kernel_versions"; then
        echo_error "Not found any installed kernel versions"
        return 1
    fi

    local latest_kernel_version=""
    if ! latest_kernel_version="$(printf '%s\n' "${installed_kernel_versions[@]}" | sort -V | tail -n 1)"; then
        echo_error "Cannot sort installed kernel versions"
        return 1
    fi

    latest_kernel_version="$(trim_spaces "$latest_kernel_version")"

    if str_empty "$latest_kernel_version"; then
        echo_error "Latest installed kernel version is empty"
        return 1
    fi

    echo -n "$latest_kernel_version"
    return 0
}
