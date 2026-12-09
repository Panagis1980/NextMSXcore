#!/usr/bin/env bash
# Build the bitstream with the open-source toolchain (WSL / Linux):
#   GHDL + Yosys (synthesis) -> nextpnr-xilinx (place & route) -> prjxray (bitstream)
# Toolchain: scripts/install_openxc7.sh (in ~/openxc7).
# Output: build/openxc7/msx2_next_issue5.bit, copied to sd/machines/msx2/core3.bit
#
# Note: unlike Vivado, this flow does not set the Next's bitstream options
# (SPI x4, 32-bit SPI addresses, 40 MHz config clock), so the core loads with the
# FPGA's default (slower) configuration settings.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="${OPENXC7:-$HOME/openxc7}"
W="$ROOT/build/openxc7"
PART=xc7a35tcsg324-1          # the -2 speed grade of the Next is the same silicon
DB="$T/nextpnr-xilinx/xilinx/external/prjxray-db/artix7"
mkdir -p "$W"
cd "$ROOT"

# 1. constraints
python3 scripts/xdc_openxc7.py constraints/zxnext_issue5.xdc "$W/top.xdc" "$DB/$PART/package_pins.csv"

# 2. synthesis (SKIP_SYNTH=1 reuses build/openxc7/top.json)
if [ "${SKIP_SYNTH:-0}" != 1 ] || [ ! -f "$W/top.json" ]; then
    F=(--std=93c -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-binding)
    rm -f "$W"/*.cf
    ghdl -a "${F[@]}" --workdir="$W" --work=unisim sim/unisim_stub.vhd
    SRCS=$(grep -hv '^#' scripts/sources.txt scripts/sources_fpga.txt | tr -d '\r' | grep '\.vhd$')
    ghdl -i "${F[@]}" --workdir="$W" -P"$W" $SRCS
    ghdl -m "${F[@]}" --workdir="$W" -P"$W" zxnext_issue5_top > /dev/null
    GP=$(ghdl --disp-config | sed -n "s/^library prefix: //p")
    VLOG=$(grep -v '^#' scripts/sources_verilog.txt | tr -d '\r' | tr '\n' ' ')
    yosys -m ghdl -l "$W/synth.log" -q -p "
      read_verilog $VLOG;
      ghdl --PREFIX=$GP ${F[*]} --workdir=$W -P$W zxnext_issue5_top;
      synth_xilinx -flatten -nowidelut -arch xc7 -top zxnext_issue5_top;
      tee -o $W/utilization.txt stat;
      write_json $W/top.json
    "
fi

# 3. place and route (SKIP_PNR=1 reuses build/openxc7/top.fasm)
if [ "${SKIP_PNR:-0}" != 1 ] || [ ! -f "$W/top.fasm" ]; then
    "$T/nextpnr-xilinx/build/nextpnr-xilinx" --chipdb "$T/xc7a35t.bin" --xdc "$W/top.xdc" \
        --json "$W/top.json" --write "$W/top_routed.json" --fasm "$W/top.fasm" \
        --log "$W/pnr.log" ${PNR_ARGS:-}
fi

# 4. bitstream
python3 scripts/fasm_fix.py "$W/top.fasm" "$W/top_fixed.fasm"
"$T/venv/bin/python3" "$T/prjxray/utils/fasm2frames.py" --db-root "$DB" --part $PART \
    "$W/top_fixed.fasm" > "$W/top.frames"
"$T/prjxray/build/tools/xc7frames2bit" --part_file "$DB/$PART/part.yaml" --part_name $PART \
    --frm_file "$W/top.frames" --output_file "$W/msx2_next_issue5.bit"

# 5. Next firmware: Vivado-style header (part 7a35tcsg324) + the XDC's SPI options
python3 scripts/bit_next.py "$W/msx2_next_issue5.bit" sd/machines/msx2/core3.bit msx2_next_top
ls -la "$W/msx2_next_issue5.bit" sd/machines/msx2/core3.bit
grep -i "max frequency\|warning: .*timing\|Program finished" "$W/pnr.log" | tail -8
