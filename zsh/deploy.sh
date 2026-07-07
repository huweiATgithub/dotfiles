#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd -P )
SOURCE_ZSH_CONFIG="$SCRIPT_DIR/dotfiles.zsh"
SOURCE_PLUGINS="$SCRIPT_DIR/.zsh_plugins.txt"
ZSH_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/zsh"
TARGET_ZSH_CONFIG="$ZSH_CONFIG_DIR/dotfiles.zsh"
TARGET_PLUGINS="$ZSH_CONFIG_DIR/plugins.txt"
TARGET_STATIC_PLUGINS="$ZSH_CONFIG_DIR/plugins.zsh"
TARGET_ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
ANTIDOTE_DIR="${ZDOTDIR:-$HOME}/.antidote"
ANTIDOTE_REPO="https://github.com/mattmc3/antidote.git"
ZSHRC_ANCHOR_BEGIN="# >>> dotfiles zsh >>>"
ZSHRC_ANCHOR_END="# <<< dotfiles zsh <<<"

deploy_managed_file() {
    local source="$1"
    local target="$2"

    mkdir -p "$(dirname "$target")"

    if [ -f "$target" ] && cmp -s "$source" "$target"; then
        echo "$target already up to date"
        return
    fi

    cp "$source" "$target"
    echo "Deployed to $target"
}

deploy_managed_file_with_header() {
    local source="$1"
    local target="$2"
    local managed_source="$3"
    local tmp

    tmp="$(mktemp)"
    {
        printf '# Managed by %s.\n' "$managed_source"
        tail -n +2 "$source"
    } > "$tmp"

    deploy_managed_file "$tmp" "$target"
    rm -f "$tmp"
}

backup_file() {
    local target="$1"
    local timestamp
    local backup

    timestamp="$(date +%Y%m%d%H%M%S)"
    backup="$target.bak.$timestamp"
    cp "$target" "$backup"
    printf '%s\n' "$backup"
}

zshrc_managed_block() {
    printf '%s\n' "$ZSHRC_ANCHOR_BEGIN"
    printf '%s\n' "# Managed by $SCRIPT_DIR/deploy.sh. Edit $SOURCE_ZSH_CONFIG instead."
    printf '%s\n' 'if [[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/zsh/dotfiles.zsh" ]]; then'
    printf '%s\n' '    source "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/zsh/dotfiles.zsh"'
    printf '%s\n' 'fi'
    printf '%s\n' "$ZSHRC_ANCHOR_END"
}

deploy_zshrc_block() {
    local target="$1"
    local begin_count=0
    local end_count=0
    local block
    local backup
    local tmp

    mkdir -p "$(dirname "$target")"
    block="$(zshrc_managed_block)"

    if [ ! -f "$target" ]; then
        printf '%s\n' "$block" > "$target"
        echo "Created $target with managed zsh block"
        return
    fi

    begin_count="$(grep -cF "$ZSHRC_ANCHOR_BEGIN" "$target" || true)"
    end_count="$(grep -cF "$ZSHRC_ANCHOR_END" "$target" || true)"

    if [ "$begin_count" -eq 0 ] && [ "$end_count" -eq 0 ]; then
        backup="$(backup_file "$target")"
        {
            cat "$target"
            printf '\n%s\n' "$block"
        } > "$target.tmp"
        mv "$target.tmp" "$target"
        echo "Backed up $target to $backup and appended managed zsh block"
        return
    fi

    if [ "$begin_count" -ne 1 ] || [ "$end_count" -ne 1 ]; then
        echo "Error: malformed managed zsh block in $target" >&2
        exit 1
    fi

    tmp="$(mktemp)"
    awk -v begin="$ZSHRC_ANCHOR_BEGIN" -v end="$ZSHRC_ANCHOR_END" -v block="$block" '
        $0 == begin {
            if (!printed) {
                print block
                printed = 1
            }
            in_block = 1
            next
        }
        $0 == end {
            in_block = 0
            next
        }
        !in_block {
            print
        }
    ' "$target" > "$tmp"

    if cmp -s "$tmp" "$target"; then
        echo "$target managed zsh block already up to date"
    else
        cp "$tmp" "$target"
        echo "Updated managed zsh block in $target"
    fi
    rm -f "$tmp"
}

install_packages() {
    local missing=()

    if ! command -v zsh >/dev/null 2>&1; then
        missing+=(zsh)
    fi
    if ! command -v git >/dev/null 2>&1; then
        missing+=(git)
    fi

    if [ "${#missing[@]}" -gt 0 ]; then
        sudo apt-get update
        sudo apt-get install -y "${missing[@]}"
    fi
}

install_antidote() {
    if [ -d "$ANTIDOTE_DIR/.git" ]; then
        git -C "$ANTIDOTE_DIR" pull --ff-only
        return
    fi

    if [ -e "$ANTIDOTE_DIR" ]; then
        echo "Error: $ANTIDOTE_DIR exists but is not a git checkout"
        exit 1
    fi

    git clone --depth=1 "$ANTIDOTE_REPO" "$ANTIDOTE_DIR"
}

login_shell_path() {
    local command_path
    command_path="$(command -v zsh)"

    for candidate in "$command_path" /usr/bin/zsh /bin/zsh; do
        if [ -x "$candidate" ] && grep -qxF "$candidate" /etc/shells; then
            printf '%s\n' "$candidate"
            return
        fi
    done

    echo "Error: zsh is installed, but no zsh path is listed in /etc/shells" >&2
    exit 1
}

generate_plugins() {
    local zsh_path="$1"
    local plugins_txt="$TARGET_PLUGINS"
    local plugins_zsh="$TARGET_STATIC_PLUGINS"
    local plugins_tmp="$plugins_zsh.$$"

    if ! grep -Eq '^[[:space:]]*[^#[:space:]]' "$plugins_txt"; then
        : > "$plugins_zsh"
        echo "No Antidote bundles configured; wrote empty $plugins_zsh"
        return
    fi

    if ! ANTIDOTE_DIR="$ANTIDOTE_DIR" \
        PLUGINS_TXT="$plugins_txt" \
        PLUGINS_TMP="$plugins_tmp" \
            "$zsh_path" -fc 'source "$ANTIDOTE_DIR/antidote.zsh"; antidote bundle < "$PLUGINS_TXT" >| "$PLUGINS_TMP"'; then
        rm -f "$plugins_tmp"
        return 1
    fi
    mv "$plugins_tmp" "$plugins_zsh"
}

switch_shell() {
    local zsh_path="$1"
    local user_name
    local passwd_entry
    local current_shell

    user_name="$(id -un)"
    passwd_entry="$(getent passwd "$user_name")"
    current_shell="${passwd_entry##*:}"

    if [ "$current_shell" = "$zsh_path" ]; then
        echo "$zsh_path already set as login shell"
        return
    fi

    sudo chsh -s "$zsh_path" "$user_name"
    echo "Changed login shell for $user_name to $zsh_path"
}

install_packages
install_antidote
deploy_managed_file_with_header "$SOURCE_ZSH_CONFIG" "$TARGET_ZSH_CONFIG" "$SOURCE_ZSH_CONFIG"
deploy_managed_file_with_header "$SOURCE_PLUGINS" "$TARGET_PLUGINS" "$SOURCE_PLUGINS"
deploy_zshrc_block "$TARGET_ZSHRC"
zsh_path="$(login_shell_path)"
generate_plugins "$zsh_path"
switch_shell "$zsh_path"
