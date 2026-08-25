#!/usr/bin/env bash

resolve_valid_pixi() {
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

install_dotfiles_pixi() {
    local local_bin=$1
    local local_pixi="$local_bin/pixi"
    local path_pixi
    local pixi_path
    local tmpdir
    local installer

    path_pixi=$(type -P pixi 2>/dev/null || true)
    if pixi_path=$(resolve_valid_pixi "$path_pixi"); then
        printf '%s\n' "$pixi_path"
        return
    fi

    if pixi_path=$(resolve_valid_pixi "$local_pixi"); then
        printf '%s\n' "$pixi_path"
        return
    fi

    mkdir -p "$local_bin"
    tmpdir=$(mktemp -d) || return 1
    installer="$tmpdir/pixi-install.sh"

    if ! curl -LsSf -o "$installer" https://pixi.sh/install.sh; then
        rm -rf -- "$tmpdir"
        return 1
    fi

    if ! PIXI_BIN_DIR="$local_bin" PIXI_NO_PATH_UPDATE=1 sh "$installer" >&2; then
        rm -rf -- "$tmpdir"
        return 1
    fi
    rm -rf -- "$tmpdir"

    if ! pixi_path=$(resolve_valid_pixi "$local_pixi"); then
        printf 'Pixi installer completed, but %s is not an executable Pixi\n' "$local_pixi" >&2
        return 1
    fi

    printf '%s\n' "$pixi_path"
}
