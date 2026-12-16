#!/usr/bin/env bash
set -euo pipefail

experiment=${1:?pass the absolute experiment directory}
cd "$experiment"
mkdir -p results
finish() {
    local status=$?
    printf '%s\n' "$status" >results/launcher-exit-code.txt
    if (( status != 0 )); then
        sudo -n shutdown -h +10
    fi
}
trap finish EXIT
export PATH="$HOME/.dotnet:/usr/share/dotnet:$PATH"
export GODOT=${GODOT:?point GODOT at the existing Linux Godot .NET engine}
runner=tools/experiments/balance_parity_ec2.sh
if [[ "${2:-}" != resume ]]; then
    date -Is >results/started.txt
    printf 'setup\n' >results/stage.txt
    bash "$runner" setup >results/setup.log 2>&1
    if grep -Eq 'SCRIPT ERROR:|Failed to load script' results/import.log; then
        printf 'Engine import reported script errors. See results/import.log.\n' >&2
        exit 1
    fi
    printf 'smoke\n' >results/stage.txt
    bash "$runner" smoke >results/smoke.log 2>&1
fi
date -Is >>results/sweep-starts.txt
printf 'sweep\n' >results/stage.txt
bash "$runner" sweep
printf 'complete\n' >results/stage.txt
