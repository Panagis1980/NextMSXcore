# Builds tiny 64K "BIOS" images that set a bitmap screen mode and fill VRAM
# with a known pattern, for checking the V9958 bitmap path in sim / hardware.
#   vdptest_g4.rom : SCREEN 5, 16 vertical bars of 16 px, colours 0..15
#   vdptest_g7.rom : SCREEN 8, byte = x (horizontal colour ramp)
import sys, os
out = sys.argv[1] if len(sys.argv) > 1 else '.'

def build(r0, g7, lines=212):
    regs = [(r0,0),(0x40,1),(0x1F,2),(0x04,7),(0x08,8),(0x80,9),(0x00,14)]
    tab = b''.join(bytes([v, 0x80 | r]) for v, r in regs) + bytes([0x00, 0x40])
    c = bytearray()
    c += b'\xF3'                       # DI
    c += b'\x21\x00\x01'               # LD HL,0100h (table)
    c += bytes([0x06, len(tab)])       # LD B,n
    c += b'\x0E\x99\xED\xB3'           # LD C,99h ; OTIR
    c += b'\x16\x00'                   # LD D,0
    outer = len(c)
    c += b'\x1E\x00'                   # LD E,0
    inner = len(c)
    c += b'\x7B'                       # LD A,E
    if not g7:
        c += b'\x0F\x0F\x0F\xE6\x0F\x47\x07\x07\x07\x07\xB0'   # A = ((E>>3)&15)*17
    c += b'\xD3\x98'                   # OUT (98h),A
    c += b'\x1C'                       # INC E
    if not g7:
        c += b'\xCB\x7B'               # BIT 7,E
        c += bytes([0x28, (inner - (len(c) + 2)) & 0xFF])   # JR Z,inner
    else:
        c += bytes([0x20, (inner - (len(c) + 2)) & 0xFF])   # JR NZ,inner
    c += bytes([0x14, 0x7A, 0xFE, lines])   # INC D ; LD A,D ; CP lines
    c += bytes([0x20, (outer - (len(c) + 2)) & 0xFF])       # JR NZ,outer
    c += b'\x18\xFE'                   # JR $
    rom = bytearray(b'\xFF' * 65536)
    rom[0:len(c)] = c
    rom[0x100:0x100 + len(tab)] = tab
    return bytes(rom)

open(os.path.join(out, 'vdptest_g4.rom'), 'wb').write(build(0x06, False))
open(os.path.join(out, 'vdptest_g7.rom'), 'wb').write(build(0x0E, True))
# short versions for simulation (40 lines only)
open(os.path.join(out, 'vdptest_g4_sim.rom'), 'wb').write(build(0x06, False, 40))
open(os.path.join(out, 'vdptest_g7_sim.rom'), 'wb').write(build(0x0E, True, 40))
