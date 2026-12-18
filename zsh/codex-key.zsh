# Managed by zsh/deploy.sh; deployed header records the checkout path.

# Run codex-key to show the selected name or codex-key use <name> to switch keys.
codex-key() {
    emulate -L zsh
    local dir="$HOME/.codex"
    local link="$dir/auth.openai.current"

    if [[ $# == 1 && ( "$1" == -h || "$1" == --help ) ]]; then
        print -r -- "codex-key                   Show the selected key name.
codex-key use <name>  (u)   Select an existing key and print its name.
codex-key list        (l)   List available names. * marks the selected key.
codex-key edit [name] (e)   Open the named or selected key in \$EDITOR.
codex-key --providers (-p)  List provider IDs and names using the symlink.
codex-key --help      (-h)  Show this help.

Run codex-key edit work and save to create ~/.codex/auth.openai.key.work.
Editing keeps the current selection. Run codex-key use work to switch.
A missing, unreadable or empty key file leaves the selection unchanged.

In $dir/config.toml, find your provider section and add or replace
the auth line. Replace example below with your provider ID.

    [model_providers.example]
    auth = { command = \"/bin/cat\", args = [\"$link\"] }

Remove env_key and experimental_bearer_token from that provider if present.
Leave requires_openai_auth unset or false.

All providers using this symlink share the selection. Running sessions may
cache the old key. Use codex-key --providers to check $dir/config.toml."
        return 0
    fi

    if [[ $# == 1 && ( "$1" == -p || "$1" == --providers ) ]]; then
        command python3 -IS - "$dir/config.toml" "$link" <<'PY'
import sys

try:
    import tomllib
except ImportError:
    sys.exit("codex-key --providers requires Python 3.11 or newer")

config, link = sys.argv[1:]
try:
    with open(config, "rb") as file:
        providers = tomllib.load(file).get("model_providers", {})
except (OSError, ValueError):
    sys.exit(f"codex-key: cannot read or parse {config}")

found = False
for provider_id, provider in providers.items():
    auth = provider.get("auth", {})
    if auth.get("command") not in ("cat", "/bin/cat", "/usr/bin/cat"):
        continue
    if auth.get("args") in ([link], ["--", link]):
        name = provider.get("name")
        print(f'{provider_id} (name = "{name}")' if name else provider_id)
        found = True
if not found:
    print(f"codex-key: no matching providers in {config}", file=sys.stderr)
PY
        return $?
    fi

    local action=show
    if (( $# )); then
        case "$1" in
            use|u) action=use ;;
            list|l) action=list ;;
            edit|e) action=edit ;;
            *)
                print -ru2 -- "codex-key: unknown command. Switch keys with codex-key use <name>."
                return 1
                ;;
        esac
        shift
    fi

    local prefix="auth.openai.key."
    local name="$1" target
    if (( $# == 0 )) && [[ "$action" != use ]]; then
        target=$(command readlink -- "$link") || target=""
        target=${target#"$dir/"}
        if [[ "$action" == list ]]; then
            local file marker
            for file in "$dir/$prefix"?*(N); do
                [[ -f "$file" && -r "$file" && -s "$file" ]] || continue
                marker=" "
                [[ "${file:t}" == "$target" ]] && marker="*"
                print -r -- "$marker ${file#"$dir/$prefix"}"
            done
            return 0
        fi
        if [[ "$target" != "$prefix"?* || "$target" == */* ]]; then
            print -ru2 -- "codex-key: no key selected"
            return 1
        fi
        name=${target#"$prefix"}
    elif [[ "$action" == list || $# != 1 || -z "$name" || "$name" == */* ]]; then
        print -ru2 -- "codex-key: invalid arguments (see codex-key --help)"
        return 1
    fi

    target="$dir/$prefix$name"
    if [[ "$action" == edit ]]; then
        local -a editor=("$EDITOR")
        if [[ ! -x "$EDITOR" ]]; then
            # Split editor options and remove quoting without evaluating shell code.
            editor=("${(@Q)${(z)EDITOR}}")
        fi
        if [[ -z "$editor[1]" ]]; then
            print -ru2 -- "codex-key: set EDITOR to edit a key"
            return 1
        fi
        (
            umask 077
            command mkdir -p -- "$dir" && "${editor[@]}" "$target"
        )
        return $?
    fi

    if [[ ! -f "$target" || ! -r "$target" || ! -s "$target" ]]; then
        print -ru2 -- "codex-key: key file missing, unreadable or empty (see codex-key list)"
        return 1
    fi
    if [[ "$action" == use ]]; then
        if [[ -e "$link" && ! -L "$link" ]]; then
            print -ru2 -- "codex-key: refusing to replace $link"
            return 1
        fi
        command ln -sfnT -- "$target" "$link" || return 1
    fi
    print -r -- "$name"
}
