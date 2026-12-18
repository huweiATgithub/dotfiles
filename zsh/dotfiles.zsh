# Managed by zsh/deploy.sh; deployed header records the checkout path.

typeset -U path PATH

if [[ -o interactive && -z "${MANPATH:-}" ]]; then
    # Keep default manuals available, but defer their discovery until man is used.
    export MANPATH=:
fi

if command -v nvim >/dev/null 2>&1; then
    export EDITOR="nvim"
elif [[ -z "${EDITOR:-}" ]]; then
    export EDITOR="vim"
fi

if whence -p nvim >/dev/null 2>&1; then
    # Escape the selected command so an existing alias cannot redirect these mappings.
    alias vim='\nvim'
    alias vi='\nvim'
    alias v='\nvim'
elif whence -p vim >/dev/null 2>&1; then
    alias vi='\vim'
    alias v='\vim'
elif whence -p vi >/dev/null 2>&1; then
    alias v='\vi'
fi

# Atuin is the managed history provider; keep zsh from maintaining a second one.
HISTSIZE=0
SAVEHIST=0
unset HISTFILE
unsetopt append_history share_history hist_ignore_dups hist_ignore_space extended_history
setopt auto_cd
setopt interactive_comments

autoload -Uz colors add-zsh-hook
colors
PROMPT='%F{green}%n@%m%f:%F{blue}%~%f %# '

if [[ -x /usr/bin/dircolors ]]; then
    if [[ -r "$HOME/.dircolors" ]]; then
        eval "$(dircolors -b "$HOME/.dircolors")"
    else
        eval "$(dircolors -b)"
    fi
    alias ls='ls --color=auto'
    alias grep='grep --color=auto'
    alias fgrep='fgrep --color=auto'
    alias egrep='egrep --color=auto'
fi

alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'

_dotfiles_last_command=
_dotfiles_record_last_command() {
    _dotfiles_last_command="$1"
}
add-zsh-hook preexec _dotfiles_record_last_command

alert() {
    local status="$?"
    local icon="terminal"
    local message="${_dotfiles_last_command:-command completed}"

    [[ "$status" = 0 ]] || icon="error"
    message="$(printf '%s\n' "$message" | sed -e 's/[;&|][[:space:]]*alert[[:space:]]*$//')"
    notify-send --urgency=low -i "$icon" "$message"
}

source "${${(%):-%x}:A:h}/codex-key.zsh"

_dotfiles_zsh_config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/zsh"
_dotfiles_zsh_plugins_file="$_dotfiles_zsh_config_dir/plugins.txt"
_dotfiles_zsh_starship_config="$_dotfiles_zsh_config_dir/starship.toml"
_dotfiles_zsh_plugins_pre_static="$_dotfiles_zsh_config_dir/plugins.pre-compinit.zsh"
_dotfiles_zsh_plugins_post_static="$_dotfiles_zsh_config_dir/plugins.post-compinit.zsh"
_dotfiles_zsh_antidote_file="${ZDOTDIR:-$HOME}/.antidote/antidote.zsh"

_dotfiles_zsh_plugins_file_has_bundles() {
    [[ -f "$1" ]] && command grep -Eq '^[[:space:]]*[^#[:space:]]' "$1"
}

_dotfiles_zsh_write_plugin_phase() {
    local phase="$1"
    local target="$2"
    local tmp_manifest
    local tmp_static

    tmp_manifest="${target}.manifest.$$"
    tmp_static="${target}.$$"

    command awk -v wanted="$phase" '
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
    ' "$_dotfiles_zsh_plugins_file" >| "$tmp_manifest"

    if _dotfiles_zsh_plugins_file_has_bundles "$tmp_manifest"; then
        if ! antidote bundle < "$tmp_manifest" >| "$tmp_static"; then
            rm -f "$tmp_manifest" "$tmp_static"
            print -ru2 -- "dotfiles zsh: failed to generate $target"
            return 1
        fi
    else
        : >| "$tmp_static"
    fi

    if ! mv "$tmp_static" "$target"; then
        rm -f "$tmp_manifest" "$tmp_static"
        print -ru2 -- "dotfiles zsh: failed to generate $target"
        return 1
    fi
    rm -f "$tmp_manifest"
}

_dotfiles_zsh_bundle_plugins() {
    _dotfiles_zsh_write_plugin_phase pre-compinit "$_dotfiles_zsh_plugins_pre_static" &&
        _dotfiles_zsh_write_plugin_phase post-compinit "$_dotfiles_zsh_plugins_post_static"
}

_dotfiles_zsh_filter_vendor_completions() {
    emulate -L zsh
    local vendor_dir="/usr/share/zsh/vendor-completions"
    local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/zsh/vendor-completions"
    local entry
    local index

    [[ -d "$vendor_dir" ]] || return
    command mkdir -p "$cache_dir" 2>/dev/null || return

    for entry in "$cache_dir"/_*(N); do
        [[ -L "$entry" ]] && command rm -f "$entry"
    done
    for entry in "$vendor_dir"/_*(N-.); do
        command ln -s "$entry" "$cache_dir/${entry:t}" 2>/dev/null || true
    done

    for index in {1..$#fpath}; do
        [[ "${fpath[$index]}" == "$vendor_dir" ]] && fpath[$index]="$cache_dir"
    done
}

if [[ -r "$_dotfiles_zsh_antidote_file" ]]; then
    [[ -f "$_dotfiles_zsh_plugins_file" ]] || touch "$_dotfiles_zsh_plugins_file"
    if _dotfiles_zsh_plugins_file_has_bundles "$_dotfiles_zsh_plugins_file"; then
        if [[ ! "$_dotfiles_zsh_plugins_pre_static" -nt "$_dotfiles_zsh_plugins_file" ||
                ! "$_dotfiles_zsh_plugins_post_static" -nt "$_dotfiles_zsh_plugins_file" ]]; then
            source "$_dotfiles_zsh_antidote_file"
            _dotfiles_zsh_bundle_plugins
        fi
    else
        : >| "$_dotfiles_zsh_plugins_pre_static"
        : >| "$_dotfiles_zsh_plugins_post_static"
    fi
    [[ -r "$_dotfiles_zsh_plugins_pre_static" ]] && source "$_dotfiles_zsh_plugins_pre_static"
fi

autoload -Uz compinit
_dotfiles_zsh_filter_vendor_completions
fpath=(${^fpath}(N-/))
compinit

if command -v zoxide >/dev/null 2>&1; then
    eval "$(zoxide init zsh)"
fi

if [[ -r "$_dotfiles_zsh_plugins_post_static" ]]; then
    source "$_dotfiles_zsh_plugins_post_static"
fi

if command -v atuin >/dev/null 2>&1; then
    eval "$(atuin init zsh)"
fi

if command -v starship >/dev/null 2>&1; then
    if [[ -z "${STARSHIP_CONFIG:-}" && -r "$_dotfiles_zsh_starship_config" ]]; then
        export STARSHIP_CONFIG="$_dotfiles_zsh_starship_config"
    fi
    eval "$(starship init zsh)"
fi

if [[ -o interactive ]]; then
    KEYTIMEOUT=10
    autoload -Uz edit-command-line
    zle -N edit-command-line
    bindkey -M viins '^A' beginning-of-line
    bindkey -M viins '^E' end-of-line
    bindkey -M viins '^?' backward-delete-char
    bindkey -M viins '^H' backward-delete-char
    bindkey -M viins '^G' edit-command-line
    bindkey -M viins $'\e[1;5D' backward-word
    bindkey -M viins $'\e[1;5C' forward-word
    if [[ -n "${terminfo[kdch1]}" ]]; then
        bindkey -M viins "${terminfo[kdch1]}" delete-char
    fi
    if [[ -n "${terminfo[khome]}" ]]; then
        bindkey -M viins "${terminfo[khome]}" beginning-of-line
    fi
    if [[ -n "${terminfo[kend]}" ]]; then
        bindkey -M viins "${terminfo[kend]}" end-of-line
    fi
    if [[ -n "${terminfo[kcbt]}" ]]; then
        bindkey -M viins "${terminfo[kcbt]}" reverse-menu-complete
    fi
    bindkey -M emacs '^A' beginning-of-line
    bindkey -M emacs '^E' end-of-line
    bindkey -M emacs $'\e[1;5D' backward-word
    bindkey -M emacs $'\e[1;5C' forward-word
fi

unfunction _dotfiles_zsh_bundle_plugins 2>/dev/null || true
unfunction _dotfiles_zsh_plugins_file_has_bundles 2>/dev/null || true
unfunction _dotfiles_zsh_filter_vendor_completions 2>/dev/null || true
unfunction _dotfiles_zsh_write_plugin_phase 2>/dev/null || true
unset _dotfiles_zsh_config_dir
unset _dotfiles_zsh_plugins_file
unset _dotfiles_zsh_starship_config
unset _dotfiles_zsh_plugins_pre_static
unset _dotfiles_zsh_plugins_post_static
unset _dotfiles_zsh_antidote_file
