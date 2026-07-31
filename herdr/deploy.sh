#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)
if [ "$#" -ne 1 ] || [ "$1" != "--dotfiles-setup-child" ]; then
    printf 'Error: direct invocation of herdr/deploy.sh is unsupported. Run: %s/setup.sh herdr\n' "$REPO_ROOT" >&2
    exit 2
fi
shift

SOURCE_CONFIG="$SCRIPT_DIR/config.toml"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET_CONFIG="$CONFIG_HOME/herdr/config.toml"
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
ANCHOR_BEGIN='# >>> dotfiles herdr >>>'
ANCHOR_END='# <<< dotfiles herdr <<<'

herdr_block() {
    cat <<'EOF'
# >>> dotfiles herdr >>>
unalias hr 2>/dev/null

_dotfiles_herdr_create_workspace() {
    local cwd=$1 label=$2 workspace_json duplicate
    if ! workspace_json=$(command herdr workspace list); then
        print -u2 -- 'Error: failed to list Herdr workspaces'
        return 1
    fi
    if ! duplicate=$(print -r -- "$workspace_json" | command jaq -r --arg label "$label" \
        'any(.result.workspaces[]; (.label | gsub("\\."; "_")) == $label)'); then
        print -u2 -- 'Error: failed to parse Herdr workspace labels'
        return 1
    fi
    case "$duplicate" in
        true)
            print -u2 -- "Warning: Herdr workspace label '$label' already exists"
            return 1
            ;;
        false) ;;
        *)
            print -u2 -- 'Error: jaq returned an unexpected duplicate result'
            return 1
            ;;
    esac
    command herdr workspace create --cwd "$cwd" --label "$label" --focus >/dev/null
}

_dotfiles_herdr_server_state() {
    command awk '
        $0 == "status: running" { running++; next }
        $0 == "status: not running" { stopped++; next }
        $0 == "compatible: yes" { compatible++; next }
        /^status: / { other_status++; next }
        /^compatible: / { other_compatible++; next }
        END {
            if (running == 1 && stopped == 0 && other_status == 0 && compatible == 1 && other_compatible == 0) { print "running"; exit 0 }
            if (running == 0 && stopped == 1 && other_status == 0 && compatible == 0 && other_compatible == 0) { print "stopped"; exit 0 }
            exit 1
        }
    '
}

hr() {
    local cwd=$PWD label status_output server_state
    local status_code
    label=$(command basename "$cwd" | command tr . _) || return

    if [[ ${HERDR_ENV:-} == 1 ]]; then
        _dotfiles_herdr_create_workspace "$cwd" "$label"
        return
    fi

    status_output=$(command herdr status server)
    status_code=$?
    if (( status_code != 0 )); then
        print -u2 -- 'Error: failed to inspect the Herdr server'
        return "$status_code"
    fi
    if ! server_state=$(print -r -- "$status_output" | _dotfiles_herdr_server_state); then
        print -u2 -- 'Error: unrecognized or incompatible Herdr server status'
        return 1
    fi
    if [[ $server_state == stopped ]]; then
        command herdr
        return
    fi
    _dotfiles_herdr_create_workspace "$cwd" "$label" || return
    command herdr
}
# <<< dotfiles herdr <<<
EOF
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
        $0 == begin { begin_count++; if (begin_count == 1) begin_line = NR }
        $0 == end { end_count++; if (end_count == 1) end_line = NR }
        END {
            if (begin_count == 0 && end_count == 0) print "marker-free"
            else if (begin_count == 1 && end_count == 1 && begin_line < end_line) printf "managed:%d:%d\n", begin_line, end_line
            else exit 1
        }
    ' "$target"); then
        printf 'Error: malformed dotfiles herdr block in %s\n' "$target" >&2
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
            herdr_block > "$temp_path"
            ;;
        marker-free)
            emit_file_range "$target" 1 0 > "$temp_path"
            printf '\n' >> "$temp_path"
            herdr_block >> "$temp_path"
            ;;
        managed:*)
            managed_lines=${parsed_state#managed:}
            begin_line=${managed_lines%%:*}
            end_line=${managed_lines##*:}
            : > "$temp_path"
            if [ "$begin_line" -gt 1 ]; then
                emit_file_range "$target" 1 "$((begin_line - 1))" >> "$temp_path"
            fi
            herdr_block >> "$temp_path"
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

HERDR_PATH=$(type -P herdr 2>/dev/null || true)
if [ -z "$HERDR_PATH" ] || [ ! -x "$HERDR_PATH" ]; then
    printf 'Error: herdr is not installed or not executable\n' >&2
    exit 1
fi

HERDR_CONFIG_PATH="$SOURCE_CONFIG" "$HERDR_PATH" config check
zshrc_state=$(validate_managed_block "$ZSHRC")

mkdir -p "$(dirname -- "$TARGET_CONFIG")" "$(dirname -- "$ZSHRC")"
config_temp=$(mktemp "$TARGET_CONFIG.tmp.XXXXXX")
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

cp "$SOURCE_CONFIG" "$config_temp"
prepare_zshrc "$ZSHRC" "$zshrc_state" "$zshrc_temp"

if [ "$zshrc_state" = marker-free ]; then
    backup=$(mktemp "$ZSHRC.bak.XXXXXX")
    cp -p "$ZSHRC" "$backup"
fi

deploy_prepared_file "$config_temp" "$TARGET_CONFIG"
config_temp=
deploy_prepared_file "$zshrc_temp" "$ZSHRC"
zshrc_temp=
keep_backup=1
trap - EXIT

printf 'Deployed to %s\n' "$TARGET_CONFIG"
printf 'Updated %s\n' "$ZSHRC"
