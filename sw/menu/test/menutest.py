#!/usr/bin/env python3
"""
Run the cartridge menu (sw/menu/obj/menu.bin) on a Z80 emulator with the IPL
environment modelled: IPL RAM, SRAM window at 8000h (page in 3FFEh), MSXSD
SPI at 7B00h/7FF0h with two SD cards (images), VDP (name table text), PPI
keyboard and switched I/O (mapper register).

usage: menutest.py menu.bin sd1.img|- sd2.img|- "keys" [dumpdir]
  keys: space separated  frame:KEY  (KEY = UP DOWN LEFT RIGHT ENTER ESC)
Prints the screen at each key event and at the end, the mapper value and the
SRAM pages 32.. written by the loader (dumpdir/cart.bin).
"""
import sys
from collections import deque
import z80

binf, img1, img2, keyspec = sys.argv[1:5]
dumpdir = sys.argv[5] if len(sys.argv) > 5 else None


class SD:
    def __init__(self, path):
        self.f = open(path, "rb")             # read by seeking: images may be large sparse files
        self.out = deque()
        self.cmd = []
        self.acmd = False
        self.reads = 0

    def xfer(self, b):
        r = self.out.popleft() if self.out else 0xFF
        if not self.cmd and (b & 0xC0) != 0x40:
            return r
        self.cmd.append(b)
        if len(self.cmd) == 6:
            self.execute()
            self.cmd = []
        return r

    def execute(self):
        c = self.cmd[0] & 0x3F
        arg = int.from_bytes(bytes(self.cmd[1:5]), "big")
        acmd, self.acmd = self.acmd, False
        o = [0xFF]
        if c == 0:
            o += [0x01]
        elif c == 8:
            o += [0x01, 0, 0, 1, 0xAA]
        elif c == 55:
            o += [0x01]
            self.acmd = True
        elif c == 41 and acmd:
            o += [0x00]
        elif c == 58:
            o += [0x00, 0xC0, 0xFF, 0x80, 0x00]
        elif c == 16:
            o += [0x00]
        elif c == 17:
            self.reads += 1
            self.f.seek(arg * 512)
            d = self.f.read(512)
            d += bytes(512 - len(d))
            o += [0x00, 0xFF, 0xFF, 0xFE] + list(d) + [0, 0]
        else:
            o += [0x04]
        self.out = deque(o)


cards = [SD(p) if p != "-" else None for p in (img1, img2)]
cs = 0xFF

m = z80.Z80Machine()
rom = open(binf, "rb").read()[:8192]
m.set_memory_block(0, rom)
for a in range(0x2000, 0x4000):
    m.memory[a] = 0x5A                         # IPL RAM starts as garbage

sram = {}                                       # page -> bytearray(16K)
rampage = 0xFF
mapper = None
ipl_end = False
vram = bytearray(0x4000)
vaddr = 0
vlatch = None
vregs = [0] * 64
frame = 0
status_reads = 0
row = 0xFF
pressed = set()
events = {}
for k in keyspec.split():
    f, key = k.split(":")
    events.setdefault(int(f), []).append(key)
swio = {"mkid": 0, "reg": 0}


def page(p):
    p &= 0x7F                                   # 2MB layout: rampage(6:0)
    if p not in sram:
        sram[p] = bytearray(0x4000)
    return sram[p]


def rd(addr):
    global cs
    if 0x7B00 <= addr <= 0x7EFF:
        return xfer(0xFF)
    if addr == 0x7FF0:
        return 0x00                             # card present, no WP
    if addr >= 0x8000:
        if (rampage & 0x7F) == 127 and (addr & 0x3FFF) >= 0x2000:
            return m.memory[addr & 0x3FFF]          # page 127 top 8K = IPL RAM
        return page(rampage)[addr & 0x3FFF]
    return m.memory[addr]


def wr(addr, v):
    global cs, rampage
    if 0x7B00 <= addr <= 0x7EFF:
        xfer(v)
        return
    if addr == 0x7FF0:
        cs = v
        return
    if addr >= 0x8000:
        if (rampage & 0x7F) == 127 and (addr & 0x3FFF) >= 0x2000:
            m.memory[addr & 0x3FFF] = v
            return
        page(rampage)[addr & 0x3FFF] = v
        return
    if addr == 0x3FFE:
        rampage = v
    if addr >= 0x2000:
        m.memory[addr] = v                      # IPL RAM (ROM is not writable)


def xfer(v):
    r = 0xFF
    for i, c in enumerate(cards):
        if c and not (cs >> i) & 1:
            r &= c.xfer(v)
    return r


KEYS = {"UP": (8, 0x20), "DOWN": (8, 0x40), "LEFT": (8, 0x10), "RIGHT": (8, 0x80),
        "ENTER": (7, 0x80), "ESC": (7, 0x04), "SPACE": (8, 0x01)}


def inp(port):
    global status_reads, frame
    port &= 0xFF
    if port == 0x99:
        status_reads += 1
        if status_reads % 2 == 0:
            frame += 1
            on_frame()
            return 0x80
        return 0x00
    if port == 0xA9:
        v = 0xFF
        for k in pressed:
            r, b = KEYS[k]
            if r == row:
                v &= ~b
        return v & 0xFF
    if port == 0xA2:
        return 0xFF
    return 0xFF


psg_reg = 0


def out(port, v):
    global vaddr, vlatch, row, mapper, ipl_end, psg_reg
    port &= 0xFF
    if port == 0x99:
        if vlatch is None:
            vlatch = v
        else:
            if v & 0x80:
                vregs[v & 0x3F] = vlatch
            else:
                vaddr = vlatch | ((v & 0x3F) << 8)
            vlatch = None
    elif port == 0x98:
        vram[vaddr & 0x3FFF] = v
        vaddr += 1
        vlatch = None
    elif port == 0xAA:
        row = v & 0x0F
    elif port == 0xA8:
        ipl_end = True
    elif port == 0x40:
        swio["mkid"] = v
    elif port == 0x48:
        swio["reg"] = v
    elif port == 0x49 and swio["mkid"] == 40 and swio["reg"] == 0x11:
        mapper = v


def screen():
    base = (vregs[2] & 0x0F) << 10
    lines = []
    for y in range(24):
        s = ""
        for x in range(32):
            c = vram[base + y * 32 + x]
            s += chr(c & 0x7F) if 0x20 <= (c & 0x7F) < 0x7F else "."
            if c & 0x80:
                s = s[:-1] + s[-1].lower() if False else s
        hl = any(vram[base + y * 32 + x] & 0x80 for x in range(32))
        lines.append(("> " if hl else "  ") + s.rstrip())
    return "\n".join(lines)


held = {}


def on_frame():
    for k in list(held):
        held[k] -= 1
        if held[k] <= 0:
            pressed.discard(k)
            del held[k]
    if frame in events:
        print(f"--- frame {frame}: screen before {events[frame]} ---")
        print(screen())
        for k in events[frame]:
            pressed.add(k)
            held[k] = 2


m.set_read_callback(rd)
m.set_write_callback(wr)
m.set_input_callback(inp)
m.set_output_callback(out)
m.mark_addrs(0x2000, 0x2000, m.WRITE_MARK)
m.mark_addrs(0x7B00, 0x0400, m.READ_MARK | m.WRITE_MARK)
m.mark_addrs(0x7FF0, 1, m.READ_MARK | m.WRITE_MARK)
m.mark_addrs(0x8000, 0x8000, m.READ_MARK | m.WRITE_MARK)

ticks = 0
while not ipl_end and frame < 3000 and ticks < 2_000_000_000:
    m.ticks_to_stop = 100000
    m.run()
    ticks += 100000
    if m.halted:
        print("CPU halted at", hex(m.pc))
        break

# let the trampoline finish (JP 0)
print(f"--- end: frame {frame}, ticks {ticks} ({ticks / 3.58e6:.2f} s at 3.58 MHz), "
      f"PC {m.pc:04X}, IPL ended: {ipl_end}, mapper reg: {mapper} ---")
print(screen())
print("SD reads:", [c.reads if c else None for c in cards])
print("trampoline @3F00:", bytes(m.memory[0x3F00:0x3F07]).hex(), "rampage", rampage)
if dumpdir:
    cart = b"".join(bytes(page(p)) for p in range(32, 64))
    open(f"{dumpdir}/cart.bin", "wb").write(cart)
