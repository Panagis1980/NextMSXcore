/*
 * MSX2 Next - cartridge menu (runs from the IPL ROM at power-on)
 *
 * Lists the .ROM files of both SD cards (SD1 = CS FEh = sd_cs0, SD2 = CS FDh = sd_cs1),
 * looking in \MACHINES\MSX2\ROMS, else \ROMS, else the root folder. The chosen
 * ROM is loaded into the ESCCI cartridge memory (slot 2, SRAM pages 32-63,
 * max 512K), its mapper is guessed and set, and the BIOS is started.
 *
 * Memory while the IPL runs (all slots = 3, sub-slots FBh):
 *   0000-1FFF IPL ROM (this program)     2000-3FFF IPL RAM (data, stack)
 *   4000-7FFF MSXSD (SPI at 7B00h/7FF0h) 8000-BFFF window on SRAM page [3FFEh]
 * A write to port A8h ends the IPL.
 */
#include <stdint.h>
#include <string.h>
#include "font.h"

typedef uint8_t  u8;
typedef uint16_t u16;
typedef uint32_t u32;

__sfr __at 0x40 SWIOP_MKID;
__sfr __at 0x48 SWIOP_REGNUM;
__sfr __at 0x49 SWIOP_REGVAL;
__sfr __at 0x98 VDP_DATA;
__sfr __at 0x99 VDP_CMD;
__sfr __at 0x9A VDP_PAL;
__sfr __at 0xA0 PSG_ADDR;
__sfr __at 0xA1 PSG_WR;
__sfr __at 0xA2 PSG_RD;
__sfr __at 0xA9 PPI_B;
__sfr __at 0xAA PPI_C;

#define SPI_CTRL	(*(volatile u8 *)0x7FF0)
#define RAMPAGE		(*(volatile u8 *)0x3FFE)
#define WINDOW		((u8 *)0x8000)
#define CART_PAGE	32
#define CART_MAX	0x80000UL
#define W16(p)		(*(u16 *)(p))
#define W32(p)		(*(u32 *)(p))

extern u8 mmc_cs;
unsigned char MMC_Init(void);
unsigned char MMC_Read(unsigned long lba, unsigned char *buf) __sdcccall(0);
unsigned char *scan32(unsigned char *p, unsigned int n) __sdcccall(0);

/* ------------------------------------------------------------------ data */

#define MAXE	96
#define NAMEL	29

typedef struct {
	u8   card;
	u32  clus;
	u32  size;
	char name[NAMEL + 1];
} entry_t;

static entry_t ent[MAXE];
static u8  idx[MAXE];
static u8  nent;

static u8  secbuf[512];
static u8  fatbuf[512];
static u32 fatbuf_lba;
static u8  is32, spc;
static u32 fat_lba, root_lba, data_lba, root_clus;
static u16 root_secs;
static u32 d_clus, d_lba;
static u16 d_left;
static char lfn[32];
static u8  lfn_ok;
static char line[33];

/* ------------------------------------------------------------------- VDP */

static void vreg(u8 r, u8 v)
{
	VDP_CMD = v;
	VDP_CMD = r | 0x80;
}

static void vaddr(u16 a)
{
	VDP_CMD = a & 0xFF;
	VDP_CMD = ((a >> 8) & 0x3F) | 0x40;
}

static void vfill(u16 a, u8 v, u16 n)
{
	vaddr(a);
	while (n--) VDP_DATA = v;
}

static void vfont(u16 a)
{
	u16 i;
	vaddr(a);
	for (i = 0; i < sizeof(font); i++) VDP_DATA = font[i];
}

/* MSX2 default palette: 0RRR0BBB, 00000GGG */
static const u8 pal[32] = {
	0x00,0, 0x00,0, 0x11,6, 0x33,7, 0x17,1, 0x27,3, 0x51,1, 0x27,6,
	0x71,1, 0x73,3, 0x61,6, 0x64,6, 0x11,4, 0x65,2, 0x55,5, 0x77,7
};

/* Graphic 1: patterns 0000h, names 1800h, colours 2000h, sprites off */
static const u8 vregs[] = { 0x00, 0x40, 0x06, 0x80, 0x00, 0x36, 0x07, 0x04 };

static void vdp_init(void)
{
	u8 i;
	for (i = 0; i < 8; i++) vreg(i, vregs[i]);
	vreg(8, 0x0A);			/* sprites off, 64K VRAM */
	vreg(9, 0x00);
	vreg(14, 0);
	vreg(16, 0);
	for (i = 0; i < 32; i++) VDP_PAL = pal[i];
	vfill(0x0000, 0, 0x4000);
	vfont(0x0100);			/* 20h-7Fh normal */
	vfont(0x0500);			/* A0h-FFh highlighted (colour table) */
	vfill(0x2000, 0xF4, 16);	/* white on dark blue */
	vfill(0x2010, 0x1B, 16);	/* black on light yellow */
	vfill(0x1800, ' ', 768);
	vfill(0x1B00, 0xD0, 1);
}

/* write len chars of s at (x,y), padding with blanks; hi = highlight */
static void vprint(u8 x, u8 y, const char *s, u8 len, u8 hi)
{
	char c;
	vaddr(0x1800 + (u16)y * 32 + x);
	while (len--) {
		c = *s ? *s++ : ' ';
		if ((u8)c < 0x20 || (u8)c > 0x7E) c = '?';
		VDP_DATA = c | hi;
	}
}

static void vwait(void)
{
	(void)VDP_CMD;
	while (!(VDP_CMD & 0x80)) ;
}

/* ----------------------------------------------------------------- input */

#define K_UP	0x01
#define K_DOWN	0x02
#define K_LEFT	0x04
#define K_RIGHT	0x08
#define K_FIRE	0x10
#define K_ESC	0x20

static u8 keys(void)
{
	u8 r7, r8, j, k = 0;

	PPI_C = 8; r8 = ~PPI_B;
	PPI_C = 7; r7 = ~PPI_B;
	PSG_ADDR = 15; PSG_WR = 0x03;	/* joystick port 1, pins 6/7 high */
	PSG_ADDR = 14; j = ~PSG_RD;

	if ((r8 & 0x20) || (j & 0x01)) k |= K_UP;
	if ((r8 & 0x40) || (j & 0x02)) k |= K_DOWN;
	if ((r8 & 0x10) || (j & 0x04)) k |= K_LEFT;
	if ((r8 & 0x80) || (j & 0x08)) k |= K_RIGHT;
	if ((r7 & 0x80) || (r8 & 0x01) || (j & 0x10)) k |= K_FIRE;
	if (r7 & 0x04) k |= K_ESC;
	return k;
}

/* ------------------------------------------------------------------- FAT */

static u32 clus2lba(u32 c)
{
	u8 m;
	c -= 2;
	for (m = spc; m > 1; m >>= 1) c <<= 1;
	return data_lba + c;
}

static u8 eoc(u32 c)
{
	return c < 2 || c >= 0x0FFFFFF7UL;
}

static u32 fat_next(u32 c)
{
	u32 lba;
	u16 off;

	if (is32) {
		lba = fat_lba + (c >> 7);
		off = ((u16)c & 127) << 2;
	} else {
		lba = fat_lba + (c >> 8);
		off = ((u16)c & 255) << 1;
	}
	if (lba != fatbuf_lba) {
		if (!MMC_Read(lba, fatbuf)) return 0;
		fatbuf_lba = lba;
	}
	if (is32) return W32(fatbuf + off) & 0x0FFFFFFFUL;
	c = W16(fatbuf + off);
	return c >= 0xFFF7 ? 0x0FFFFFFFUL : c;
}

static u8 is_fat(void)
{
	return (secbuf[0x36] == 'F' && secbuf[0x37] == 'A' && secbuf[0x38] == 'T') ||
	       (secbuf[0x52] == 'F' && secbuf[0x53] == 'A' && secbuf[0x54] == 'T');
}

static u8 fat_mount(u8 card)
{
	u32 part = 0, fatsz;
	u8 n;

	mmc_cs = card ? 0xFD : 0xFE;
	fatbuf_lba = 0xFFFFFFFFUL;
	if (!MMC_Init()) return 0;
	if (!MMC_Read(0, secbuf)) return 0;
	if (!is_fat()) {
		part = W32(secbuf + 0x1C6);
		if (!MMC_Read(part, secbuf) || !is_fat()) return 0;
	}
	if (W16(secbuf + 11) != 512) return 0;
	spc = secbuf[13];
	fat_lba = part + W16(secbuf + 14);
	root_secs = W16(secbuf + 17) >> 4;
	fatsz = W16(secbuf + 22);
	is32 = 0;
	root_clus = 0;
	if (!fatsz) {
		fatsz = W32(secbuf + 36);
		root_clus = W32(secbuf + 44);
		is32 = 1;
	}
	root_lba = fat_lba;
	for (n = secbuf[16]; n; n--) root_lba += fatsz;
	data_lba = root_lba + root_secs;
	return 1;
}

static void dir_open(u32 c)
{
	if (!c) c = root_clus;
	d_clus = c;
	if (c) {
		d_lba = clus2lba(c);
		d_left = spc;
	} else {
		d_lba = root_lba;
		d_left = root_secs;
	}
}

static u8 dir_read(void)
{
	if (!d_left) {
		if (!d_clus) return 0;
		d_clus = fat_next(d_clus);
		if (eoc(d_clus)) return 0;
		d_lba = clus2lba(d_clus);
		d_left = spc;
	}
	d_left--;
	return MMC_Read(d_lba++, secbuf);
}

static const u8 lfnoff[13] = { 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

static void lfn_add(const u8 *e)
{
	u8 i, pos;

	if (e[0] & 0x40) {
		memset(lfn, 0, sizeof(lfn));
		lfn_ok = 1;
	}
	pos = ((e[0] & 0x1F) - 1) * 13;
	for (i = 0; i < 13; i++, pos++) {
		u8 lo = e[lfnoff[i]], hi = e[lfnoff[i] + 1];
		if (pos >= 31 || (lo == 0xFF && hi == 0xFF)) break;
		lfn[pos] = hi ? '?' : lo;
	}
}

/* Scan directory c. want != 0: return the cluster of sub-directory 'want'
   (11-char 8.3 name), 1 if not found. want == 0: add .ROM files to the list. */
static u32 dir_scan(u32 c, const char *want, u8 card)
{
	u8 *e;
	entry_t *t;
	char *p, *dot;

	dir_open(c);
	lfn_ok = 0;
	while (dir_read()) {
		for (e = secbuf; e < secbuf + 512; e += 32) {
			if (!e[0]) return 1;
			if (e[0] == 0xE5) { lfn_ok = 0; continue; }
			if (e[11] == 0x0F) { lfn_add(e); continue; }
			if (want) {
				if ((e[11] & 0x10) && !memcmp(e, want, 11))
					return W16(e + 26) | ((u32)W16(e + 20) << 16);
			} else if (!(e[11] & 0x18) && e[0] != '.' &&
			           e[8] == 'R' && e[9] == 'O' && e[10] == 'M' &&
			           W32(e + 28) && nent < MAXE) {
				t = &ent[nent];
				t->card = card;
				t->clus = W16(e + 26) | ((u32)W16(e + 20) << 16);
				t->size = W32(e + 28);
				p = t->name;
				if (lfn_ok) {
					strncpy(p, lfn, NAMEL);
					p[NAMEL] = 0;
					dot = 0;
					for (; *p; p++) if (*p == '.') dot = p;
					if (dot) *dot = 0;
				} else {
					memcpy(p, e, 8);
					p[8] = 0;
					for (p += 7; p >= t->name && *p == ' '; p--) *p = 0;
				}
				idx[nent] = nent;
				nent++;
			}
			lfn_ok = 0;
		}
	}
	return 1;
}

static const char path1[] = "MACHINES   MSX2       ROMS       ";
static const char path2[] = "ROMS       ";

/* follow 'n' path components from the root; returns the directory cluster
   (0 = FAT16 root), or 1 if a component is missing */
static u32 dir_find(const char *path, u8 n)
{
	u32 c = 0;
	while (n--) {
		c = dir_scan(c, path, 0);
		if (c == 1) return 1;
		path += 11;
	}
	return c;
}

static void scan_card(u8 card)
{
	u32 c;
	if (!fat_mount(card)) return;
	c = dir_find(path1, 3);
	if (c == 1) c = dir_find(path2, 1);
	if (c == 1) c = 0;
	dir_scan(c, 0, card);
}

/* ------------------------------------------------------------------ list */

static u8 upc(char c)
{
	return (c >= 'a' && c <= 'z') ? c - 32 : c;
}

static int8_t ncmp(const char *a, const char *b)
{
	while (*a && upc(*a) == upc(*b)) { a++; b++; }
	return upc(*a) < upc(*b) ? -1 : (upc(*a) > upc(*b));
}

static void sort(void)
{
	u8 i, j, t;
	for (i = 1; i < nent; i++) {
		t = idx[i];
		for (j = i; j && ncmp(ent[idx[j - 1]].name, ent[t].name) > 0; j--)
			idx[j] = idx[j - 1];
		idx[j] = t;
	}
}

/* ------------------------------------------------------------------ load */

static void load(entry_t *t, u8 page, u16 o)
{
	u32 c = t->clus, left = t->size, lba;
	u8 s;

	if (left > CART_MAX) left = CART_MAX;
	while (left && !eoc(c)) {
		lba = clus2lba(c);
		for (s = spc; s && left; s--) {
			RAMPAGE = page;
			if (!MMC_Read(lba++, WINDOW + o)) return;
			o += 512;
			if (o == 0x4000) { o = 0; page++; }
			left = left > 512 ? left - 512 : 0;
		}
		c = fat_next(c);
	}
}

/* mapper guess (as openMSX does): count LD (nn),A per bank register address */
static u8 guess(u32 size)
{
	u8 pages, *p, *q;
	u16 n, a;
	u16 scc = 0, kon = 0, a8 = 0, a16 = 0;

	if (size <= 0x8000) return 0;		/* plain ROM: SCC mapper, banks 0-3 */
	pages = (size + 0x3FFF) >> 14;
	if (pages > 32) pages = 32;
	while (pages--) {
		RAMPAGE = CART_PAGE + pages;
		p = WINDOW;
		n = 0x3FFE;
		while (n && (q = scan32(p, n))) {
			n -= q - p;
			p = q;
			a = W16(p);
			switch (a) {
			case 0x5000: case 0x9000: case 0xB000: scc++; break;
			case 0x4000: case 0x8000: case 0xA000: kon++; break;
			case 0x6800: case 0x7800: a8++; break;
			case 0x6000: kon++; a8++; a16++; break;
			case 0x7000: scc++; a8++; a16++; break;
			case 0x77FF: a16++; break;
			}
		}
	}
	if (a8) a8--;
	/* ESCCI types: 00 Konami SCC, 10 Konami, 01 ASCII8, 11 ASCII16 */
	if (scc >= kon && scc >= a8 && scc >= a16) return 0;
	if (kon >= a8 && kon >= a16) return 2;
	if (a8 >= a16) return 1;
	return 3;
}

static const char *const mname[4] = { "SCC", "ASCII8", "KONAMI", "ASCII16" };

static void status(const char *s)
{
	vprint(0, 22, s, 32, 0);
}

static void start(u8 sel)
{
	entry_t *t;
	u8 map = 0;
	u8 *tr = (u8 *)0x3F00;

	if (sel) {
		t = &ent[idx[sel - 1]];
		status("Loading...");
		if (fat_mount(t->card)) {
			if (t->size <= 0x2000) {
				load(t, CART_PAGE, 0x0000); load(t, CART_PAGE, 0x2000);
				load(t, CART_PAGE + 1, 0x0000); load(t, CART_PAGE + 1, 0x2000);
			} else if (t->size <= 0x4000) {
				load(t, CART_PAGE, 0); load(t, CART_PAGE + 1, 0);
			} else {
				load(t, CART_PAGE, 0);
			}
			map = guess(t->size);
			strcpy(line, "Mapper: ");
			strcat(line, mname[map]);
			status(line);
		}
	} else {
		/* no cartridge: no ROM header at 4000h/8000h of slot 2 */
		RAMPAGE = CART_PAGE;     W16(WINDOW) = 0;
		RAMPAGE = CART_PAGE + 1; W16(WINDOW) = 0;
	}
	SPI_CTRL = 0xFF;
	SWIOP_MKID = 40;
	SWIOP_REGNUM = 0x11;
	SWIOP_REGVAL = map;

	while (keys()) vwait();

	/* trampoline at FF00h (IPL RAM 3F00h = page 127): select slot 0 and boot */
	tr[0] = 0x3E; tr[1] = 0xF0;		/* ld a,0F0h  */
	tr[2] = 0xD3; tr[3] = 0xA8;		/* out (0A8h),a */
	tr[4] = 0xC3; tr[5] = 0; tr[6] = 0;	/* jp 0 */
	RAMPAGE = 127;
	((void (*)(void))0xFF00)();
}

/* ------------------------------------------------------------------ menu */

#define ROWS	19
#define TOP	2

static void item(u8 i, u8 row, u8 hi)
{
	const char *s = i ? ent[idx[i - 1]].name : "- No cartridge (MSX BASIC) -";
	vprint(0, TOP + row, " ", 1, hi);
	vprint(1, TOP + row, s, 31, hi);
}

static void info(u8 i)
{
	entry_t *t;
	u16 k;
	char *p = line;
	if (!i) { status(""); return; }
	t = &ent[idx[i - 1]];
	strcpy(p, "SD1  ");
	if (t->card) p[2] = '2';
	p += 5;
	k = (t->size + 1023) >> 10;
	if (k >= 1000) *p++ = '0' + k / 1000;
	if (k >= 100) *p++ = '0' + k / 100 % 10;
	if (k >= 10) *p++ = '0' + k / 10 % 10;
	*p++ = '0' + k % 10;
	*p++ = 'K';
	*p = 0;
	status(line);
}

void main(void)
{
	u8 sel = 0, top = 0, ntot, i, k, last = 0, rep = 0;

	vdp_init();
	PSG_ADDR = 7; PSG_WR = 0xBF;		/* port A in, port B out, sound off */
	vprint(0, 0, "  MSX2 NEXT - CARTRIDGE MENU", 32, 0);
	status("Reading SD cards...");
	nent = 0;
	scan_card(0);
	scan_card(1);
	SPI_CTRL = 0xFF;
	sort();
	ntot = nent + 1;
	vprint(0, 23, " ENTER/FIRE:start  ESC:no cart", 32, 0);

	for (;;) {
		if (sel < top) top = sel;
		if (sel >= top + ROWS) top = sel - ROWS + 1;
		for (i = 0; i < ROWS; i++) {
			if (top + i < ntot) item(top + i, i, (top + i == sel) ? 0x80 : 0);
			else vprint(0, TOP + i, "", 32, 0);
		}
		info(sel);

		for (;;) {
			vwait();
			k = keys();
			if (k != last) { rep = 20; last = k; if (k) break; continue; }
			if (k && !--rep) { rep = 3; break; }
		}
		if (k & K_ESC) start(0);
		if (k & K_FIRE) start(sel);
		if ((k & K_UP) && sel) sel--;
		if ((k & K_DOWN) && sel + 1 < ntot) sel++;
		if (k & K_LEFT) sel = sel > ROWS ? sel - ROWS : 0;
		if (k & K_RIGHT) sel = sel + ROWS < ntot ? sel + ROWS : ntot - 1;
	}
}
