#!/usr/bin/env sh

_dotfiles_local_bin=$HOME/.local/bin
case ":${PATH:-}:" in
    *":$_dotfiles_local_bin:"*)
        ;;
    *)
        PATH="$_dotfiles_local_bin${PATH:+:$PATH}"
        ;;
esac
export PATH
unset _dotfiles_local_bin
