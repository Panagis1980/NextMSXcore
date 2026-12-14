#!/bin/bash
# RTL test of the CPU <-> VRAM handshake (sim/vdptest/vramrw.s): runs the test
# program as the BIOS with the current VDP interface ("new") and with the
# MSX1FPGA behaviour ("old": no wait for queued reads/address changes, read data
# taken on every clock of the read), and prints the error count of each sweep.
#   bash sim/vdptest/run_vramrw.sh [frames]
set -e
cd "$(dirname "$0")/../.."
ROOT=$PWD; FR=${1:-6}
SDCC_ROOT=$HOME/sdcc_root/usr; export PATH=$SDCC_ROOT/bin:$PATH
T=$ROOT/build/vramrw; mkdir -p $T
sdasz80 -o $T/vramrw.rel sim/vdptest/vramrw.s
sdldz80 -i $T/vramrw.ihx $T/vramrw.rel >/dev/null
makebin -s 65536 $T/vramrw.ihx $T/vramrw.rom

G=ghdl-llvm
export LD_LIBRARY_PATH="$HOME/.ghdl-llvm-lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
build() {  # variant srclist
    local W=$T/$1; mkdir -p $W/frames; rm -f $W/*.cf
    local F=(--std=93c -fsynopsys -fexplicit -frelaxed --workdir="$W" -Wno-hide -Wno-shared -Wno-binding)
    $G -i "${F[@]}" $2 sim/tb_msx2.vhd
    $G -m "${F[@]}" -O2 -o "$W/tb_msx2" tb_msx2 | grep -v '^analyze\|^elaborate' || true
}
SRC=$(grep -v '^#' scripts/sources.txt | tr -d '\r')
sed -e "s/busy_s  <=  '1' WHEN(/busy_s  <=  '0' WHEN(/" \
    -e "s/IF old_csr_n_q = '1' AND csr_n_i = '0' AND\$/IF csr_n_i = '0' AND/" \
    rtl/v9958/vdp_register.vhd > $T/vdp_register_old.vhd
grep -q "busy_s  <=  '0' WHEN(" $T/vdp_register_old.vhd && grep -q "IF csr_n_i = '0' AND\$" $T/vdp_register_old.vhd
build new "$SRC"
build old "$(echo "$SRC" | sed "s#rtl/v9958/vdp_register.vhd#$T/vdp_register_old.vhd#")"
for v in new old; do
    (cd $T/$v && ./tb_msx2 -grom_file_g=$T/vramrw.rom -gframes_g=$FR -gout_dir_g=$T/$v/frames \
        --ieee-asserts=disable > run.log 2>&1 || true) &
done
wait
for v in new old; do echo "$v: $(grep -o 'OUT 2E,..' $T/$v/msx2_trace.txt | tr '\n' ' ')"; done
