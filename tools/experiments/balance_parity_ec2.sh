#!/usr/bin/env bash
set -euo pipefail

mode=${1:?use setup, smoke, or sweep}
mkdir -p results
if [[ "$mode" == setup ]]; then
    : "${GODOT:?Point GODOT at the Godot .NET executable}"
    "$GODOT" --version | tee results/engine.txt
    dotnet build --nologo -v quiet >results/build.log 2>&1
    "$GODOT" --headless --path "$PWD" --import >results/import.log 2>&1
    sha256sum --check --quiet source.sha256
elif [[ "$mode" == smoke ]]; then
    : "${GODOT:?Point GODOT at the Godot .NET executable}"
    python3 tools/experiments/balance_parity.py results/smoke --smoke --limit 120 --jobs 8 --wall-timeout 600
else
    [[ "$mode" == sweep ]]
    : "${GODOT:?Point GODOT at the Godot .NET executable}"
    test -s results/smoke/complete.json
    sha256sum --check --quiet source.sha256
    status=0
    timeout --kill-after=45s 71h python3 tools/experiments/balance_parity.py results/full --jobs 8 --limit 1800 --wall-timeout 5400 \
        >>results/progress.log 2>&1 || status=$?
    if sha256sum --check --quiet source.sha256; then
        printf 'verified\n' >results/source-integrity.txt
    else
        printf 'changed\n' >results/source-integrity.txt
        status=1
    fi
    printf '%s\n' "$status" >results/exit-code.txt
    sudo -n shutdown -h +10
    exit "$status"
fi
