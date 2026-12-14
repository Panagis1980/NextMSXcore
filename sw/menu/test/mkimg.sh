#!/bin/bash
# Test SD images for menutest.py:
#   sd1.img: MBR + FAT32 partition, \MACHINES\MSX2\ROMS with real and synthetic ROMs,
#            512-byte clusters so the folder spans several clusters
#   sd2.img: FAT16 "superfloppy" (no MBR), \ROMS with one long-named ROM
set -e
cd "$(dirname "$0")"
export PATH=$HOME/fat_root/usr/sbin:$HOME/fat_root/usr/bin:$PATH MTOOLS_SKIP_CHECK=1
W=work; rm -rf $W; mkdir -p $W/roms
python3 mkroms.py $W/roms "$@"
rm -f $W/p1.img; mkfs.fat -C -F 32 -s 1 -n SD1 $W/p1.img 66000 >/dev/null
mmd -i $W/p1.img ::/machines ::/machines/msx2 ::/machines/msx2/roms ::/games
for f in $W/roms/card1/*; do mcopy -i $W/p1.img "$f" "::/machines/msx2/roms/"; done
mcopy -i $W/p1.img $W/roms/decoy.rom ::/games/
python3 - <<'P'
import struct
p = open('work/p1.img','rb').read()
start = 2048
mbr = bytearray(512)
mbr[0x1BE:0x1CE] = struct.pack('<B3sB3sII', 0, b'\0\0\0', 0x0C, b'\0\0\0', start, len(p)//512)
mbr[510:512] = b'\x55\xAA'
open('work/sd1.img','wb').write(bytes(mbr) + bytes(start*512 - 512) + p)
P
rm -f $W/sd2.img; mkfs.fat -C -F 16 -s 4 -n SD2 $W/sd2.img 32000 >/dev/null
mmd -i $W/sd2.img ::/roms
for f in $W/roms/card2/*; do mcopy -i $W/sd2.img "$f" "::/roms/"; done
mdir -i $W/p1.img ::/machines/msx2/roms | tail -5
mdir -i $W/sd2.img ::/roms | tail -3
