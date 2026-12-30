#!/usr/bin/env bash
# Compile and run the self-checking testbench. Fails unless it reports PASS.
#   scripts/run_sim.sh [+seed=N] [+novcd]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build simulation
iverilog -g2005-sv -Wall -Wno-timescale -o build/alu_tb.vvp \
    src/alu_16bit.v testbench/alu_16bit_tb.v
vvp build/alu_tb.vvp "$@" | tee simulation/sim.log
grep -q '^RESULT: PASS$' simulation/sim.log
