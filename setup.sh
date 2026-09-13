#!/bin/bash
set -e
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
CORE_TARGET=core
FULL_DEPLOY_TARGETS=(zsh)

contains_target() {
    local target=$1
    shift
    local candidate
    for candidate in "$@"; do
        if [ "$candidate" = "$target" ]; then
            return 0
        fi
    done
    return 1
}

append_target_once() {
    local target=$1
    if ! contains_target "$target" "${targets[@]}"; then
        targets+=("$target")
    fi
}

validate_target() {
    local name=$1
    if [ ! -f "$SCRIPT_DIR/$name/deploy.sh" ]; then
        echo "Error: unknown config '$name'. Available: ${available[*]}"
        exit 1
    fi
}

# Discover available configs (directories containing deploy.sh)
available=()
shopt -s nullglob
for deploy in "$SCRIPT_DIR"/*/deploy.sh; do
    name="$(basename "$(dirname "$deploy")")"
    available+=("$name")
done
shopt -u nullglob

validate_target "$CORE_TARGET"

# Use args if provided, otherwise deploy all
if [ $# -gt 0 ]; then
    selected=("$@")
    for name in "${selected[@]}"; do
        validate_target "$name"
    done
else
    for name in "${FULL_DEPLOY_TARGETS[@]}"; do
        validate_target "$name"
    done
    selected=("${FULL_DEPLOY_TARGETS[@]}" "${available[@]}")
fi

targets=()
append_target_once "$CORE_TARGET"
for name in "${selected[@]}"; do
    append_target_once "$name"
done

# Resolve the WSL hook's target shell once, before any deployment changes.
wsl_shell=
case "$(uname -r)" in
    *[Mm]icrosoft*)
        if contains_target zsh "${targets[@]}"; then
            wsl_shell=zsh
        else
            case "${SHELL:-}" in
                bash|*/bash) wsl_shell=bash ;;
                zsh|*/zsh) wsl_shell=zsh ;;
                *)
                    printf 'Error: unsupported configured shell for WSL PATH: %s\n' "${SHELL:-<unset>}" >&2
                    exit 1
                    ;;
            esac
        fi
        ;;
esac

for name in "${targets[@]}"; do
    echo "Deploying $name"
    DOTFILES_WSL_SHELL="$wsl_shell" "$SCRIPT_DIR/$name/deploy.sh" --dotfiles-setup-child
    if [ "$name" = core ]; then
        # shellcheck source=core/env.sh
        . "$SCRIPT_DIR/core/env.sh"
    fi
done
