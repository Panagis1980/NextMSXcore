; VRAM read/write handshake test (RTL simulation, runs as the BIOS at 0000h,
; no RAM needed). TEXT1 mode, display on. VRAM 0000-03BF holds the low byte of
; each address. For every position P the program does what the BIOS cursor code
; does: read P, write the same value back to P, then at once read P+1. Nothing
; changes the contents, so every mismatch is a handshake bug (a read returning
; the wrong byte, or a write landing at the next address). After each sweep the
; error count (saturating at 255) is written to port 2Eh (shown in the sim trace).
;   sdasz80 -o vramrw.rel vramrw.s; sdldz80 -i vramrw.ihx vramrw.rel; makebin -s 65536
	.area	_HEADER (ABS)
	.org	0x0000
start:
	di
	ld	a, #0x00		; R0 = 00
	out	(0x99), a
	ld	a, #0x80
	out	(0x99), a
	ld	a, #0x50		; R1 = 50h: display on, TEXT1
	out	(0x99), a
	ld	a, #0x81
	out	(0x99), a
	ld	a, #0x00		; R2 = 00: name table at 0000
	out	(0x99), a
	ld	a, #0x82
	out	(0x99), a
	ld	a, #0x01		; R4 = 01: patterns at 0800
	out	(0x99), a
	ld	a, #0x84
	out	(0x99), a
	ld	a, #0xF4		; R7 = F4: white on blue
	out	(0x99), a
	ld	a, #0x87
	out	(0x99), a
	xor	a			; R14 = 0
	out	(0x99), a
	ld	a, #0x8E
	out	(0x99), a
	xor	a			; write address 0000
	out	(0x99), a
	ld	a, #0x40
	out	(0x99), a
	ld	hl, #0
	ld	bc, #960
fill:
	ld	a, l
	out	(0x98), a
	inc	hl
	dec	bc
	ld	a, b
	or	c
	jr	nz, fill

sweep:
	ld	hl, #0
	ld	e, #0
pos:
	ld	a, l			; read P
	out	(0x99), a
	ld	a, h
	out	(0x99), a
	in	a, (0x98)
	cp	l
	jr	z, 1$
	inc	e
	jr	nz, 1$
	dec	e
1$:
	ld	a, l			; write P back
	out	(0x99), a
	ld	a, h
	or	#0x40
	out	(0x99), a
	ld	a, l
	out	(0x98), a
	inc	hl			; read P+1 at once
	ld	a, l
	out	(0x99), a
	ld	a, h
	out	(0x99), a
	in	a, (0x98)
	cp	l
	jr	z, 2$
	inc	e
	jr	nz, 2$
	dec	e
2$:
	ld	a, h			; until P = 03BFh
	cp	#0x03
	jr	nz, pos
	ld	a, l
	cp	#0xBF
	jr	nz, pos
	ld	a, e
	out	(0x2E), a
	jr	sweep
