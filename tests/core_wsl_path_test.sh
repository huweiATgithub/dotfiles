#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

mkdir -p "$TMP_DIR/bin" "$TMP_DIR/linux-bin" "$TMP_DIR/windows-bin"
cat > "$TMP_DIR/bin/cmd.exe" <<'EOF'
#!/bin/sh
[ "$*" = '/d /u /c set PATH' ] || exit 91
printf 'called\n' >> "$WSL_PATH_TEST_CMD_LOG"
[ "${WSL_PATH_TEST_CMD_FAIL:-0}" = 0 ] || exit 1
printf '%s\r\n' \
    'PATHEXT=.COM;.EXE' \
    'Path=C:\Windows\System32;D:\User Apps\Zed\bin;D:\用户工具;D:\A&B (tools);D:\Probe;;C:\Windows\System32;invalid;relative;' \
    'PathOther=D:\Unrelated' |
    iconv -f UTF-8 -t UTF-16LE
EOF
cat > "$TMP_DIR/bin/wslpath" <<'EOF'
#!/bin/sh
if [ "$*" = '-w /' ]; then
    printf '%s\n' "${WSL_PATH_TEST_ROOT:-\\\\wsl.localhost\\Test-Distro\\}"
    exit 0
fi
[ "$#" -eq 2 ] && [ "$1" = -u ] || exit 92
case "$2" in
    'C:\Windows\System32') printf '/mnt/c/Windows/System32\n' ;;
    'D:\User Apps\Zed\bin') printf '/mnt/d/User Apps/Zed/bin\n' ;;
    'D:\用户工具') printf '/mnt/d/用户工具\n' ;;
    'D:\A&B (tools)') printf '/mnt/d/A&B (tools)\n' ;;
    'D:\Probe') printf '%s\n' "$WSL_PATH_TEST_WINDOWS_BIN" ;;
    relative) printf 'relative\n' ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$TMP_DIR/bin/cmd.exe" "$TMP_DIR/bin/wslpath"
printf '%s\n' '#!/bin/sh' 'printf "linux\n"' > "$TMP_DIR/linux-bin/path-priority-probe"
printf '%s\n' '#!/bin/sh' 'printf "windows\n"' > "$TMP_DIR/windows-bin/path-priority-probe"
chmod +x "$TMP_DIR/linux-bin/path-priority-probe" "$TMP_DIR/windows-bin/path-priority-probe"
export WSL_PATH_TEST_WINDOWS_BIN="$TMP_DIR/windows-bin"
export WSL_PATH_TEST_CMD_LOG="$TMP_DIR/cmd.log"

initial_path="$TMP_DIR/linux-bin:$TMP_DIR/bin:/usr/bin:/bin:/mnt/c/Windows/System32:/usr/bin"
expected_path="$initial_path:/mnt/d/User Apps/Zed/bin:/mnt/d/用户工具:/mnt/d/A&B (tools):$TMP_DIR/windows-bin"

for shell_name in sh bash zsh; do
    shell_bin=$(command -v "$shell_name") || continue
    rm -f "$WSL_PATH_TEST_CMD_LOG"
    actual_path=$(PATH="$initial_path" "$shell_bin" -fc '
        unset WSL_DISTRO_NAME WSL_INTEROP
        . "$1"
        . "$1"
        command -v win >/dev/null || exit 93
        printf "%s" "$PATH"
    ' "$shell_name" "$ROOT_DIR/core/wsl-path.sh" 2> "$TMP_DIR/stderr")
    if [ "$actual_path" != "$initial_path" ] || [ -s "$TMP_DIR/stderr" ] || [ -e "$WSL_PATH_TEST_CMD_LOG" ]; then
        printf 'FAIL: sourcing in %s ran Windows discovery or changed PATH\n' "$shell_name" >&2
        exit 1
    fi

    actual_path=$(PATH="$initial_path" "$shell_bin" -fc '
        unset WSL_DISTRO_NAME WSL_INTEROP
        . "$1"
        _dotfiles_imported_path=unchanged
        win || exit 93
        win || exit 93
        [ "$(/bin/sh -c '\''printf "%s" "$WSL_DISTRO_NAME"'\'')" = Test-Distro ] || exit 93
        [ "$(path-priority-probe)" = linux ] || exit 93
        [ "$_dotfiles_imported_path" = unchanged ] || exit 93
        [ "${_dotfiles_cmd+x}${_dotfiles_windows_env+x}${_dotfiles_windows_path+x}${_dotfiles_cr+x}${_dotfiles_env_line+x}${_dotfiles_windows_dir+x}${_dotfiles_linux_dir+x}" = "" ] || exit 93
        /bin/sh -c '\''printf "%s" "$PATH"'\''
    ' "$shell_name" "$ROOT_DIR/core/wsl-path.sh" 2> "$TMP_DIR/stderr")
    if [ "$actual_path" != "$expected_path" ] || [ -s "$TMP_DIR/stderr" ]; then
        printf 'FAIL: %s did not preserve and deduplicate system and user paths\n' "$shell_name" >&2
        exit 1
    fi

    for windows_root in '\\wsl$\Custom Distro\' '\\wsl.localhost\Custom Distro\'; do
        WSL_PATH_TEST_ROOT="$windows_root" PATH="$initial_path" "$shell_bin" -fc '
            unset WSL_DISTRO_NAME
            . "$1"
            win || exit 93
            [ "$WSL_DISTRO_NAME" = "Custom Distro" ] || exit 93
        ' "$shell_name" "$ROOT_DIR/core/wsl-path.sh"
    done

    WSL_PATH_TEST_ROOT=invalid PATH="$initial_path" "$shell_bin" -fc '
        . "$1"
        WSL_DISTRO_NAME=Existing-Distro
        win || exit 93
        [ "$(/bin/sh -c '\''printf "%s" "$WSL_DISTRO_NAME"'\'')" = Existing-Distro ] || exit 93
        unset WSL_DISTRO_NAME
        before=$PATH
        if win; then exit 93; fi
        [ "$PATH" = "$before" ] && [ "${WSL_DISTRO_NAME+x}" = "" ] || exit 93
    ' "$shell_name" "$ROOT_DIR/core/wsl-path.sh" 2> "$TMP_DIR/stderr"

    actual_path=$(WSL_PATH_TEST_CMD_FAIL=1 PATH="$initial_path" "$shell_bin" -fc '
        unset WSL_DISTRO_NAME WSL_INTEROP
        . "$1"
        if win; then exit 93; fi
        printf "%s" "$PATH"
    ' "$shell_name" "$ROOT_DIR/core/wsl-path.sh" 2> "$TMP_DIR/stderr")
    if [ "$actual_path" != "$initial_path" ] || ! grep -q '^win: could not import Windows PATH;' "$TMP_DIR/stderr"; then
        printf 'FAIL: %s did not report an import failure while preserving PATH\n' "$shell_name" >&2
        exit 1
    fi
done

printf 'core WSL PATH tests passed\n'
