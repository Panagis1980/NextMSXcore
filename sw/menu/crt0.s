; MSX2 Next game menu - start-up code (IPL ROM at 0000h-1FFFh, RAM at 2000h-3FFFh)
	.module crt0
	.globl	_main
	.globl	l__INITIALIZER
	.globl	s__INITIALIZED
	.globl	s__INITIALIZER

	.area	_HEADER (ABS)
	.org	0x0000
	di
	im	1
	jp	init

	.org	0x0038
	ei
	reti
	.org	0x0066
	retn

	.org	0x0080
init:
	ld	sp, #0x3800
	ld	a, #0xFF		; MSXSD (slot 3-2): bank FF = SPI interface at 7B00h/7FF0h
	ld	(#0x6000), a
	call	gsinit
	call	_main
1$:	halt
	jr	1$

	.area	_HOME
	.area	_CODE
	.area	_INITIALIZER
	.area	_GSINIT
	.area	_GSFINAL
	.area	_DATA
	.area	_INITIALIZED
	.area	_BSEG
	.area	_BSS
	.area	_HEAP

	.area	_GSINIT
gsinit::
	ld	bc, #l__INITIALIZER
	ld	a, b
	or	a, c
	jr	z, 2$
	ld	de, #s__INITIALIZED
	ld	hl, #s__INITIALIZER
	ldir
2$:
	.area	_GSFINAL
	ret
