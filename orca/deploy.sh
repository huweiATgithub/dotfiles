#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of orca/deploy.sh is unsupported. Run: %s/setup.sh orca\n' "$REPO_ROOT" >&2
    exit 2
fi
shift

SOURCE_CONFIG="$SCRIPT_DIR/keybindings.json"
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
ANCHOR_BEGIN='# >>> dotfiles orca >>>'
ANCHOR_END='# <<< dotfiles orca <<<'

orca_block() {
    printf '%s\n' "$ANCHOR_BEGIN"
    cat "$SCRIPT_DIR/or.zsh"
    printf '%s\n' "$ANCHOR_END"
}

validate_managed_block() {
    local target=$1 state
    if [ ! -e "$target" ]; then
        printf '%s\n' missing
        return
    fi
    if [ ! -f "$target" ]; then
        printf 'Error: managed block target is not a regular file: %s\n' "$target" >&2
        return 1
    fi
    if ! state=$(awk -v begin="$ANCHOR_BEGIN" -v end="$ANCHOR_END" '
        $0 == begin || $0 == "# >>> dotfiles herdr >>>" { begin_count++; begin_line = NR; legacy = ($0 != begin) }
        $0 == end || $0 == "# <<< dotfiles herdr <<<" { end_count++; end_line = NR; old_end = ($0 != end) }
        END {
            if (begin_count == 0 && end_count == 0) print "marker-free"
            else if (begin_count == 1 && end_count == 1 && begin_line < end_line && legacy == old_end)
                printf "%s:%d:%d\n", legacy ? "legacy" : "managed", begin_line, end_line
            else exit 1
        }
    ' "$target"); then
        printf 'Error: malformed dotfiles orca/herdr block in %s\n' "$target" >&2
        return 1
    fi
    printf '%s\n' "$state"
}

emit_file_range() {
    local target=$1 first=$2 last=$3 line line_number=0 terminated
    while true; do
        line=
        if IFS= read -r line; then
            terminated=1
        else
            [ -n "$line" ] || break
            terminated=0
        fi
        line_number=$((line_number + 1))
        if [ "$line_number" -ge "$first" ] && { [ "$last" -eq 0 ] || [ "$line_number" -le "$last" ]; }; then
            printf '%s' "$line"
            if [ "$terminated" -eq 1 ]; then
                printf '\n'
            fi
        fi
        [ "$terminated" -eq 1 ] || break
    done < "$target"
}

prepare_zshrc() {
    local target=$1 parsed_state=$2 temp_path=$3 managed_lines begin_line end_line
    case "$parsed_state" in
        missing)
            orca_block > "$temp_path"
            ;;
        marker-free)
            emit_file_range "$target" 1 0 > "$temp_path"
            printf '\n' >> "$temp_path"
            orca_block >> "$temp_path"
            ;;
        managed:*|legacy:*)
            managed_lines=${parsed_state#*:}
            begin_line=${managed_lines%%:*}
            end_line=${managed_lines##*:}
            : > "$temp_path"
            if [ "$begin_line" -gt 1 ]; then
                emit_file_range "$target" 1 "$((begin_line - 1))" >> "$temp_path"
            fi
            orca_block >> "$temp_path"
            emit_file_range "$target" "$((end_line + 1))" 0 >> "$temp_path"
            ;;
        *)
            printf 'Error: invalid managed block state: %s\n' "$parsed_state" >&2
            return 1
            ;;
    esac
}

deploy_prepared_file() {
    local temp_path=$1 target=$2
    if [ -f "$target" ] && cmp -s "$temp_path" "$target"; then
        rm -f -- "$temp_path"
        return
    fi
    mv -f -- "$temp_path" "$target"
}

windows_client_home() {
    local cmd profile
    cmd=$(type -P cmd.exe) || cmd=/mnt/c/Windows/System32/cmd.exe
    profile=$("$cmd" /d /u /c 'set USERPROFILE' 2>/dev/null |
        iconv -f UTF-16LE -t UTF-8 | grep -i '^USERPROFILE=') || return 1
    profile=${profile#*=}
    profile=${profile%$'\r'}
    [[ -n $profile ]] || return 1
    wslpath -u "$profile"
}

zshrc_state=$(validate_managed_block "$ZSHRC")

# setup.sh detects WSL even in remote shells without WSL_DISTRO_NAME.
if [[ -n ${DOTFILES_WSL_SHELL:-} ]]; then
    platform=win32
    if ! client_home=$(windows_client_home) || [[ $client_home != /* || ! -d $client_home ]]; then
        printf '%s\n' 'Warning: Windows profile unavailable. Run .\setup.ps1 orca on the desktop for shortcuts.' >&2
        client_home=
    fi
else
    client_home=$HOME
    case "$(uname -s)" in
        Darwin) platform=darwin ;;
        *) platform=linux ;;
    esac
fi

mkdir -p "$(dirname -- "$ZSHRC")"
config_temp=
zshrc_temp=$(mktemp "$ZSHRC.tmp.XXXXXX")
backup=
keep_backup=0

cleanup() {
    rm -f -- "${config_temp:-}" "${zshrc_temp:-}"
    if [ "$keep_backup" -eq 0 ] && [ -n "${backup:-}" ]; then
        rm -f -- "$backup"
    fi
}
trap cleanup EXIT

merge_keybindings() {
    jaq -se --arg platform "$platform" --slurpfile source "$SOURCE_CONFIG" -f "$SCRIPT_DIR/merge.jq"
}

if [[ -n $client_home ]]; then
    TARGET_CONFIG="$client_home/.orca/keybindings.json"
    mkdir -p "$client_home/.orca"
    config_temp=$(mktemp "$TARGET_CONFIG.tmp.XXXXXX")
    if [ -f "$TARGET_CONFIG" ]; then
        merge_keybindings < "$TARGET_CONFIG" > "$config_temp"
    elif [ -e "$TARGET_CONFIG" ]; then
        printf 'Error: expected a regular file: %s\n' "$TARGET_CONFIG" >&2
        exit 1
    else
        printf '{"version":1}\n' | merge_keybindings > "$config_temp"
    fi
fi
prepare_zshrc "$ZSHRC" "$zshrc_state" "$zshrc_temp"

if [[ $zshrc_state = marker-free || $zshrc_state = legacy:* ]]; then
    backup=$(mktemp "$ZSHRC.bak.XXXXXX")
    cp -p "$ZSHRC" "$backup"
fi

if [[ -n $config_temp ]]; then
    if [ -f "$TARGET_CONFIG" ] && ! cmp -s "$config_temp" "$TARGET_CONFIG"; then
        cp -p "$TARGET_CONFIG" "$(mktemp "$TARGET_CONFIG.bak.XXXXXX")"
    fi
    deploy_prepared_file "$config_temp" "$TARGET_CONFIG"
    config_temp=
    printf 'Deployed to %s\n' "$TARGET_CONFIG"
fi
deploy_prepared_file "$zshrc_temp" "$ZSHRC"
zshrc_temp=
keep_backup=1
trap - EXIT

printf 'Updated %s\n' "$ZSHRC"
