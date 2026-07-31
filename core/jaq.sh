#!/usr/bin/env bash

DOTFILES_JAQ_VERSION=3.1.0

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

jaq_manifest_digest() {
    local manifest=$1
    local asset=$2
    local digest

    if ! digest=$(awk -v asset="$asset" '
        $2 == asset { count++; digest = $1 }
        END {
            if (count == 1 && length(digest) == 64 && digest !~ /[^0-9a-f]/) {
                print digest
            } else {
                exit 1
            }
        }
    ' "$manifest"); then
        printf 'Error: expected exactly one valid digest for %s in %s\n' "$asset" "$manifest" >&2
        return 1
    fi
    printf '%s\n' "$digest"
}

sha256_file() {
    local file=$1

    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$file" | awk '{ print $1 }'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$file" | awk '{ print $1 }'
    else
        printf 'Error: sha256sum or shasum is required to install jaq\n' >&2
        return 1
    fi
}

install_dotfiles_jaq() {
    local local_bin=$1
    local manifest=$2
    local target="$local_bin/jaq"
    local asset
    local expected
    local actual
    local url
    local stage
    local jaq_path

    if [ -x "$target" ]; then
        printf 'jaq already installed at %s\n' "$target"
        return
    fi
    jaq_path=$(type -P jaq 2>/dev/null || true)
    if [ -n "$jaq_path" ] && [ -x "$jaq_path" ]; then
        printf 'jaq already available at %s\n' "$jaq_path"
        return
    fi

    if ! asset=$(resolve_jaq_asset); then
        return 1
    fi
    if ! expected=$(jaq_manifest_digest "$manifest" "$asset"); then
        return 1
    fi
    url="https://github.com/01mf02/jaq/releases/download/v$DOTFILES_JAQ_VERSION/$asset"
    mkdir -p "$local_bin"
    stage=$(mktemp "$local_bin/.jaq.XXXXXX")

    if ! curl -fL --retry 3 -o "$stage" "$url"; then
        rm -f -- "$stage"
        return 1
    fi
    if ! actual=$(sha256_file "$stage"); then
        rm -f -- "$stage"
        return 1
    fi
    if [ "$actual" != "$expected" ]; then
        printf 'Error: checksum mismatch for %s\n' "$asset" >&2
        rm -f -- "$stage"
        return 1
    fi
    if ! chmod 0755 "$stage" || ! mv -f -- "$stage" "$target"; then
        rm -f -- "$stage"
        return 1
    fi
    printf 'Installed jaq %s to %s\n' "$DOTFILES_JAQ_VERSION" "$target"
}
