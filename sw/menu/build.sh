#!/bin/bash
# Build the MSX2 Next cartridge menu into rtl/gen/ipl_rom.vhd (8K IPL ROM)
set -e
cd "$(dirname "$0")"
SDCC_ROOT=$HOME/sdcc_root/usr
export PATH=$SDCC_ROOT/bin:$PATH
export SDCC_HOME=$SDCC_ROOT
export SDCC_LIB=$SDCC_ROOT/share/sdcc/lib
export SDCC_INCLUDE=$SDCC_ROOT/share/sdcc/include
mkdir -p obj
sdasz80 -o obj/crt0.rel crt0.s
sdasz80 -o obj/mmc.rel mmc.s
sdasz80 -o obj/util.rel util.s
sdcc -mz80 --opt-code-size -c -o obj/main.rel main.c
sdcc -mz80 --no-std-crt0 --code-loc 0x0100 --data-loc 0x2000 -o obj/menu.ihx \
	obj/crt0.rel obj/main.rel obj/mmc.rel obj/util.rel
makebin -s 8192 obj/menu.ihx obj/menu.bin
python3 ../../scripts/bin2ipl.py obj/menu.bin obj/menu.map ../../rtl/gen/ipl_rom.vhd
