#!/usr/bin/env bash

set -Eeuo pipefail

# shellcheck disable=SC2034
export SYS_PACKAGES_ENGINE_APT="apt"
# shellcheck disable=SC2034
export SYS_PACKAGES_ENGINE_APK="apk"

if [ -z "${SYS_PACKAGES_ENGINE:-}" ]; then
    export SYS_PACKAGES_ENGINE="$SYS_PACKAGES_ENGINE_APT"
fi

# shellcheck disable=SC2329
function get_package_manager() {
    echo -n "$SYS_PACKAGES_ENGINE"
}

# shellcheck disable=SC2329
function get_package_cmd() {
    local cmd_name="$1"
    case "$SYS_PACKAGES_ENGINE" in
        "$SYS_PACKAGES_ENGINE_APT")
            true
        ;;

        "$SYS_PACKAGES_ENGINE_APK")
            true
        ;;

        *)
            echo_error "SYS_PACKAGES_ENGINE '${SYS_PACKAGES_ENGINE}' incorrect"
            return 1
        ;;
    esac

    local res="${SYS_PACKAGES_ENGINE}_${cmd_name}"

    if ! is_function_declared "$res"; then
        echo_error "Internal error: '$res' func not declared!"
        return 1
    fi

    echo -n "$res"
    return 0
}
