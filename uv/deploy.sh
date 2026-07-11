#!/bin/bash
set -euo pipefail

LOCAL_BIN="$HOME/.local/bin"
LOCAL_UV="$LOCAL_BIN/uv"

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

path_uv=$(type -P uv 2>/dev/null || true)
if UV_PATH=$(resolve_valid_uv "$path_uv"); then
    echo "uv already installed: $UV_PATH"
    exit 0
fi

if UV_PATH=$(resolve_valid_uv "$LOCAL_UV"); then
    echo "uv already installed: $UV_PATH"
    exit 0
fi

mkdir -p "$LOCAL_BIN"

tmpdir=$(mktemp -d)
cleanup() {
    rm -rf "$tmpdir"
}
trap cleanup EXIT

installer="$tmpdir/uv-install.sh"
curl -LsSf -o "$installer" https://astral.sh/uv/install.sh

UV_INSTALL_DIR="$LOCAL_BIN" UV_NO_MODIFY_PATH=1 sh "$installer"

if ! UV_PATH=$(resolve_valid_uv "$LOCAL_UV"); then
    echo "uv installer completed, but $LOCAL_UV is not an executable uv" >&2
    exit 1
fi

echo "uv installed: $UV_PATH"
