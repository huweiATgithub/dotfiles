#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of vim/deploy.sh is unsupported. Run: %s/setup.sh vim\n' "$REPO_ROOT" >&2
    exit 2
fi
shift
# shellcheck source=../core/env.sh
. "$SCRIPT_DIR/../core/env.sh"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
LOCAL_BIN="$HOME/.local/bin"
NVIM_MIN_VERSION="0.11.3"
NVIM_INSTALL_DIR="$DATA_HOME/dotfiles/nvim-linux-x86_64"
NVIM_PYTHON_ENV="$DATA_HOME/dotfiles/nvim-python"
NVIM_REQUIREMENTS="$SCRIPT_DIR/requirements-neovim.txt"
PROVIDER_CONFIG="$HOME/.vim/dotfiles-providers.vim"
NODE_BIN=""
NODE_PATH=""
NPM_PATH=""
RAW_NODE_HOST=""
NODE_HOST=""
LEGACY_NODE_HOST_WRAPPER="$DATA_HOME/dotfiles/nvim-node-host"
UV_PATH=""
NVIM_PATH=""
EDITOR_ANCHOR_BEGIN='# >>> dotfiles nvim editor >>>'
EDITOR_ANCHOR_END='# <<< dotfiles nvim editor <<<'

case "${SHELL:-}" in
    bash|*/bash)
        EDITOR_RC="$HOME/.bashrc"
        ;;
    zsh|*/zsh)
        EDITOR_RC="${ZDOTDIR:-$HOME}/.zshrc"
        ;;
    *)
        printf 'Unsupported configured shell for Neovim editor deployment: %s\n' "${SHELL:-<unset>}" >&2
        exit 1
        ;;
esac

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

version_ge() {
    [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n 1)" = "$2" ]
}

nvim_version() {
    "$1" --version 2>/dev/null | sed -n '1s/^NVIM v//p' | awk '{print $1}'
}

single_quote() {
    printf "%s" "$1" | sed "s/'/''/g"
}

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

resolve_valid_nvim() {
    local candidate=${1:-}
    local candidate_dir
    local candidate_name
    local version

    [ -n "$candidate" ] || return 1
    [ -f "$candidate" ] && [ -x "$candidate" ] || return 1
    candidate_name=${candidate##*/}
    candidate_dir=$(cd -- "$(dirname -- "$candidate")" && pwd -P) || return 1
    candidate="$candidate_dir/$candidate_name"
    version=$(nvim_version "$candidate" || true)
    [ -n "$version" ] && version_ge "$version" "$NVIM_MIN_VERSION" || return 1
    printf '%s\n' "$candidate"
}

ensure_vim() {
    if command_exists vim; then
        return
    fi

    sudo apt-get update
    sudo apt-get install -y vim
}

install_nvim_archive() (
    local managed_root="$DATA_HOME/dotfiles"
    local launcher="$LOCAL_BIN/nvim"
    local workdir
    local archive
    local staged_install
    local backup_install
    local launcher_workdir=""
    local staged_launcher=""
    local backup_launcher=""
    local previous_moved=0
    local new_installed=0
    local launcher_had_previous=0
    local launcher_commit_attempted=0
    local committed=0

    mkdir -p "$managed_root" "$LOCAL_BIN"
    workdir=$(mktemp -d "$managed_root/.nvim-install.XXXXXX")
    archive="$workdir/nvim-linux-x86_64.tar.gz"
    staged_install="$workdir/nvim-linux-x86_64"
    backup_install="$workdir/previous-install"

    cleanup_nvim_update() {
        local status=$1
        local install_restore_failed=0
        local launcher_restore_failed=0
        trap - EXIT

        if [ "$committed" -ne 1 ]; then
            if [ "$new_installed" -eq 1 ]; then
                if ! rm -rf "$NVIM_INSTALL_DIR"; then
                    printf 'Failed to remove partially committed Neovim installation: %s\n' "$NVIM_INSTALL_DIR" >&2
                fi
            fi
            if [ "$previous_moved" -eq 1 ]; then
                if [ ! -e "$backup_install" ] && [ ! -L "$backup_install" ]; then
                    printf 'Previous Neovim backup is missing: %s\n' "$backup_install" >&2
                    install_restore_failed=1
                elif ! mv -T "$backup_install" "$NVIM_INSTALL_DIR"; then
                    printf 'Failed to restore previous Neovim installation from %s\n' "$backup_install" >&2
                    install_restore_failed=1
                fi
            fi

            if [ "$launcher_commit_attempted" -eq 1 ]; then
                if ! rm -rf "$launcher"; then
                    printf 'Failed to remove partially committed Neovim launcher: %s\n' "$launcher" >&2
                fi
                if [ "$launcher_had_previous" -eq 1 ]; then
                    if [ ! -e "$backup_launcher" ] && [ ! -L "$backup_launcher" ]; then
                        printf 'Previous Neovim launcher backup is missing: %s\n' "$backup_launcher" >&2
                        launcher_restore_failed=1
                    elif ! mv -T "$backup_launcher" "$launcher"; then
                        printf 'Failed to restore previous Neovim launcher from %s\n' "$backup_launcher" >&2
                        launcher_restore_failed=1
                    fi
                elif [ -e "$launcher" ] || [ -L "$launcher" ]; then
                    launcher_restore_failed=1
                fi
            fi
        fi

        if [ "$install_restore_failed" -eq 0 ]; then
            if ! rm -rf "$workdir"; then
                printf 'Failed to clean Neovim transaction directory: %s\n' "$workdir" >&2
                [ "$status" -ne 0 ] || status=1
            fi
        else
            printf 'Neovim recovery state retained at %s\n' "$workdir" >&2
        fi

        if [ -n "$launcher_workdir" ]; then
            if [ "$launcher_restore_failed" -eq 0 ]; then
                if ! rm -rf "$launcher_workdir"; then
                    printf 'Failed to clean Neovim launcher transaction directory: %s\n' "$launcher_workdir" >&2
                    [ "$status" -ne 0 ] || status=1
                fi
            else
                printf 'Neovim launcher recovery state retained at %s\n' "$launcher_workdir" >&2
            fi
        fi
        exit "$status"
    }
    trap 'cleanup_nvim_update "$?"' EXIT

    curl -fL -o "$archive" \
        https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz
    tar -C "$workdir" -xzf "$archive"
    if [ ! -x "$staged_install/bin/nvim" ]; then
        printf 'Downloaded Neovim archive has no executable bin/nvim\n' >&2
        exit 1
    fi

    launcher_workdir=$(mktemp -d "$LOCAL_BIN/.nvim-launcher.XXXXXX")
    staged_launcher="$launcher_workdir/new"
    backup_launcher="$launcher_workdir/previous"
    ln -s "$NVIM_INSTALL_DIR/bin/nvim" "$staged_launcher"
    if [ -e "$launcher" ] || [ -L "$launcher" ]; then
        cp -a "$launcher" "$backup_launcher"
        launcher_had_previous=1
    fi

    if [ -e "$NVIM_INSTALL_DIR" ] || [ -L "$NVIM_INSTALL_DIR" ]; then
        mv -T "$NVIM_INSTALL_DIR" "$backup_install"
        previous_moved=1
    fi
    if ! mv -T "$staged_install" "$NVIM_INSTALL_DIR"; then
        printf 'Failed to commit staged Neovim installation\n' >&2
        exit 1
    fi
    new_installed=1
    launcher_commit_attempted=1
    if ! mv -Tf "$staged_launcher" "$launcher"; then
        printf 'Failed to update Neovim launcher symlink\n' >&2
        exit 1
    fi
    committed=1
)

ensure_nvim() {
    local path_nvim
    path_nvim=$(type -P nvim 2>/dev/null || true)
    if NVIM_PATH=$(resolve_valid_nvim "$path_nvim"); then
        return
    fi

    local arch
    arch=$(uname -m)
    case "$arch" in
        x86_64|amd64)
            ;;
        *)
            printf 'Unsupported Neovim binary architecture: %s\n' "$arch" >&2
            exit 1
            ;;
    esac

    install_nvim_archive
    if ! NVIM_PATH=$(resolve_valid_nvim "$LOCAL_BIN/nvim"); then
        printf 'Managed Neovim executable is missing, invalid, or too old: %s\n' "$LOCAL_BIN/nvim" >&2
        exit 1
    fi
}

editor_block() {
    printf '%s\n' \
        "$EDITOR_ANCHOR_BEGIN" \
        'if command -v nvim >/dev/null 2>&1; then' \
        '    export EDITOR=nvim' \
        'elif [ -z "${EDITOR:-}" ]; then' \
        '    export EDITOR=vim' \
        'fi' \
        '# Escape nvim so an existing alias cannot redirect these mappings.' \
        "alias vim='\\nvim'" \
        "alias vi='\\nvim'" \
        "alias v='\\nvim'" \
        "$EDITOR_ANCHOR_END"
}

validate_editor_block() {
    local target=$1
    local state

    if [ -L "$target" ]; then
        printf 'Editor block target must not be a symbolic link: %s\n' "$target" >&2
        return 1
    fi

    if [ ! -e "$target" ]; then
        printf '%s\n' missing
        return
    fi

    if [ ! -f "$target" ]; then
        printf 'Editor block target is not a regular file: %s\n' "$target" >&2
        return 1
    fi

    if ! state=$(awk -v begin="$EDITOR_ANCHOR_BEGIN" -v end="$EDITOR_ANCHOR_END" '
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
        printf 'Malformed dotfiles Neovim editor block in %s\n' "$target" >&2
        return 1
    fi

    printf '%s\n' "$state"
}

emit_without_editor_block() {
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

deploy_editor_block() (
    local target=$1
    local state
    local target_dir
    local backup=""
    local tmp=""
    local begin_line
    local end_line
    local committed=0

    cleanup_editor_block_deploy() {
        local status=$1
        trap - EXIT

        if [ -n "$tmp" ] && { [ -e "$tmp" ] || [ -L "$tmp" ]; }; then
            if ! rm -f -- "$tmp"; then
                [ "$status" -ne 0 ] || status=1
            fi
        fi
        if [ "$committed" -ne 1 ] && [ -n "$backup" ] && { [ -e "$backup" ] || [ -L "$backup" ]; }; then
            if ! rm -f -- "$backup"; then
                [ "$status" -ne 0 ] || status=1
            fi
        fi
        exit "$status"
    }
    trap 'cleanup_editor_block_deploy "$?"' EXIT

    if ! state=$(validate_editor_block "$target"); then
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

    tmp=$(mktemp "$target_dir/.dotfiles-nvim-editor.XXXXXX")
    if [ -f "$target" ] && ! cp -p -- "$target" "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    if ! {
        case "$state" in
            missing)
                :
                ;;
            marker-free)
                cat -- "$target"
                ;;
            managed:*)
                IFS=: read -r _ begin_line end_line <<< "$state"
                emit_without_editor_block "$target" "$begin_line" "$end_line"
                ;;
        esac
    } > "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    if [ -s "$tmp" ] && [ -n "$(tail -c 1 -- "$tmp")" ]; then
        if ! printf '\n' >> "$tmp"; then
            rm -f -- "$tmp"
            return 1
        fi
    fi
    if ! editor_block >> "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    if [ -f "$target" ] && cmp -s -- "$tmp" "$target"; then
        rm -f -- "$tmp"
        return
    fi

    if ! mv -f -- "$tmp" "$target"; then
        rm -f -- "$tmp"
        return 1
    fi
    committed=1
)

deploy_configs() {
    cp -r "$SCRIPT_DIR/.vimrc" "$SCRIPT_DIR/.ideavimrc" "$SCRIPT_DIR/.vim" "$HOME/"
    mkdir -p "$CONFIG_HOME/nvim"
    cp "$SCRIPT_DIR/init.vim" "$CONFIG_HOME/nvim/"
}

install_vim_plug() (
    local target="$HOME/.vim/autoload/plug.vim"
    local etag="$target.etag"
    local target_tmp
    local etag_tmp
    local http_status
    local curl_args=(-fL --create-dirs)

    mkdir -p "$(dirname -- "$target")"
    target_tmp=$(mktemp "$target.tmp.XXXXXX")
    etag_tmp=$(mktemp "$etag.tmp.XXXXXX")
    trap 'rm -f -- "$target_tmp" "$etag_tmp"' EXIT

    if [ -f "$target" ] && [ -s "$etag" ]; then
        curl_args+=(--etag-compare "$etag")
    fi

    http_status=$(curl "${curl_args[@]}" \
        --etag-save "$etag_tmp" \
        --output "$target_tmp" \
        --write-out '%{http_code}' \
        https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim)

    case "$http_status" in
        200)
            if [ ! -s "$target_tmp" ] || [ ! -s "$etag_tmp" ]; then
                printf 'Downloaded vim-plug or its ETag is empty\n' >&2
                exit 1
            fi
            mv -f -- "$target_tmp" "$target"
            mv -f -- "$etag_tmp" "$etag"
            ;;
        304)
            ;;
        *)
            printf 'Unexpected HTTP status while checking vim-plug: %s\n' "$http_status" >&2
            exit 1
            ;;
    esac
)

ensure_uv() {
    local path_uv
    path_uv=$(type -P uv 2>/dev/null || true)
    if UV_PATH=$(resolve_valid_uv "$path_uv"); then
        return
    fi

    if UV_PATH=$(resolve_valid_uv "$LOCAL_BIN/uv"); then
        return
    fi

    printf 'uv is required for the Neovim Python provider. Run: %s/setup.sh vim\n' "$REPO_ROOT" >&2
    exit 1
}

ensure_python_provider() {
    if [ ! -x "$NVIM_PYTHON_ENV/bin/python" ]; then
        "$UV_PATH" venv "$NVIM_PYTHON_ENV"
    fi
    "$UV_PATH" pip install --python "$NVIM_PYTHON_ENV/bin/python" -r "$NVIM_REQUIREMENTS"
}

select_node_runtime() {
    local bin=${1:-}
    local canonical_bin
    local node_path
    local npm_path

    case "$bin" in
        /*)
            ;;
        *)
            return 1
            ;;
    esac

    canonical_bin=$(cd -- "$bin" 2>/dev/null && pwd -P) || return 1
    node_path="$canonical_bin/node"
    npm_path="$canonical_bin/npm"
    if [ ! -f "$node_path" ] || [ ! -x "$node_path" ] ||
        [ ! -f "$npm_path" ] || [ ! -x "$npm_path" ]; then
        return 1
    fi
    if ! PATH="$canonical_bin:$PATH" "$node_path" --version >/dev/null 2>&1; then
        return 1
    fi
    if ! PATH="$canonical_bin:$PATH" "$npm_path" --version >/dev/null 2>&1; then
        return 1
    fi

    NODE_BIN="$canonical_bin"
    NODE_PATH="$node_path"
    NPM_PATH="$npm_path"
}

resolve_node_runtime() {
    local bin
    local -a path_entries
    IFS=: read -r -a path_entries <<< "$PATH"
    for bin in "${path_entries[@]}"; do
        [ -n "$bin" ] || continue
        if select_node_runtime "$bin"; then
            return
        fi
    done

    if [ -n "${NVM_BIN:-}" ] && select_node_runtime "$NVM_BIN"; then
        return
    fi

    local nvm_versions="$HOME/.nvm/versions/node"
    if [ -d "$nvm_versions" ]; then
        while IFS= read -r bin; do
            if select_node_runtime "$bin/bin"; then
                return
            fi
        done < <(find "$nvm_versions" -mindepth 1 -maxdepth 1 -type d | sort -Vr)
    fi

    return 1
}

ensure_node_runtime() {
    if ! resolve_node_runtime; then
        printf 'Node.js and npm are required for coc.nvim and the Neovim Node provider.\n' >&2
        printf 'Install Node through nvm and rerun this deployment.\n' >&2
        exit 1
    fi

    PATH="$NODE_BIN:$PATH"
    export PATH
}

ensure_node_provider() {
    local npm_prefix
    local canonical_prefix
    local raw_host_dir
    local raw_host_name
    npm_prefix=$("$NPM_PATH" prefix -g)
    case "$npm_prefix" in
        /*)
            ;;
        *)
            printf 'npm global prefix is not an absolute directory: %s\n' "$npm_prefix" >&2
            exit 1
            ;;
    esac
    canonical_prefix=$(cd -- "$npm_prefix" 2>/dev/null && pwd -P) || {
        printf 'npm global prefix cannot be resolved: %s\n' "$npm_prefix" >&2
        exit 1
    }

    RAW_NODE_HOST="$canonical_prefix/bin/neovim-node-host"
    if [ ! -x "$RAW_NODE_HOST" ]; then
        "$NPM_PATH" install -g neovim
    fi
    if [ ! -f "$RAW_NODE_HOST" ] || [ ! -x "$RAW_NODE_HOST" ]; then
        printf 'Neovim Node provider host is not executable: %s\n' "$RAW_NODE_HOST" >&2
        exit 1
    fi
    raw_host_name=${RAW_NODE_HOST##*/}
    raw_host_dir=$(cd -- "$(dirname -- "$RAW_NODE_HOST")" && pwd -P) || {
        printf 'Neovim Node provider host directory cannot be resolved: %s\n' "$RAW_NODE_HOST" >&2
        exit 1
    }
    RAW_NODE_HOST="$raw_host_dir/$raw_host_name"

    if ! "$NODE_PATH" "$RAW_NODE_HOST" --version >/dev/null 2>&1; then
        printf 'Neovim Node provider host probe failed: %s\n' "$RAW_NODE_HOST" >&2
        exit 1
    fi
    NODE_HOST="$RAW_NODE_HOST"
}

write_provider_config() (
    local python_path="$NVIM_PYTHON_ENV/bin/python"
    local provider_dir
    local provider_tmp

    for required_path in "$python_path" "$NODE_PATH" "$NODE_HOST"; do
        case "$required_path" in
            /*)
                ;;
            *)
                printf 'Provider executable path is not absolute: %s\n' "$required_path" >&2
                exit 1
                ;;
        esac
        if [ ! -f "$required_path" ] || [ ! -x "$required_path" ]; then
            printf 'Provider executable is missing or not executable: %s\n' "$required_path" >&2
            exit 1
        fi
    done

    provider_dir=$(dirname -- "$PROVIDER_CONFIG")
    mkdir -p "$provider_dir"
    provider_tmp=$(mktemp "$provider_dir/.dotfiles-providers.XXXXXX")
    cleanup_provider_config() {
        local status=$1
        trap - EXIT
        rm -f "$provider_tmp"
        exit "$status"
    }
    trap 'cleanup_provider_config "$?"' EXIT

    {
        printf '" Generated by dotfiles vim/deploy.sh. Do not edit by hand.\n'
        printf "let \$PATH = '%s:' . \$PATH\n" "$(single_quote "$NODE_BIN")"
        printf "let g:python3_host_prog = '%s'\n" "$(single_quote "$python_path")"
        printf "let g:coc_node_path = '%s'\n" "$(single_quote "$NODE_PATH")"
        printf "let g:node_host_prog = '%s'\n" "$(single_quote "$NODE_HOST")"
    } > "$provider_tmp"
    mv "$provider_tmp" "$PROVIDER_CONFIG"

    if [ -e "$LEGACY_NODE_HOST_WRAPPER" ] || [ -L "$LEGACY_NODE_HOST_WRAPPER" ]; then
        rm -f "$LEGACY_NODE_HOST_WRAPPER"
    fi
)

install_plugins() {
    case "$NVIM_PATH" in
        /*)
            ;;
        *)
            printf 'Neovim executable path is not absolute: %s\n' "$NVIM_PATH" >&2
            exit 1
            ;;
    esac
    if [ ! -f "$NVIM_PATH" ] || [ ! -x "$NVIM_PATH" ]; then
        printf 'Neovim executable is missing or not executable: %s\n' "$NVIM_PATH" >&2
        exit 1
    fi
    "$NVIM_PATH" --headless +PlugInstall +qall
}

ensure_vim
ensure_nvim
deploy_editor_block "$EDITOR_RC"
ensure_uv
ensure_node_runtime
deploy_configs
install_vim_plug
ensure_python_provider
ensure_node_provider
write_provider_config
install_plugins
