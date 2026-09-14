#!/usr/bin/env sh

win() {
    local _dotfiles_imported_path _dotfiles_distro_name
    _dotfiles_imported_path=$(
        _dotfiles_cmd=$(command -v cmd.exe 2>/dev/null) ||
            _dotfiles_cmd=/mnt/c/Windows/System32/cmd.exe
        [ -x "$_dotfiles_cmd" ] || return 1
        command -v wslpath >/dev/null 2>&1 || return 1
        command -v iconv >/dev/null 2>&1 || return 1

        # CMD's process environment includes both system and Windows user paths.
        _dotfiles_windows_env=$("$_dotfiles_cmd" /d /u /c 'set PATH' 2>/dev/null |
            iconv -f UTF-16LE -t UTF-8 2>/dev/null) || return 1
        _dotfiles_windows_path=
        _dotfiles_cr=$(printf '\r')
        while IFS= read -r _dotfiles_env_line; do
            case "$_dotfiles_env_line" in
                [Pp][Aa][Tt][Hh]=*)
                    _dotfiles_windows_path=${_dotfiles_env_line#*=}
                    _dotfiles_windows_path=${_dotfiles_windows_path%"$_dotfiles_cr"}
                    break
                    ;;
            esac
        done <<EOF
$_dotfiles_windows_env
EOF
        [ -n "$_dotfiles_windows_path" ] || return 1

        while [ -n "$_dotfiles_windows_path" ]; do
            case "$_dotfiles_windows_path" in
                *';'*)
                    _dotfiles_windows_dir=${_dotfiles_windows_path%%;*}
                    _dotfiles_windows_path=${_dotfiles_windows_path#*;}
                    ;;
                *)
                    _dotfiles_windows_dir=$_dotfiles_windows_path
                    _dotfiles_windows_path=
                    ;;
            esac
            [ -n "$_dotfiles_windows_dir" ] || continue
            _dotfiles_linux_dir=$(wslpath -u "$_dotfiles_windows_dir" 2>/dev/null) || continue
            case "$_dotfiles_linux_dir" in
                /*) ;;
                *) continue ;;
            esac
            case ":$PATH:" in
                *":$_dotfiles_linux_dir:"*) ;;
                *) PATH="${PATH:+$PATH:}$_dotfiles_linux_dir" ;;
            esac
        done
        printf '%s' "$PATH"
    ) || {
        printf '%s\n' 'win: could not import Windows PATH; check WSL interoperability, wslpath, and iconv.' >&2
        return 1
    }
    _dotfiles_distro_name=${WSL_DISTRO_NAME:-}
    if [ -z "$_dotfiles_distro_name" ]; then
        _dotfiles_distro_name=$(
            _dotfiles_windows_root=$(wslpath -w /) || return 1
            case "$_dotfiles_windows_root" in
                '\\wsl.localhost\'*) _dotfiles_windows_root=${_dotfiles_windows_root#'\\wsl.localhost\'} ;;
                '\\wsl$\'*) _dotfiles_windows_root=${_dotfiles_windows_root#'\\wsl$\'} ;;
                *) return 1 ;;
            esac
            _dotfiles_windows_root=${_dotfiles_windows_root%\\}
            case "$_dotfiles_windows_root" in
                ''|*\\*) return 1 ;;
            esac
            printf '%s' "$_dotfiles_windows_root"
        ) || {
            printf '%s\n' 'win: could not identify the WSL distribution from wslpath -w /.' >&2
            return 1
        }
    fi
    PATH=$_dotfiles_imported_path
    WSL_DISTRO_NAME=$_dotfiles_distro_name
    export PATH WSL_DISTRO_NAME
}
