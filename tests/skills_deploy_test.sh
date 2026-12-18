#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
export HOME="$fixture/home" DISABLE_TELEMETRY=1
mkdir -p "$HOME" "$fixture/core" "$fixture/skills/example" "$fixture/.agents/skills/other"
cp "$ROOT_DIR/setup.sh" "$fixture/"
cp "$ROOT_DIR/core/env.sh" "$fixture/core/"
printf '#!/bin/sh\nexit 0\n' > "$fixture/core/deploy.sh"
chmod +x "$fixture/core/deploy.sh"
cp -R "$ROOT_DIR/skills/." "$fixture/skills/"

printf '%s\n' '---' 'name: example' 'description: Example skill' '---' > "$fixture/skills/example/SKILL.md"
printf '%s\n' '---' 'name: other' 'description: Project only' '---' > "$fixture/.agents/skills/other/SKILL.md"

cd "$fixture"
./setup.sh skills
printf '\nUpdated\n' >> skills/example/SKILL.md
./setup.sh skills
for source in skills/*/SKILL.md; do
    cmp "$source" "$HOME/.agents/$source"
done
[ ! -e "$HOME/.agents/skills/other" ]
[ ! -e skills-lock.json ]

printf 'skills deployment tests passed\n'
