#!/usr/bin/env bash

jaq_asset_name() {
    local os=$1
    local arch=$2
    local libc=$3

    case "$os:$arch:$libc" in
        Linux:x86_64:gnu | Linux:amd64:gnu)
            printf '%s\n' jaq-x86_64-unknown-linux-gnu
            ;;
        Linux:x86_64:musl | Linux:amd64:musl)
            printf '%s\n' jaq-x86_64-unknown-linux-musl
            ;;
        Linux:aarch64:gnu | Linux:arm64:gnu)
            printf '%s\n' jaq-aarch64-unknown-linux-gnu
            ;;
        Darwin:x86_64:none | Darwin:amd64:none)
            printf '%s\n' jaq-x86_64-apple-darwin
            ;;
        Darwin:aarch64:none | Darwin:arm64:none)
            printf '%s\n' jaq-aarch64-apple-darwin
            ;;
        Windows:x86_64:none)
            printf '%s\n' jaq-x86_64-pc-windows-msvc.exe
            ;;
        *)
            printf 'Error: unsupported jaq platform: %s %s %s\n' "$os" "$arch" "$libc" >&2
            return 1
            ;;
    esac
}

detect_linux_libc() {
    local output

    output=$(ldd --version 2>&1 || true)
    case "$output" in
        *musl*)
            printf '%s\n' musl
            ;;
        *GNU* | *GLIBC* | *glibc*)
            printf '%s\n' gnu
            ;;
        *)
            printf 'Error: unsupported or unrecognized Linux libc\n' >&2
            return 1
            ;;
    esac
}

resolve_jaq_asset() {
    local os
    local arch
    local libc=none

    os=$(uname -s)
    arch=$(uname -m)
    if [ "$os" = Linux ]; then
        libc=$(detect_linux_libc)
    fi
    jaq_asset_name "$os" "$arch" "$libc"
}

resolve_valid_jaq() {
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

install_dotfiles_jaq() {
    local local_bin=$1
    local target="$local_bin/jaq"
    local asset
    local url
    local stage
    local jaq_path

    jaq_path=$(type -P jaq 2>/dev/null || true)
    if jaq_path=$(resolve_valid_jaq "$jaq_path"); then
        printf '%s\n' "$jaq_path"
        return
    fi

    if jaq_path=$(resolve_valid_jaq "$target"); then
        printf '%s\n' "$jaq_path"
        return
    fi

    if ! asset=$(resolve_jaq_asset); then
        return 1
    fi
    url="https://github.com/01mf02/jaq/releases/latest/download/$asset"
    mkdir -p "$local_bin"
    stage=$(mktemp "$local_bin/.jaq.XXXXXX")

    if ! curl -fL --retry 3 -o "$stage" "$url"; then
        rm -f -- "$stage"
        return 1
    fi
    if ! chmod 0755 "$stage"; then
        rm -f -- "$stage"
        return 1
    fi
    if ! resolve_valid_jaq "$stage" >/dev/null; then
        printf 'Error: downloaded jaq executable failed its version probe\n' >&2
        rm -f -- "$stage"
        return 1
    fi
    if ! mv -f -- "$stage" "$target"; then
        rm -f -- "$stage"
        return 1
    fi

    if ! jaq_path=$(resolve_valid_jaq "$target"); then
        printf 'Error: installed jaq at %s failed its version probe\n' "$target" >&2
        return 1
    fi

    printf '%s\n' "$jaq_path"
}
