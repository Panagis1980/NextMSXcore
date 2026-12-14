#!/usr/bin/env python3
r"""Small MSX2 emulator of this core's memory map, to debug software boots
(BIOS + Nextor + the MSXSD SD-card interface) without a hardware cycle.

  python3 msxemu.py --roms MSXROMS.ROM --nextor NEXTOR.ROM --side-cs0 \
      --sd2 partition.img [--secs 15] [--type 'SR~' --type-at 12]

--sd2 is a raw copy of the FAT16 partition (e.g. read from \\.\D: in PowerShell);
a synthetic MBR puts it at LBA 2048 (type 0Eh) with a FAT32 partition after it,
like the owner's side card. Prints the text written through BIOS CHPUT (DOS
and Nextor messages). --type puts keys in the BIOS key buffer (~ = RETURN).
--log logs SD commands, --trace/--trace-from/--dump-at trace instructions.
Result 2026-12-14: patched Nextor -> "NEXTOR.SYS version 2.12" + A:\> and SR
runs; unpatched NEXTOR.ROM -> "Nextor BASIC version 2.10" (no drive).

Models: slot 0 main ROM; slot 3 expanded: 3-0 SUB/EXT ROM, 3-1 1MB mapper
(ports FC-FF, readback = bank | ~mask), 3-2 MSXSD (Nextor ROM banks, 6000h bank
register, bank 7: RAM 7000-7AFF, SPI data 7B00-7EFF, 7FF0 CS/status), 3-3 empty.
VDP: VRAM, registers, S#0 vblank flag + interrupt (no display). PPI/PSG/RTC
stubs, no keys pressed. SD cards: SDHC in SPI mode.
Needs the 'z80' Python module (pip install z80), runs in WSL in seconds.
Note: the z80 module leaves IFF1 set after on_handle_active_int; cleared here.
"""
import argparse, struct, sys, os
import z80

SRAM_SIZE = 4 * 1024 * 1024
READ_MARK, WRITE_MARK = 1 << 1, 1 << 2


class SDCard:
    """SDHC card in SPI mode, byte-level."""
    def __init__(self, path, offset=0, mbr=None, log=None):
        self.f = open(path, 'rb') if path else None
        self.offset = offset          # image starts at this card byte
        self.mbr = mbr                # synthetic sector 0 (bytes) or None
        self.out = []                 # queued response bytes
        self.cmd = []
        self.app = False
        self.idle = True
        self.mode = None              # None / 'read' / 'mread' / 'write' / 'mwrite'
        self.lba = 0
        self.wbuf = None
        self.log = log
        self.writes = {}
        self.clock = None           # set for the realistic CMD12 model
        self.busy_until = 0
        self.busy_t = 0

    def sector(self, lba):
        if lba in self.writes:
            return self.writes[lba]
        if lba == 0 and self.mbr is not None:
            return self.mbr
        if self.f is None:
            return bytes(512)
        pos = lba * 512 - self.offset
        if pos < 0:
            return bytes(512)
        self.f.seek(pos)
        d = self.f.read(512)
        return d + bytes(512 - len(d))

    def data_block(self, lba):
        return [0xFF, 0xFE] + list(self.sector(lba)) + [0xFF, 0xFF]

    def xfer(self, b):
        # busy after CMD12 (R1b): the card drives 00 and ignores commands
        if self.clock and self.clock() < self.busy_until and not self.out:
            if self.cmd or (b & 0xC0) == 0x40:
                self.cmd.append(b)
                if len(self.cmd) == 6:
                    if self.log: self.log('SD busy: CMD%d ignored' % (self.cmd[0] & 0x3F))
                    self.cmd = []
            return 0x00
        # write data phase
        if self.mode in ('write', 'mwrite') and self.wbuf is not None:
            self.wbuf.append(b)
            if len(self.wbuf) == 515:      # token + 512 + crc
                self.writes[self.lba] = bytes(self.wbuf[1:513])
                if self.log: self.log('SD write lba %d' % self.lba)
                self.lba += 1
                self.out += [0x05, 0x00, 0x00, 0xFF]
                self.wbuf = None
                if self.mode == 'write':
                    self.mode = None
            return 0xFF
        if self.mode in ('write', 'mwrite') and self.wbuf is None and not self.cmd:
            if b == 0xFE or b == 0xFC:
                self.wbuf = [b]
                return 0xFF
            if b == 0xFD:
                self.mode = None
                self.out += [0xFF, 0x00, 0xFF]
                return 0xFF
        r = self.out.pop(0) if self.out else 0xFF
        if self.mode == 'mread' and not self.out:      # data keeps coming during CMD12
            self.out += self.data_block(self.lba)
            self.lba += 1
        if self.cmd or (b & 0xC0) == 0x40:
            self.cmd.append(b)
            if len(self.cmd) == 6:
                self.command(self.cmd[0] & 0x3F, struct.unpack('>I', bytes(self.cmd[1:5]))[0])
                self.cmd = []
        return r

    def command(self, c, arg):
        app, self.app = self.app, False
        r1 = 0x01 if self.idle else 0x00
        if self.log: self.log('SD %sCMD%d %08x' % ('A' if app else '', c, arg))
        if c == 0:
            self.idle = True; self.mode = None
            self.out = [0xFF, 0x01]
        elif c == 8:
            self.out = [0xFF, 0x01, 0x00, 0x00, (arg >> 8) & 0x0F, arg & 0xFF]
        elif c == 55:
            self.app = True
            self.out = [0xFF, r1]
        elif c == 41 and app:
            self.idle = False
            self.out = [0xFF, 0x00]
        elif c == 1:
            self.idle = False
            self.out = [0xFF, 0x00]
        elif c == 58:
            self.out = [0xFF, r1, 0xC0, 0xFF, 0x80, 0x00]
        elif c == 59 or c == 16:
            self.out = [0xFF, r1]
        elif c == 9:     # CSD v2, 8 GB-ish
            csd = bytes.fromhex('400E00325B5900003B377F800A4000') + b'\x01'
            self.out = [0xFF, 0x00, 0xFF, 0xFE] + list(csd) + [0xFF, 0xFF]
        elif c == 10:
            cid = bytes.fromhex('035344534333324780123456780123') + b'\x01'
            self.out = [0xFF, 0x00, 0xFF, 0xFE] + list(cid) + [0xFF, 0xFF]
        elif c == 17:
            self.out = [0xFF, 0x00] + self.data_block(arg)
        elif c == 18:
            self.mode = 'mread'; self.lba = arg + 1
            self.out = [0xFF, 0x00] + self.data_block(arg)
        elif c == 12:
            self.mode = None
            if self.clock:                  # real card: stuff byte, R1, then busy
                self.out = [0x3C, 0x00]
                self.busy_until = self.clock() + self.busy_t
            else:
                self.out = [0xFF, 0xFF, 0x00, 0xFF]
        elif c == 24:
            self.mode = 'write'; self.lba = arg; self.wbuf = None
            self.out = [0xFF, 0x00]
        elif c == 25:
            self.mode = 'mwrite'; self.lba = arg; self.wbuf = None
            self.out = [0xFF, 0x00]
        elif c == 13:
            self.out = [0xFF, 0x00, 0x00]
        else:
            self.out = [0xFF, 0x04 | r1]


class MSX:
    def __init__(self, a):
        self.a = a
        self.sram = bytearray(b'\xff' * SRAM_SIZE)
        roms = open(a.roms, 'rb').read()
        self.sram[0:len(roms)] = roms
        nx = open(a.nextor, 'rb').read()
        self.sram[0x20000:0x20000 + len(nx)] = nx
        for p in range(64, 128):
            self.sram[p * 16384:(p + 1) * 16384] = bytes(16384)
        self.m = z80.Z80Machine()
        self.mem = self.m.memory
        self.pslot = 0          # port A8
        self.sub3 = 0           # slot 3 sub-slot register
        self.mapper = [3, 2, 1, 0]
        self.nx_page = a.nx_start   # the IPL menu leaves bank 7 selected
        self.spi_cs = 0xFF
        self.spi_last = 0xFF
        self.vram = bytearray(0x20000)
        self.vreg = [0] * 64
        self.vlatch = None
        self.vaddr = 0
        self.vread = 0
        self.vwrite = False
        self.s0 = 0
        self.int_line = False
        self.ppi_c = 0
        self.psg_reg = 0
        self.psg = [0] * 16
        self.rtc_reg = 0
        self.rtc = [[0] * 16 for _ in range(4)]
        self.rtc[2][0] = 0x0A
        self.page_src = [None] * 4   # (backing offset, writable) per 16K CPU page
        self.trace = []
        self.logf = open(a.log, 'w') if a.log else None
        self.sd = [SDCard(None, log=self.log), SDCard(a.sd2, offset=a.part_lba * 512,
                   mbr=open(a.mbr, 'rb').read(512) if a.mbr else self.make_mbr(a.part_lba, a.part_type, a.part_sectors), log=self.log)]
        if a.side_cs0:   # on the Next the side card answers to CS FE (sd_cs0), not FD
            self.sd.reverse()
        m = self.m
        m.set_read_callback(self.rd)
        m.set_write_callback(self.wr)
        m.set_input_callback(self.inp)
        m.set_output_callback(self.out)
        m.mark_addrs(0, 0x10000, WRITE_MARK)
        m.mark_addrs(0xFFFF, 1, READ_MARK)
        self.remap()
        self.text = []
        self.t = 0
        if a.sd_busy_us:
            for c in self.sd:
                c.clock = lambda: self.t
                c.busy_t = int(a.sd_busy_us * 3.579545)
        self.sbank = [0, 1, 2, 3]; self.smodeA = 0; self.smodeB = 0
        import random
        rnd = random.Random(1)
        self.sram[0x80000:0x100000] = bytes(rnd.getrandbits(8) for _ in range(0x80000))
        for pg in (32, 33):                     # menu "no cartridge": no ROM header
            self.sram[pg * 16384:pg * 16384 + 2] = b'\0\0'
        if a.cart:                              # cartridge as the menu loads it
            c = open(a.cart, 'rb').read()
            self.sram[0x80000:0x80000 + len(c)] = c
        m.set_breakpoint(0x0919)   # CHPUT body (00A2 jumps here; BASIC calls it directly)

    def log(self, s):
        if self.logf:
            self.logf.write('%04x %s\n' % (self.m.pc, s))

    @staticmethod
    def make_mbr(lba, ptype, nsect):
        b = bytearray(512)
        e = struct.pack('<B3sB3sII', 0x80, b'\xff\xff\xff', ptype, b'\xff\xff\xff', lba, nsect)
        b[446:462] = e
        # second partition as on the owner's card: FAT32 (0Ch) after the first
        b[462:478] = struct.pack('<B3sB3sII', 0, b'\xff\xff\xff', 0x0C, b'\xff\xff\xff', lba + nsect, 57944064)
        b[510], b[511] = 0x55, 0xAA
        return bytes(b)

    # --- memory map -------------------------------------------------------
    def slot_of(self, page):
        ps = (self.pslot >> (page * 2)) & 3
        ss = (self.sub3 >> (page * 2)) & 3 if ps == 3 else None
        return ps, ss

    def src_of(self, page):
        ps, ss = self.slot_of(page)
        if ps == 0:
            return (page * 16384, False) if page < 2 else None
        if ps == 3 and ss == 0:
            if page == 0: return (0xC000, False)
            if page == 1: return (0x8000, False)
            return None
        if ps == 3 and ss == 1:
            return (0x100000 + (self.mapper[page] & 0x3F) * 16384, True)
        if ps == 3 and ss == 2 and page == 1:
            return (0x20000 + self.nx_page * 16384, False)
        if ps == 2 and self.a.escci:
            return ('escci', False)   # callbacks; never 'writable RAM'
        return None

    def remap(self):
        mem = self.mem
        news = [self.src_of(p) for p in range(4)]
        if news == self.page_src:
            return
        for p, old in enumerate(self.page_src):       # write back visible RAM
            if old is not None and old[1]:
                self.sram[old[0]:old[0] + 16384] = mem[p * 16384:(p + 1) * 16384]
        for p, new in enumerate(news):
            if new != self.page_src[p]:
                if new is None or new[0] == 'escci':
                    mem[p * 16384:(p + 1) * 16384] = b'\xff' * 16384
                else:
                    mem[p * 16384:(p + 1) * 16384] = self.sram[new[0]:new[0] + 16384]
        self.page_src = news
        for p, new in enumerate(news):
            base = p * 16384
            alias = new is not None and news.count(new) > 1
            if new is not None and new[1] and not alias:
                self.m.unmark_addrs(base, 16384, WRITE_MARK)
            else:
                self.m.mark_addrs(base, 16384, WRITE_MARK)
            if new is not None and new[0] == 'escci':
                self.m.mark_addrs(base, 16384, READ_MARK)
            else:
                self.m.unmark_addrs(base, 16384, READ_MARK)
        self.m.mark_addrs(0xFFFF, 1, WRITE_MARK | READ_MARK)
        if self.page_src[1] == (0x20000 + 7 * 16384, False):
            self.m.mark_addrs(0x7B00, 0x7FF0 - 0x7B00 + 1, READ_MARK)
            self.m.mark_addrs(0x7000, 0x1000, WRITE_MARK)

    def sync_page(self, p):
        s = self.page_src[p]
        if s is not None and s[1]:
            self.sram[s[0]:s[0] + 16384] = self.mem[p * 16384:(p + 1) * 16384]

    def nextor_visible(self):
        return self.slot_of(1) == (3, 2)

    # --- ESCCI (slot 2), SCC mode as left by the menu (rtl/escci.vhd) ---
    def escci_sel(self, addr, rd):
        b, A, B = self.sbank, self.smodeA, self.smodeB
        a15_13 = addr >> 13
        d1ffe = (addr & 0x1FFE) == 0x1FFE
        decA = (addr >> 11) == 0b10011 and not B & 0x20 and (b[2] & 0x3F) == 0x3F
        decB = (addr >> 11) == 0b10111 and B & 0x20 and b[3] & 0x80
        if not addr & 0x100 and not B & 0x10 and (decA or decB):
            return 2
        if ((a15_13 == 2 and not A & 0x40 and rd) or (a15_13 == 3 and rd) or
                (a15_13 == 4 and not decA and rd) or (a15_13 == 5 and not A & 0x40 and not decB and rd) or
                (a15_13 == 2 and A & 0x10) or (a15_13 == 3 and A & 0x10 and not d1ffe) or
                ((addr >> 14) == 1 and B & 0x10) or (a15_13 == 4 and B & 0x10) or
                (a15_13 == 5 and B & 0x10 and not d1ffe)):
            return 1
        return 0

    def escci_addr(self, addr):
        n = {2: 0, 3: 1, 0: 2, 1: 3}[(addr >> 13) & 3]
        return 0x80000 + (self.sbank[n] & 0x3F) * 8192 + (addr & 0x1FFF)

    def escci_rd(self, addr):
        sel = self.escci_sel(addr, True)
        if sel == 1:
            return self.sram[self.escci_addr(addr)]
        return 0xFF

    def escci_wr(self, addr, v):
        sel = self.escci_sel(addr, False)
        A, B = self.smodeA, self.smodeB
        if sel == 1:
            self.sram[self.escci_addr(addr)] = v
            self.log('ESCCI RAM write %04x=%02x' % (addr, v))
            return
        if sel == 2:
            return
        h = addr >> 11
        if h == 0b01010 and not A & 0x50 and not B & 0x10: self.sbank[0] = v
        if h == 0b01110 and not A & 0x50 and not B & 0x10: self.sbank[1] = v
        if h == 0b10010 and not B & 0x10: self.sbank[2] = v
        if h == 0b10110 and not A & 0x50 and not B & 0x10: self.sbank[3] = v
        if (addr >> 13) == 3 and (addr & 0x1FFE) == 0x1FFE and not B & 0x30:
            self.smodeA = v; self.log('ESCCI mode A = %02x' % v)
        if (addr >> 13) == 5 and (addr & 0x1FFE) == 0x1FFE and not A & 0x50:
            self.smodeB = v; self.log('ESCCI mode B = %02x' % v)

    def rd(self, addr):
        if self.page_src[addr >> 14] is not None and self.page_src[addr >> 14][0] == 'escci':
            return self.escci_rd(addr)
        if addr == 0xFFFF and (self.pslot >> 6) == 3:
            return (~self.sub3) & 0xFF
        if 0x7B00 <= addr <= 0x7FF0 and self.nextor_visible() and self.nx_page == 7:
            if addr == 0x7FF0:
                return 0x00                       # wp=0, pres_n=0, chg=0
            if addr <= 0x7EFF:
                r = self.spi_last
                self.spi_last = self.spi_xfer(0xFF)
                return r
        return self.mem[addr]                     # 7F00-7FEF: ROM

    def wr(self, addr, v):
        page = addr >> 14
        if addr == 0xFFFF and (self.pslot >> 6) == 3:
            self.sub3 = v
            self.remap()
            return
        s = self.page_src[page]
        if s is not None and s[0] == 'escci':
            self.escci_wr(addr, v)
            return
        if s is not None and s[1]:
            for q in range(4):                         # same segment in 2 pages
                if self.page_src[q] == s:
                    self.mem[q * 16384 + (addr & 0x3FFF)] = v
            return
        if page == 1 and self.nextor_visible():
            if addr == 0x6000:
                self.nx_page = v & 7
                self.remap()
                return
            if self.nx_page == 7:
                if 0x7000 <= addr <= 0x7AFF:
                    self.mem[addr] = v
                    self.sram[0x20000 + 7 * 16384 + (addr & 0x3FFF)] = v
                elif 0x7B00 <= addr <= 0x7EFF:
                    self.spi_last = self.spi_xfer(v)
                elif addr == 0x7FF0:
                    if v != self.spi_cs:
                        self.log('SPI CS %02x' % v)
                    self.spi_cs = v
        # writes to ROM / empty space are ignored

    def spi_xfer(self, b):
        r = 0xFF
        for i, card in enumerate(self.sd):
            if not (self.spi_cs >> i) & 1:
                r &= card.xfer(b)
        return r

    # --- I/O --------------------------------------------------------------
    def inp(self, port):
        p = port & 0xFF
        if p == 0x98:
            r = self.vread
            self.vread = self.vram[self.vaddr]
            self.vaddr = (self.vaddr + 1) & 0x1FFFF
            self.vlatch = None
            return r
        if p == 0x99:
            self.vlatch = None
            s = self.vreg[15] & 0x0F
            if s == 0:
                r = self.s0 | 0x1F
                self.s0 &= 0x7F
                self.int_line = False
                return r
            if s == 2:
                self.vtick = getattr(self, 'vtick', 0) + 1
                return 0x0C | (0x40 if self.vtick & 64 else 0) | (0x20 if self.vtick & 32 else 0)
            if s == 1:
                return 0x04          # V9958 id 2 << 1
            return 0x00
        if p == 0xA2:
            if self.psg_reg == 14:
                return 0x3F
            return self.psg[self.psg_reg & 15]
        if p == 0xA8:
            return self.pslot
        if p == 0xA9:
            return 0xFF
        if p == 0xAA:
            return self.ppi_c
        if p == 0xB5:
            blk = self.rtc[2] if False else None
            mode = self.rtc[0][13] if self.rtc_reg >= 13 else self.rtc[0][13]
            r = self.rtc_reg
            if r >= 13:
                return self.rtc[0][r] | 0xF0
            return self.rtc[self.rtc[0][13] & 3][r] | 0xF0
        if 0xFC <= p <= 0xFF:
            return self.mapper[p - 0xFC] | 0xC0
        return 0xFF

    def out(self, port, v):
        p = port & 0xFF
        if p == 0x98:
            self.vram[self.vaddr] = v
            self.vread = v
            self.vaddr = (self.vaddr + 1) & 0x1FFFF
            self.vlatch = None
        elif p == 0x99:
            if self.vlatch is None:
                self.vlatch = v
            else:
                lo, self.vlatch = self.vlatch, None
                if v & 0x80:
                    self.vreg[v & 0x3F] = lo
                else:
                    self.vaddr = ((self.vreg[14] & 7) << 14) | ((v & 0x3F) << 8) | lo
                    if not v & 0x40:
                        self.vread = self.vram[self.vaddr]
                        self.vaddr = (self.vaddr + 1) & 0x1FFFF
        elif p == 0x9A or p == 0x9B:
            pass
        elif p == 0xA0:
            self.psg_reg = v & 15
        elif p == 0xA1:
            self.psg[self.psg_reg] = v
        elif p == 0xA8:
            self.pslot = v
            self.remap()
        elif p == 0xAA:
            self.ppi_c = v
        elif p == 0xAB:
            if not v & 0x80:
                bit = (v >> 1) & 7
                self.ppi_c = (self.ppi_c | (1 << bit)) if v & 1 else (self.ppi_c & ~(1 << bit))
        elif p == 0xB4:
            self.rtc_reg = v & 15
        elif p == 0xB5:
            r = self.rtc_reg
            if r >= 13:
                self.rtc[0][r] = v & 15
            else:
                self.rtc[self.rtc[0][13] & 3][r] = v & 15
        elif 0xFC <= p <= 0xFF:
            self.mapper[p - 0xFC] = v
            self.remap()
        elif p == 0x2E:
            print('OUT 2E %02x' % v)

    # --- run --------------------------------------------------------------
    def screen(self):
        for p in range(4):
            self.sync_page(p)
        width = 80 if (self.vreg[0] & 0x08) else 40
        base = (self.vreg[2] & (0x7C if width == 80 else 0x7F)) << 10
        lines = ['VDP R0-R9: ' + ' '.join('%02x' % r for r in self.vreg[:10])]
        for y in range(24):
            row = self.vram[base + y * width: base + (y + 1) * width]
            lines.append(''.join(chr(c) if 32 <= c < 127 else '.' for c in row).rstrip())
        return '\n'.join(lines)

    def run(self, secs):
        m = self.m
        frame = 59736
        t = 0
        next_int = frame
        total = int(secs * 3579545)
        tr = open(self.a.trace, 'w') if self.a.trace else None
        while t < total:
            step = tr is not None and (self.nextor_visible() if self.a.trace_from is None else t >= self.a.trace_from * 3579545)
            if step and m.pc == self.a.dump_at and not getattr(self, 'dumped', False):
                open(self.a.trace + '.mem', 'wb').write(bytes(self.mem))   # 64K CPU view
                self.dumped = True
            if step:
                tr.write('%d %04x b%d %02x %02x A=%02x HL=%04x DE=%04x BC=%04x SP=%04x\n' % (
                    t, m.pc, self.nx_page, self.pslot, self.sub3, m.a, m.hl, m.de, m.bc, m.sp))
            f0 = m.frame_tick
            m.ticks_to_stop = 1 if step else 228
            m.run()
            if m.pc == 0x0919:                               # BIOS CHPUT breakpoint
                if self.slot_of(0)[0] == 0:
                    self.text.append(m.a)
                m.step_over_breakpoint()
            t += (m.frame_tick - f0) % 100000
            self.t = t
            if self.a.type and t >= self.a.type_at * 3579545 and t >= getattr(self, 'next_key', 0):
                # feed the text into the BIOS key buffer, a few keys when it is empty
                if not hasattr(self, 'keyq'):
                    self.keyq = list(self.a.type.replace('~', '\r').encode())
                self.next_key = t + 20000
                if self.keyq and self.slot_of(3) == (3, 1):
                    put = self.mem[0xF3F8] | self.mem[0xF3F9] << 8
                    get = self.mem[0xF3FA] | self.mem[0xF3FB] << 8
                    if put == get:
                        for _ in range(8):
                            if not self.keyq: break
                            self.mem[put] = self.keyq.pop(0)
                            put = put + 1 if put < 0xFC17 else 0xFBF0
                        self.mem[0xF3F8] = put & 0xFF; self.mem[0xF3F9] = put >> 8
            if t >= next_int:
                next_int += frame
                self.s0 |= 0x80
                if self.vreg[1] & 0x20:
                    self.int_line = True
            if self.int_line and m.iff1 and not m.int_disabled:
                m.on_handle_active_int()
                m.iff1 = 0; m.iff2 = 0      # the library leaves them set
                self.nints = getattr(self, "nints", 0) + 1
            if self.a.pctrace and t % 3579545 < 228:
                print('%5.2fs PC=%04x slots=%02x sub=%02x map=%s nx=%d' % (t / 3579545, m.pc, self.pslot, self.sub3, self.mapper, self.nx_page))
                sys.stdout.flush()
        if tr: tr.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--roms', required=True)
    ap.add_argument('--nextor', required=True)
    ap.add_argument('--sd2', help='image of the partition (or whole card with --part-lba 0)')
    ap.add_argument('--side-cs0', action='store_true', help='put the --sd2 card on CS FE (sd_cs0) instead of FD')
    ap.add_argument('--cart', help='ROM in slot 2 (implies --escci), as the menu loads it')
    ap.add_argument('--escci', action='store_true', help='model the ESCCI in slot 2 (SCC mode)')
    ap.add_argument('--sd-busy-us', type=float, default=0, help='real-card CMD12: data during the command, then busy (us)')
    ap.add_argument('--mbr', help='real sector 0 of the card (512 bytes)')
    ap.add_argument('--part-lba', type=int, default=2048)
    ap.add_argument('--part-type', type=lambda x: int(x, 0), default=0x0E)
    ap.add_argument('--part-sectors', type=int, default=4096000)
    ap.add_argument('--secs', type=float, default=8)
    ap.add_argument('--log')
    ap.add_argument('--pctrace', action='store_true')
    ap.add_argument('--type', help='text typed at --type-at (~ = RETURN)')
    ap.add_argument('--type-at', type=float, default=12)
    ap.add_argument('--nx-start', type=int, default=7, help='Nextor bank at BIOS start (IPL leaves 7)')
    ap.add_argument('--dump-at', type=lambda x: int(x, 16), default=-1)
    ap.add_argument('--trace-from', type=float, help='trace every instruction from this time (s)')
    ap.add_argument('--trace', help='per-instruction trace file while Nextor is visible in page 1')
    a = ap.parse_args()
    if a.cart:
        a.escci = True
    if a.type and a.type.startswith('@'):
        a.type = open(a.type[1:]).read().strip()
    msx = MSX(a)
    msx.run(a.secs)
    print('--- text printed through CHPUT:')
    print(bytes(msx.text).decode('latin-1').replace('\r', ''))
    print("ints", getattr(msx, "nints", 0), "JIFFY", msx.mem[0xFC9E] | msx.mem[0xFC9F] << 8, "PC %04x" % msx.m.pc)
    for card in msx.sd:     # sectors written by the MSX: which bytes changed
        for lba, new in sorted(card.writes.items()):
            card.writes.pop(lba)
            old = card.sector(lba)
            card.writes[lba] = new
            d = [i for i in range(512) if old[i] != new[i]]
            print('written lba %d: %d bytes changed %s' % (lba, len(d), d[:16]))
    if msx.logf: msx.logf.close()


if __name__ == '__main__':
    main()
