#!/usr/bin/env bash
# Gate-level simulation of the synthesized netlist (WSL / Linux, Verilator 5).
#   sim/gls/run_gls.sh [FRAMES] [OUTDIR]   (env MSXROM: ROM image for page 0,
#   GLS_SD0/GLS_SD1: SD card images, GLS_KEYS: key presses, see main.cpp)
# Netlist: build/openxc7/top.json (scripts/build_openxc7.sh) -> build/gls/netlist.v
# Output:  build/gls/frames/raw_NNN.ppm  (compare: py sim/gls/compare.py)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
W="$ROOT/build/gls"
FRAMES="${1:-12}"
OUT="${2:-$W/frames}"
MSXROM="${MSXROM:-sd/machines/msx2/MSXROMS.ROM}"
mkdir -p "$OUT"
cd "$ROOT"
if [ ! -f "$W/netlist.v" ] || [ build/openxc7/top.json -nt "$W/netlist.v" ]; then
    yosys -q -p "read_json build/openxc7/top.json; write_verilog -noattr $W/netlist.v"
    rm -rf "$W/obj"
fi
CELLS="$PWD/build/cells_sim_nobram.v"   # yosys cells_sim.v without its empty RAMB18E1/RAMB36E1 shells
mkdir -p build
awk '/^module RAMB(18|36)E1 /{skip=1} !skip{print} skip && /^endmodule/{skip=0}' /usr/share/yosys/xilinx/cells_sim.v > "$CELLS"
if [ ! -x "$W/obj/Vgls_tb" ]; then
    verilator --cc --exe --build -j "$(nproc)" -O2 --top-module gls_tb -Mdir "$W/obj" \
        -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -Wno-COMBDLY \
        --x-assign 0 --x-initial 0 \
        -CFLAGS "-O2" sim/gls/gls_tb.v sim/gls/prims.v "$CELLS" sim/gls/bram_models.v "$W/netlist.v" $PWD/sim/gls/main.cpp \
        > "$W/verilator.log" 2>&1 || { tail -40 "$W/verilator.log"; exit 1; }
fi
time "$W/obj/Vgls_tb" "$FRAMES" "$OUT" \
    resource "$MSXROM" 0 resource sd/machines/msx2/NEXTOR.ROM 8 \
    ${GLS_SD0:+sd0 "$GLS_SD0"} ${GLS_SD1:+sd1 "$GLS_SD1"}
