#!/usr/bin/env bash

resolve_valid_uv() {
    local candidate=${1:-}
    local candidate_dir
    local candidate_name

    [ -n "$candidate" ] || return 1
    [ -f "$candidate" ] && [ -x "$candidate" ] || return 1
    candidate_name=${candidate##*/}
    candidate_dir=$(cd -- "$(dirname -- "$candidate")" && pwd -P) || return 1
    candidate="$candidate_dir/$candidate_name"
    "$candidate" --version >/dev/null 2>&1 || return 1
    printf '%s\n' "$candidate"
}

install_dotfiles_uv() {
    local local_bin=$1
    local local_uv="$local_bin/uv"
    local path_uv
    local uv_path
    local tmpdir
    local installer

    path_uv=$(type -P uv 2>/dev/null || true)
    if uv_path=$(resolve_valid_uv "$path_uv"); then
        printf '%s\n' "$uv_path"
        return
    fi

    if uv_path=$(resolve_valid_uv "$local_uv"); then
        printf '%s\n' "$uv_path"
        return
    fi

    mkdir -p "$local_bin"
    tmpdir=$(mktemp -d) || return 1
    installer="$tmpdir/uv-install.sh"

    if ! curl -LsSf -o "$installer" https://astral.sh/uv/install.sh; then
        rm -rf -- "$tmpdir"
        return 1
    fi

    if ! UV_INSTALL_DIR="$local_bin" UV_NO_MODIFY_PATH=1 sh "$installer" >&2; then
        rm -rf -- "$tmpdir"
        return 1
    fi
    rm -rf -- "$tmpdir"

    if ! uv_path=$(resolve_valid_uv "$local_uv"); then
        printf 'uv installer completed, but %s is not an executable uv\n' "$local_uv" >&2
        return 1
    fi

    printf '%s\n' "$uv_path"
}
