#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
SOURCE_ENV="$SCRIPT_DIR/env.sh"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET_ENV="$CONFIG_HOME/dotfiles/core/env.sh"
BASHRC="$HOME/.bashrc"
ZSHENV="${ZDOTDIR:-$HOME}/.zshenv"
ANCHOR_BEGIN='# >>> dotfiles core >>>'
ANCHOR_END='# <<< dotfiles core <<<'

quote_for_posix_shell() {
    local value=$1
    local escaped

    escaped=$(printf '%s' "$value" | sed "s/'/'\\\\''/g")
    printf "'%s'" "$escaped"
}

core_block() {
    local quoted_target

    quoted_target=$(quote_for_posix_shell "$TARGET_ENV")
    printf '%s\n' "$ANCHOR_BEGIN"
    printf 'if [ -r %s ]; then\n' "$quoted_target"
    printf '    . %s\n' "$quoted_target"
    printf '%s\n' 'fi'
    printf '%s\n' "$ANCHOR_END"
}

validate_managed_block() {
    local target=$1
    local state

    if [ ! -e "$target" ]; then
        printf '%s\n' missing
        return
    fi

    if [ ! -f "$target" ]; then
        printf 'Error: managed block target is not a regular file: %s\n' "$target" >&2
        return 1
    fi

    if ! state=$(awk -v begin="$ANCHOR_BEGIN" -v end="$ANCHOR_END" '
        $0 == begin {
            begin_count++
            if (begin_count == 1) {
                begin_line = NR
            }
        }
        $0 == end {
            end_count++
            if (end_count == 1) {
                end_line = NR
            }
        }
        END {
            if (begin_count == 0 && end_count == 0) {
                print "marker-free"
            } else if (begin_count == 1 && end_count == 1 && begin_line < end_line) {
                printf "managed:%d:%d\n", begin_line, end_line
            } else {
                exit 1
            }
        }
    ' "$target"); then
        printf 'Error: malformed dotfiles core block in %s\n' "$target" >&2
        return 1
    fi

    printf '%s\n' "$state"
}

deploy_block() {
    local target=$1
    local state
    local target_dir
    local backup
    local tmp
    local begin_line
    local end_line

    if ! state=$(validate_managed_block "$target"); then
        return 1
    fi

    target_dir=$(dirname -- "$target")
    mkdir -p "$target_dir"

    if [ "$state" = marker-free ]; then
        backup=$(mktemp "$target.bak.XXXXXX")
        if ! cp -p -- "$target" "$backup"; then
            rm -f -- "$backup"
            return 1
        fi
    fi

    tmp=$(mktemp "$target_dir/.dotfiles-core.XXXXXX")
    if [ -f "$target" ] && ! cp -p -- "$target" "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    if ! {
        core_block
        case "$state" in
            missing)
                ;;
            marker-free)
                cat -- "$target"
                ;;
            managed:*)
                IFS=: read -r _ begin_line end_line <<< "$state"
                awk -v begin_line="$begin_line" -v end_line="$end_line" \
                    'NR < begin_line || NR > end_line' "$target"
                ;;
        esac
    } > "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    if [ -f "$target" ] && cmp -s -- "$tmp" "$target"; then
        rm -f -- "$tmp"
        return
    fi

    mv -f -- "$tmp" "$target"
}

deploy_file() {
    local source=$1
    local target=$2
    local target_dir
    local tmp

    if [ -f "$target" ] && cmp -s -- "$source" "$target"; then
        return
    fi

    target_dir=$(dirname -- "$target")
    mkdir -p "$target_dir"
    tmp=$(mktemp "$target_dir/.dotfiles-core-env.XXXXXX")

    if ! cp -p -- "$source" "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    mv -f -- "$tmp" "$target"
}

mkdir -p "$HOME/.local/bin"
deploy_file "$SOURCE_ENV" "$TARGET_ENV"
deploy_block "$BASHRC"
deploy_block "$ZSHENV"
