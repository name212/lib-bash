#!/usr/bin/env bash

set -Eeuo pipefail

# shellcheck disable=SC2329
function apk_upgrade() {
    if ! apk upgrade; then 
        echo_error "Cannot run apk upgrade!"
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function apk_update() {
    if ! apk update; then 
        echo_error "Cannot run apk update!"
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function apk_install() {
    if ! apk add --no-cache "$@"; then
        return 1
    fi

    return 0
}

# shellcheck disable=SC2329
function apk_search() {
    if apk info -e "$1" &> /dev/null; then
        return 0
    fi

    return 1
}

# shellcheck disable=SC2329
function apk_remove() {
    if ! apk del "$@"; then
        return 1
    fi

    return 0
}

# Clean apk package cache
#
#   Arguments:
#     No arguments
#
#   Return errors:
#     1 - Cannot clean apk package cache.
# shellcheck disable=SC2329
function apk_cleanup_cache() {
    if ! apk cache clean; then
        echo_error "Cannot run apk cache clean!"
        return 1
    fi

    return 0
}
