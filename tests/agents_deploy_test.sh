#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_same_file() {
    local expected=$1 actual=$2 message=$3
    [ -f "$actual" ] || fail "$message: missing $actual"
    cmp -s "$expected" "$actual" || fail "$message: files differ"
}

deploy_fixture() {
    local fixture=$1
    HOME="$fixture/home" \
        "$ROOT_DIR/agents/deploy.sh" --dotfiles-setup-child > "$fixture/output"
}

test_codex_rule_examples_are_repository_neutral() {
    local rule repository repositories_found=0
    rule="$ROOT_DIR/agents/codex/rules/gh-cli.rules"

    while IFS= read -r repository; do
        repositories_found=$((repositories_found + 1))
        case "$repository" in
            octo-org/example-repo | someone/untrusted) ;;
            *) fail "generic Codex rule contains a non-neutral repository example: $repository" ;;
        esac
    done < <(sed -n 's/.*--repo \([^ "]*\).*/\1/p' "$rule")

    [ "$repositories_found" -gt 0 ] || fail "generic Codex rule has no repository examples"
}

test_agents_deploys_repo_owned_codex_rule() {
    local tmp expected_stub
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    mkdir -p "$tmp/home"

    deploy_fixture "$tmp"

    assert_same_file \
        "$ROOT_DIR/agents/AGENTS.md" \
        "$tmp/home/.codex/AGENTS.md" \
        "global agent instructions were not deployed"
    assert_same_file \
        "$ROOT_DIR/agents/codex/rules/gh-cli.rules" \
        "$tmp/home/.codex/rules/gh-cli.rules" \
        "Codex GitHub CLI rule was not deployed"
    expected_stub=$(printf '@~/.codex/AGENTS.md\n')
    [ "$(cat "$tmp/home/.claude/CLAUDE.md")" = "$expected_stub" ] ||
        fail "Claude import stub changed"
}

test_agents_deploy_is_idempotent() {
    local tmp backup_count
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    mkdir -p "$tmp/home"

    deploy_fixture "$tmp"
    deploy_fixture "$tmp"

    assert_same_file \
        "$ROOT_DIR/agents/codex/rules/gh-cli.rules" \
        "$tmp/home/.codex/rules/gh-cli.rules" \
        "idempotent deployment changed the Codex rule"
    backup_count=$(find "$tmp/home" -type f -name '*.bak' | wc -l)
    [ "$backup_count" -eq 0 ] || fail "idempotent deployment created a backup"
}

test_agents_deploy_backs_up_unknown_codex_rule() {
    local tmp target
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' RETURN
    target="$tmp/home/.codex/rules/gh-cli.rules"
    mkdir -p "$(dirname -- "$target")"
    printf 'locally managed rule\n' > "$target"

    deploy_fixture "$tmp"

    [ -f "$target.bak" ] || fail "unknown Codex rule was not backed up"
    [ "$(cat "$target.bak")" = "locally managed rule" ] ||
        fail "Codex rule backup did not preserve unknown content"
    assert_same_file \
        "$ROOT_DIR/agents/codex/rules/gh-cli.rules" \
        "$target" \
        "Codex rule was not deployed after backup"
}

test_codex_rule_examples_are_repository_neutral
test_agents_deploys_repo_owned_codex_rule
test_agents_deploy_is_idempotent
test_agents_deploy_backs_up_unknown_codex_rule

printf 'agents deployment tests passed\n'
