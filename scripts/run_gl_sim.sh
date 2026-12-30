#!/usr/bin/env bash
# Run the RTL testbench, unchanged, on the post-route gate-level netlist using
# the Sky130 functional cell models (unit-delay flops, no SDF back-annotation).
#   scripts/run_gl_sim.sh [netlist] [+seed=N]
set -euo pipefail
cd "$(dirname "$0")/.."
NETLIST="results/final/verilog/gl/alu_16bit.v"
if [[ "${1:-}" == *.v ]]; then NETLIST="$1"; shift; fi
CELLS="${PDK_ROOT:-$HOME/.ciel}/sky130A/libs.ref/sky130_fd_sc_hd/verilog"
mkdir -p build simulation
iverilog -g2005-sv -DFUNCTIONAL -DUNIT_DELAY='#1' -o build/alu_gl.vvp \
    "$CELLS/primitives.v" "$CELLS/sky130_fd_sc_hd.v" \
    "$NETLIST" testbench/alu_16bit_tb.v
vvp build/alu_gl.vvp +novcd "$@" | tee simulation/gl_sim.log
grep -q '^RESULT: PASS$' simulation/gl_sim.log
