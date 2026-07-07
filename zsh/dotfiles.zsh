# Managed by zsh/deploy.sh; deployed header records the checkout path.

export EDITOR="${EDITOR:-vim}"

HISTFILE="${ZDOTDIR:-$HOME}/.zsh_history"
HISTSIZE=10000
SAVEHIST=10000
setopt append_history
setopt share_history
setopt hist_ignore_dups
setopt hist_ignore_space
setopt extended_history
setopt auto_cd
setopt interactive_comments

autoload -Uz colors
colors
PROMPT='%F{green}%n@%m%f:%F{blue}%~%f %# '

_dotfiles_zsh_config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/zsh"
_dotfiles_zsh_plugins_file="$_dotfiles_zsh_config_dir/plugins.txt"
_dotfiles_zsh_plugins_static="$_dotfiles_zsh_config_dir/plugins.zsh"
_dotfiles_zsh_antidote_file="${ZDOTDIR:-$HOME}/.antidote/antidote.zsh"

_dotfiles_zsh_plugins_file_has_bundles() {
    [[ -f "$1" ]] && command grep -Eq '^[[:space:]]*[^#[:space:]]' "$1"
}

_dotfiles_zsh_bundle_plugins() {
    local tmp

    tmp="${_dotfiles_zsh_plugins_static}.$$"
    if antidote bundle < "$_dotfiles_zsh_plugins_file" >| "$tmp"; then
        mv "$tmp" "$_dotfiles_zsh_plugins_static"
    else
        rm -f "$tmp"
        print -ru2 -- "dotfiles zsh: failed to generate $_dotfiles_zsh_plugins_static"
        return 1
    fi
}

if [[ -r "$_dotfiles_zsh_antidote_file" ]]; then
    [[ -f "$_dotfiles_zsh_plugins_file" ]] || touch "$_dotfiles_zsh_plugins_file"
    if _dotfiles_zsh_plugins_file_has_bundles "$_dotfiles_zsh_plugins_file"; then
        if [[ ! "$_dotfiles_zsh_plugins_static" -nt "$_dotfiles_zsh_plugins_file" ]]; then
            source "$_dotfiles_zsh_antidote_file"
            _dotfiles_zsh_bundle_plugins
        fi
    else
        : >| "$_dotfiles_zsh_plugins_static"
    fi
    [[ -r "$_dotfiles_zsh_plugins_static" ]] && source "$_dotfiles_zsh_plugins_static"
fi

unfunction _dotfiles_zsh_bundle_plugins 2>/dev/null || true
unfunction _dotfiles_zsh_plugins_file_has_bundles 2>/dev/null || true
unset _dotfiles_zsh_config_dir
unset _dotfiles_zsh_plugins_file
unset _dotfiles_zsh_plugins_static
unset _dotfiles_zsh_antidote_file

autoload -Uz compinit
compinit
