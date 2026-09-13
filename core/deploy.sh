#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of core/deploy.sh is unsupported. Run: %s/setup.sh core\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
SOURCE_ENV="$SCRIPT_DIR/env.sh"
# shellcheck source=core/jaq.sh
. "$SCRIPT_DIR/jaq.sh"
# shellcheck source=core/uv.sh
. "$SCRIPT_DIR/uv.sh"
# shellcheck source=core/pixi.sh
. "$SCRIPT_DIR/pixi.sh"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET_ENV="$CONFIG_HOME/dotfiles/core/env.sh"
BASHRC="$HOME/.bashrc"
ZSHENV="${ZDOTDIR:-$HOME}/.zshenv"
ANCHOR_BEGIN='# >>> dotfiles core >>>'
ANCHOR_END='# <<< dotfiles core <<<'
TARGET_WSL_ENV="$CONFIG_HOME/dotfiles/core/wsl-path.sh"
WSL_RC=
case "${DOTFILES_WSL_SHELL:-}" in
    bash) WSL_RC="$BASHRC" ;;
    zsh) WSL_RC="${ZDOTDIR:-$HOME}/.zshrc" ;;
    '') ;;
    *)
        printf 'Error: unsupported WSL PATH shell: %s\n' "$DOTFILES_WSL_SHELL" >&2
        exit 1
        ;;
esac

quote_for_posix_shell() {
    local value=$1
    local escaped

    escaped=$(printf '%s' "$value" | sed "s/'/'\\\\''/g")
    printf "'%s'" "$escaped"
}

core_block() {
    local target_env=$1
    local begin=$2
    local end=$3
    local quoted_target

    quoted_target=$(quote_for_posix_shell "$target_env")
    printf '%s\n' "$begin"
    printf 'if [ -r %s ]; then\n' "$quoted_target"
    printf '    . %s\n' "$quoted_target"
    printf '%s\n' 'fi'
    printf '%s\n' "$end"
}

validate_managed_block() {
    local target=$1
    local begin=$2
    local end=$3
    local state

    if [ ! -e "$target" ]; then
        printf '%s\n' missing
        return
    fi

    if [ ! -f "$target" ]; then
        printf 'Error: managed block target is not a regular file: %s\n' "$target" >&2
        return 1
    fi

    if ! state=$(awk -v begin="$begin" -v end="$end" '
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

emit_without_managed_block() {
    local target=$1
    local begin_line=$2
    local end_line=$3
    local line=
    local line_number=0
    local has_newline

    while :; do
        line=
        if IFS= read -r line; then
            has_newline=1
        elif [ -n "$line" ]; then
            has_newline=0
        else
            break
        fi

        line_number=$((line_number + 1))
        if [ "$line_number" -lt "$begin_line" ] || [ "$line_number" -gt "$end_line" ]; then
            printf '%s' "$line"
            if [ "$has_newline" -eq 1 ]; then
                printf '\n'
            fi
        fi

        [ "$has_newline" -eq 1 ] || break
    done < "$target"
}

deploy_block() {
    local target=$1
    local target_env=${2:-$TARGET_ENV}
    local begin=${3:-$ANCHOR_BEGIN}
    local end=${4:-$ANCHOR_END}
    local placement=${5:-prepend}
    local state
    local target_dir
    local backup
    local tmp
    local begin_line
    local end_line

    if ! state=$(validate_managed_block "$target" "$begin" "$end"); then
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
        if [ "$placement" = prepend ]; then
            core_block "$target_env" "$begin" "$end"
        fi
        case "$state" in
            missing)
                ;;
            marker-free)
                cat -- "$target"
                ;;
            managed:*)
                IFS=: read -r _ begin_line end_line <<< "$state"
                emit_without_managed_block "$target" "$begin_line" "$end_line"
                ;;
        esac
    } > "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    if [ "$placement" = append ]; then
        if ! {
            if [ -s "$tmp" ] && [ -n "$(tail -c 1 -- "$tmp")" ]; then
                printf '\n'
            fi
            core_block "$target_env" "$begin" "$end"
        } >> "$tmp"; then
            rm -f -- "$tmp"
            return 1
        fi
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

LOCAL_BIN="$HOME/.local/bin"
mkdir -p "$LOCAL_BIN"
PROVEN_JAQ=$(install_dotfiles_jaq "$LOCAL_BIN")
PROVEN_UV=$(install_dotfiles_uv "$LOCAL_BIN")
PROVEN_PIXI=$(install_dotfiles_pixi "$LOCAL_BIN")
deploy_file "$SOURCE_ENV" "$TARGET_ENV"
deploy_block "$BASHRC"
deploy_block "$ZSHENV"
if [ -n "$WSL_RC" ]; then
    deploy_file "$SCRIPT_DIR/wsl-path.sh" "$TARGET_WSL_ENV"
    deploy_block "$WSL_RC" "$TARGET_WSL_ENV" \
        '# >>> dotfiles wsl path >>>' '# <<< dotfiles wsl path <<<' append
fi
