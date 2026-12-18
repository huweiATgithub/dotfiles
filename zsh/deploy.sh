#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd -P )
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of zsh/deploy.sh is unsupported. Run: %s/setup.sh zsh\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
SOURCE_ZSH_CONFIG="$SCRIPT_DIR/dotfiles.zsh"
SOURCE_CODEX_KEY="$SCRIPT_DIR/codex-key.zsh"
SOURCE_PLUGINS="$SCRIPT_DIR/.zsh_plugins.txt"
SOURCE_STARSHIP_CONFIG="$SCRIPT_DIR/starship.toml"
ZSH_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/zsh"
TARGET_ZSH_CONFIG="$ZSH_CONFIG_DIR/dotfiles.zsh"
TARGET_CODEX_KEY="$ZSH_CONFIG_DIR/codex-key.zsh"
TARGET_PLUGINS="$ZSH_CONFIG_DIR/plugins.txt"
TARGET_STARSHIP_CONFIG="$ZSH_CONFIG_DIR/starship.toml"
TARGET_PRE_COMPINIT_PLUGINS="$ZSH_CONFIG_DIR/plugins.pre-compinit.zsh"
TARGET_POST_COMPINIT_PLUGINS="$ZSH_CONFIG_DIR/plugins.post-compinit.zsh"
TARGET_ZSHENV="${ZDOTDIR:-$HOME}/.zshenv"
TARGET_ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
ANTIDOTE_DIR="${ZDOTDIR:-$HOME}/.antidote"
ANTIDOTE_REPO="https://github.com/mattmc3/antidote.git"
LOCAL_BIN="${DOTFILES_LOCAL_BIN:-$HOME/.local/bin}"
ZSHENV_ANCHOR_BEGIN="# >>> dotfiles zshenv >>>"
ZSHENV_ANCHOR_END="# <<< dotfiles zshenv <<<"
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

zshenv_managed_block() {
    printf '%s\n' "$ZSHENV_ANCHOR_BEGIN"
    printf '%s\n' "# Managed by $SCRIPT_DIR/deploy.sh."
    printf '%s\n' "# Keep compinit in $SOURCE_ZSH_CONFIG instead of Ubuntu's global /etc/zsh/zshrc."
    printf '%s\n' "skip_global_compinit=1"
    printf '%s\n' "$ZSHENV_ANCHOR_END"
}

deploy_zshenv_block() {
    local target="$1"
    local begin_count=0
    local end_count=0
    local block
    local backup
    local tmp

    mkdir -p "$(dirname "$target")"
    block="$(zshenv_managed_block)"

    if [ ! -f "$target" ]; then
        printf '%s\n' "$block" > "$target"
        echo "Created $target with managed zshenv block"
        return
    fi

    begin_count="$(grep -cF "$ZSHENV_ANCHOR_BEGIN" "$target" || true)"
    end_count="$(grep -cF "$ZSHENV_ANCHOR_END" "$target" || true)"

    if [ "$begin_count" -eq 0 ] && [ "$end_count" -eq 0 ]; then
        backup="$(backup_file "$target")"
        {
            cat "$target"
            printf '\n%s\n' "$block"
        } > "$target.tmp"
        mv "$target.tmp" "$target"
        echo "Backed up $target to $backup and appended managed zshenv block"
        return
    fi

    if [ "$begin_count" -ne 1 ] || [ "$end_count" -ne 1 ]; then
        echo "Error: malformed managed zshenv block in $target" >&2
        exit 1
    fi

    tmp="$(mktemp)"
    awk -v begin="$ZSHENV_ANCHOR_BEGIN" -v end="$ZSHENV_ANCHOR_END" -v block="$block" '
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
        echo "$target managed zshenv block already up to date"
    else
        cp "$tmp" "$target"
        echo "Updated managed zshenv block in $target"
    fi
    rm -f "$tmp"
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

require_download_tools() {
    local missing=()
    local tool

    for tool in curl find head install mktemp sed tar uname; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            missing+=("$tool")
        fi
    done

    if [ "${#missing[@]}" -gt 0 ]; then
        echo "Error: missing required download tools: ${missing[*]}" >&2
        exit 1
    fi
}

latest_github_tag() {
    local repo="$1"
    local url
    local tag

    url="$(curl -fsSIL -o /dev/null -w '%{url_effective}' "https://github.com/$repo/releases/latest")"
    tag="${url##*/}"

    if [ -z "$tag" ]; then
        echo "Error: could not determine latest release tag for $repo" >&2
        exit 1
    fi

    printf '%s\n' "$tag"
}

binary_available() {
    local binary="$1"

    if [ -x "$LOCAL_BIN/$binary" ]; then
        echo "$binary already installed at $LOCAL_BIN/$binary"
        return 0
    fi
    if command -v "$binary" >/dev/null 2>&1; then
        echo "$binary already available at $(command -v "$binary")"
        return 0
    fi

    return 1
}

install_release_binary() {
    local binary="$1"
    local repo="$2"
    local tag="$3"
    local asset="$4"
    local tmp_dir
    local archive
    local binary_path
    local url

    if binary_available "$binary"; then
        return
    fi

    mkdir -p "$LOCAL_BIN"
    tmp_dir="$(mktemp -d)"
    archive="$tmp_dir/$asset"
    url="https://github.com/$repo/releases/download/$tag/$asset"

    curl -fL --retry 3 -o "$archive" "$url"
    tar -xzf "$archive" -C "$tmp_dir"

    binary_path="$(find "$tmp_dir" -type f -name "$binary" | head -n 1)"
    if [ -z "$binary_path" ]; then
        rm -rf "$tmp_dir"
        echo "Error: $asset did not contain $binary" >&2
        exit 1
    fi

    install -m 0755 "$binary_path" "$LOCAL_BIN/$binary"
    rm -rf "$tmp_dir"
    echo "Installed $binary $tag to $LOCAL_BIN/$binary"
}

fzf_asset_name() {
    local tag="$1"
    local version="${tag#v}"
    local os
    local arch

    case "$(uname -s)" in
        Linux) os="linux" ;;
        Darwin) os="darwin" ;;
        *)
            echo "Error: unsupported fzf OS: $(uname -s)" >&2
            exit 1
            ;;
    esac

    case "$(uname -m)" in
        x86_64 | amd64) arch="amd64" ;;
        aarch64 | arm64) arch="arm64" ;;
        *)
            echo "Error: unsupported fzf architecture: $(uname -m)" >&2
            exit 1
            ;;
    esac

    printf 'fzf-%s-%s_%s.tar.gz\n' "$version" "$os" "$arch"
}

starship_asset_name() {
    case "$(uname -s):$(uname -m)" in
        Linux:x86_64 | Linux:amd64)
            printf '%s\n' "starship-x86_64-unknown-linux-gnu.tar.gz"
            ;;
        Linux:aarch64 | Linux:arm64)
            printf '%s\n' "starship-aarch64-unknown-linux-musl.tar.gz"
            ;;
        Darwin:x86_64 | Darwin:amd64)
            printf '%s\n' "starship-x86_64-apple-darwin.tar.gz"
            ;;
        Darwin:aarch64 | Darwin:arm64)
            printf '%s\n' "starship-aarch64-apple-darwin.tar.gz"
            ;;
        *)
            echo "Error: unsupported starship platform: $(uname -s) $(uname -m)" >&2
            exit 1
            ;;
    esac
}

zoxide_asset_name() {
    local tag="$1"
    local version="${tag#v}"

    case "$(uname -s):$(uname -m)" in
        Linux:x86_64 | Linux:amd64)
            printf 'zoxide-%s-x86_64-unknown-linux-musl.tar.gz\n' "$version"
            ;;
        Linux:aarch64 | Linux:arm64)
            printf 'zoxide-%s-aarch64-unknown-linux-musl.tar.gz\n' "$version"
            ;;
        Darwin:x86_64 | Darwin:amd64)
            printf 'zoxide-%s-x86_64-apple-darwin.tar.gz\n' "$version"
            ;;
        Darwin:aarch64 | Darwin:arm64)
            printf 'zoxide-%s-aarch64-apple-darwin.tar.gz\n' "$version"
            ;;
        *)
            echo "Error: unsupported zoxide platform: $(uname -s) $(uname -m)" >&2
            exit 1
            ;;
    esac
}

atuin_asset_name() {
    case "$(uname -s):$(uname -m)" in
        Linux:x86_64 | Linux:amd64)
            printf '%s\n' "atuin-x86_64-unknown-linux-gnu.tar.gz"
            ;;
        Linux:aarch64 | Linux:arm64)
            printf '%s\n' "atuin-aarch64-unknown-linux-gnu.tar.gz"
            ;;
        Darwin:aarch64 | Darwin:arm64)
            printf '%s\n' "atuin-aarch64-apple-darwin.tar.gz"
            ;;
        *)
            echo "Error: unsupported atuin platform: $(uname -s) $(uname -m)" >&2
            exit 1
            ;;
    esac
}

install_local_zsh_tools() {
    local tag

    require_download_tools

    if ! binary_available fzf; then
        tag="$(latest_github_tag junegunn/fzf)"
        install_release_binary fzf junegunn/fzf "$tag" "$(fzf_asset_name "$tag")"
    fi

    if ! binary_available starship; then
        tag="$(latest_github_tag starship/starship)"
        install_release_binary starship starship/starship "$tag" "$(starship_asset_name)"
    fi

    if ! binary_available zoxide; then
        tag="$(latest_github_tag ajeetdsouza/zoxide)"
        install_release_binary zoxide ajeetdsouza/zoxide "$tag" "$(zoxide_asset_name "$tag")"
    fi

    if ! binary_available atuin; then
        tag="$(latest_github_tag atuinsh/atuin)"
        install_release_binary atuin atuinsh/atuin "$tag" "$(atuin_asset_name)"
    fi
}

install_antidote() {
    local default_ref
    local default_branch

    if [ -d "$ANTIDOTE_DIR/.git" ]; then
        if [ -n "$(git -C "$ANTIDOTE_DIR" status --porcelain)" ]; then
            echo "Error: $ANTIDOTE_DIR has local changes; refusing to update Antidote checkout" >&2
            exit 1
        fi
        git -C "$ANTIDOTE_DIR" fetch --prune origin
        default_ref="$(git -C "$ANTIDOTE_DIR" symbolic-ref --quiet --short refs/remotes/origin/HEAD || true)"
        default_branch="${default_ref#origin/}"
        default_branch="${default_branch:-main}"
        git -C "$ANTIDOTE_DIR" switch "$default_branch" 2>/dev/null ||
            git -C "$ANTIDOTE_DIR" switch --track "origin/$default_branch"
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

write_plugin_phase_manifest() {
    local phase="$1"
    local target="$2"

    awk -v wanted="$phase" '
        BEGIN { current = "post-compinit" }
        /^[[:space:]]*#/ {
            line = $0
            sub(/^[[:space:]]*#[[:space:]]*/, "", line)
            if (line ~ /^phase:[[:space:]]*/) {
                sub(/^phase:[[:space:]]*/, "", line)
                sub(/[[:space:]]*$/, "", line)
                current = line
            }
            next
        }
        /^[[:space:]]*$/ { next }
        current == wanted { print }
    ' "$TARGET_PLUGINS" > "$target"
}

generate_plugin_phase() {
    local zsh_path="$1"
    local phase="$2"
    local target="$3"
    local phase_manifest="$target.manifest.$$"
    local phase_tmp="$target.$$"

    write_plugin_phase_manifest "$phase" "$phase_manifest"

    if ! grep -Eq '^[[:space:]]*[^#[:space:]]' "$phase_manifest"; then
        : > "$target"
        rm -f "$phase_manifest"
        return
    fi

    if ! ANTIDOTE_DIR="$ANTIDOTE_DIR" \
        PHASE_MANIFEST="$phase_manifest" \
        PHASE_TMP="$phase_tmp" \
            "$zsh_path" -fc 'source "$ANTIDOTE_DIR/antidote.zsh"; antidote bundle < "$PHASE_MANIFEST" >| "$PHASE_TMP"'; then
        rm -f "$phase_manifest" "$phase_tmp"
        return 1
    fi

    mv "$phase_tmp" "$target"
    rm -f "$phase_manifest"
}

generate_plugins() {
    local zsh_path="$1"

    if ! grep -Eq '^[[:space:]]*[^#[:space:]]' "$TARGET_PLUGINS"; then
        : > "$TARGET_PRE_COMPINIT_PLUGINS"
        : > "$TARGET_POST_COMPINIT_PLUGINS"
        echo "No Antidote bundles configured; wrote empty plugin files"
        return
    fi

    generate_plugin_phase "$zsh_path" pre-compinit "$TARGET_PRE_COMPINIT_PLUGINS"
    generate_plugin_phase "$zsh_path" post-compinit "$TARGET_POST_COMPINIT_PLUGINS"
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
install_local_zsh_tools
deploy_managed_file_with_header "$SOURCE_CODEX_KEY" "$TARGET_CODEX_KEY" "$SOURCE_CODEX_KEY"
deploy_managed_file_with_header "$SOURCE_ZSH_CONFIG" "$TARGET_ZSH_CONFIG" "$SOURCE_ZSH_CONFIG"
deploy_managed_file_with_header "$SOURCE_PLUGINS" "$TARGET_PLUGINS" "$SOURCE_PLUGINS"
deploy_managed_file_with_header "$SOURCE_STARSHIP_CONFIG" "$TARGET_STARSHIP_CONFIG" "$SOURCE_STARSHIP_CONFIG"
deploy_zshenv_block "$TARGET_ZSHENV"
deploy_zshrc_block "$TARGET_ZSHRC"
zsh_path="$(login_shell_path)"
generate_plugins "$zsh_path"
switch_shell "$zsh_path"
