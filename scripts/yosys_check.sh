#!/usr/bin/env bash
# Open-source synthesis check (WSL/Linux): GHDL + Yosys synth_xilinx.
# Checks that the whole design elaborates and gives a resource estimate for
# the XC7A35T. It does not make a bitstream: use Vivado (build.bat) for that.
#   scripts/yosys_check.sh        -> build/yosys/
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W="$ROOT/build/yosys"
mkdir -p "$W"
cd "$ROOT"

F=(--std=93c -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-binding)
rm -f "$W"/*.cf
ghdl -a "${F[@]}" --workdir="$W" --work=unisim sim/unisim_stub.vhd
SRCS=$(grep -hv '^#' scripts/sources.txt scripts/sources_fpga.txt | tr -d '\r' | grep '\.vhd$')
ghdl -i "${F[@]}" --workdir="$W" -P"$W" $SRCS
ghdl -m "${F[@]}" --workdir="$W" -P"$W" zxnext_issue5_top

GP=$(ghdl --disp-config | sed -n "s/^library prefix: //p")
VLOG=$(grep -v '^#' scripts/sources_verilog.txt | tr -d '\r' | tr '\n' ' ')
yosys -m ghdl -l "$W/yosys.log" -q -p "
  read_verilog $VLOG;
  ghdl --PREFIX=$GP ${F[*]} --workdir=$W -P$W zxnext_issue5_top;
  synth_xilinx -family xc7 -top zxnext_issue5_top;
  tee -o $W/utilization.txt stat;
"
tail -60 "$W/utilization.txt"
