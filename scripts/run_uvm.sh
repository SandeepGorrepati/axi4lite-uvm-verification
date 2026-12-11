#!/usr/bin/env bash
# Run a prebuilt Verilator UVM binary, preserving one raw transcript per run.
set -euo pipefail

if (( $# < 2 )); then
    echo "Usage: $0 SIM_BINARY LOG_DIRECTORY [SEED ...]" >&2
    exit 2
fi
sim=$(realpath "$1")
mkdir -p "$2"
logs=$(realpath "$2")
shift 2
if (( $# == 0 )); then
    set -- 20261022 20261211 314159
fi
for seed in "$@"; do
    if [[ ! $seed =~ ^[1-9][0-9]{0,9}$ ]] || (( seed > 2147483647 )); then
        echo "Invalid seed: $seed (expected 1–2147483647)" >&2
        exit 2
    fi
done

status=0
for seed in "$@"; do
    for test in sanity regression ral reset; do
        name="axi4lite_${test}_test"
        log="$logs/$test-$seed.log"
        if (cd "$logs" && timeout 60 "$sim" "+UVM_TESTNAME=$name" "+verilator+seed+$seed" "+verilator+coverage+file+$logs/$test-$seed.dat") >"$log" 2>&1 &&
            grep -Eq '\[SCB\] RESULT: PASS[[:space:]]*$' "$log" &&
            grep -Eq '^UVM_ERROR[[:space:]]*:[[:space:]]*0[[:space:]]*$' "$log" &&
            grep -Eq '^UVM_FATAL[[:space:]]*:[[:space:]]*0[[:space:]]*$' "$log"; then
            printf 'PASS %s seed=%s\n' "$name" "$seed"
        else
            printf 'FAIL %s seed=%s (%s)\n' "$name" "$seed" "$log" >&2
            status=1
        fi
    done
done
exit "$status"

