unalias or 2>/dev/null || true

or() {
    emulate -L zsh
    local cwd=${PWD:A} label=${PWD:t} cli=orca-ide listing duplicate
    local kind=folder added repo_id selector created
    local -a list_args=(worktree ps --limit 10000 --environment local --json)
    local attempt
    [[ $OSTYPE == darwin* ]] && cli=orca
    label=${label//./_}
    if [[ -z $label ]]; then
        print -u2 -- 'Error: or needs a named directory'
        return 1
    fi

    if ! listing=$(command "$cli" "${list_args[@]}"); then
        if [[ -z $WSL_DISTRO_NAME && -z $WSL_INTEROP ]] || ! command jaq -e '.error.code == "runtime_unavailable"' <<< "$listing" >/dev/null; then
            print -u2 -- 'Error: cannot list local Orca workspaces'
            return 1
        fi
        command systemctl --user start orca-serve.service || return
        for attempt in {1..20}; do
            sleep 0.25
            listing=$(command "$cli" "${list_args[@]}") && break
        done
    fi
    if ! duplicate=$(command jaq -sr --arg label "$label" --arg cwd "$cwd" '
        if length == 1 and .[0].ok == true and .[0].result.truncated == false
            and (.[0].result.worktrees | type) == "array" then
            any(.[0].result.worktrees[]; .hostId == "local" and
                (.path == $cwd or (.displayName | gsub("\\."; "_")) == $label))
        else error("incomplete workspace list") end
    ' <<< "$listing"); then
        print -u2 -- 'Error: incomplete Orca workspace list'
        return 1
    fi
    if [[ $duplicate != false ]]; then
        print -u2 -- "Warning: Orca workspace '$label' or path '$cwd' already exists"
        return 1
    fi

    # A linked checkout can be hidden under its parent project. Import only this
    # directory and target the returned repo, since path: can match the parent.
    [[ -d $cwd/.git ]] && kind=git
    added=$(command "$cli" repo add --kind "$kind" --path "$cwd" --environment local --json) || {
        print -u2 -r -- "$added"
        return 1
    }
    if ! repo_id=$(command jaq -er --arg cwd "$cwd" '
        select(.ok and .result.repo.path == $cwd) | .result.repo.id | strings | select(length > 0)
    ' <<< "$added"); then
        print -u2 -- "Error: Orca did not register the requested path '$cwd'"
        return 1
    fi
    selector="id:${repo_id}::${cwd}"
    command "$cli" worktree set --worktree "$selector" --display-name "$label" --environment local >/dev/null || return
    if ! created=$(command "$cli" terminal create --worktree "$selector" --title "$label" --focus --environment local --json); then
        print -u2 -r -- "Orca registered '$label' but could not open its terminal: $created"
        return 1
    fi
    command jaq -er --arg label "$label" '
        .result.terminal | select(.handle) |
        if .surface == "background" then "\(.handle) — find \($label) with Ctrl+K on the paired desktop"
        else .handle end
    ' <<< "$created"
}
