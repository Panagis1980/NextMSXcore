#!/bin/bash
# GLS with CPU trace (first N M1 fetches and OUTs), IPL menu build
set -e
cd /mnt/c/Projects/MSXCore
W=build/gls; O=$W/obj_trace
CELLS="$PWD/build/cells_sim_nobram.v"
if [ ! -x "$O/Vgls_tb" ]; then
verilator --cc --exe --build -j "$(nproc)" -O2 --top-module gls_tb -Mdir "$O" \
    -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -Wno-COMBDLY \
    --x-assign 0 --x-initial 0 -DGLS_IOTRACE -DGLS_NTRACE=400 \
    -CFLAGS "-O2" sim/gls/gls_tb.v sim/gls/prims.v "$CELLS" sim/gls/bram_models.v "$W/netlist.v" $PWD/sim/gls/main.cpp \
    > "$W/verilator_trace.log" 2>&1 || { tail -30 "$W/verilator_trace.log"; exit 1; }
fi
mkdir -p $W/trace_frames
"$O/Vgls_tb" ${1:-3} $W/trace_frames resource sd/machines/msx2/MSXROMS.ROM 0 resource sd/machines/msx2/NEXTOR.ROM 8 \
    sd0 sw/menu/test/work/gls_sd1.img
