#!/bin/bash
# Load every test ROM through the menu and check SRAM contents + mapper
cd "$(dirname "$0")"
check() {  # sel file expected_mapper
  local sel=$1 file=$2 exp=$3 keys="" f=5
  for ((i=0;i<sel;i++)); do keys="$keys $f:DOWN"; f=$((f+3)); done
  keys="$keys $f:ENTER"
  out=$(python3 menutest.py ../obj/menu.bin work/sd1.img work/sd2.img "$keys" work 2>&1)
  map=$(echo "$out" | grep -o "mapper reg: [0-9None]*" | awk '{print $3}')
  python3 - "$file" "$map" "$exp" <<'P'
import sys
f, map, exp = sys.argv[1:4]
d = open(f, 'rb').read(); c = open('work/cart.bin', 'rb').read()
S = len(d)
if S <= 0x2000: want = d * 4
elif S <= 0x4000: want = d * 2
else: want = d
ok = c[:len(want)] == want and map == exp
print(("PASS" if ok else "FAIL"), f.split('/')[-1], "size", S, "mapper", map, "expected", exp)
P
}
check 1  "work/roms/card1/aleste konami4.ROM" 2
check 14 "work/roms/card1/KVALLEY.ROM" 0
check 15 "work/roms/card1/KVALLEY2.ROM" 0
check 16 "work/roms/card2/Side card game with a very long name ASCII16.rom" 3
check 17 "work/roms/card1/Sixteen K.rom" 0
check 18 "work/roms/card1/Small 8K game.rom" 0
check 19 "work/roms/card1/Zanac [ASCII8 test].rom" 1
check 2  "work/roms/card1/filler game number 00.rom" 0
# no cartridge via ESC: headers at page 32/33 must be cleared
python3 menutest.py ../obj/menu.bin work/sd1.img work/sd2.img "5:ESC" work | grep "end:"
python3 -c "c=open('work/cart.bin','rb').read(); print('no-cart headers', c[0:2].hex(), c[0x4000:0x4002].hex())"
# no cards at all
python3 menutest.py ../obj/menu.bin - - "5:DOWN 8:ENTER" work | tail -8
