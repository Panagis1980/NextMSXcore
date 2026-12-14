; MSX2 Next game menu - helpers
	.module util
	.area	_CODE

; unsigned char *scan32(unsigned char *p, unsigned int n) __sdcccall(0)
; Finds the next 32h byte (LD (nn),A) in p[0..n-1]; returns the address after
; it, or 0. n must not be 0.
_scan32::
	pop	de
	pop	hl
	pop	bc
	push	bc
	push	hl
	push	de
	ld	a, #0x32
	cpir
	ret	z
	ld	hl, #0
	ret
