#!/bin/bash
set -e
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )

# Discover available configs (directories containing deploy.sh)
available=()
for deploy in "$SCRIPT_DIR"/*/deploy.sh; do
    name="$(basename "$(dirname "$deploy")")"
    available+=("$name")
done

# Use args if provided, otherwise deploy all
if [ $# -gt 0 ]; then
    targets=("$@")
    for name in "${targets[@]}"; do
        if [ ! -f "$SCRIPT_DIR/$name/deploy.sh" ]; then
            echo "Error: unknown config '$name'. Available: ${available[*]}"
            exit 1
        fi
    done
else
    targets=("${available[@]}")
fi

for name in "${targets[@]}"; do
    echo "Deploying $name"
    "$SCRIPT_DIR/$name/deploy.sh"
done