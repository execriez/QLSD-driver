; Amiga A1200 physical i/o - Mark J Swift 2026

; 2026-06-05  1.00  new. Amiga A1200 physical io routines (MS)

	section dv3

	include 'dev8_keys_a1k_multiIO'
	include 'dev8_keys_sys'
	include 'dev8_keys_qdos_sms'
	include 'dev8_mac_text'

	xdef	io_1sec
	xdef	io_identstr
	xdef	io_romswitch

	include 'dev8_dv3_qlsd_hw_ide_io_asm'

onesecreg reg	d4/d5/d6/d7/a0/a4/a5

io_1sec
	movem.l onesecreg,-(sp)

	moveq	#sms.info,d0
	trap	#1

	moveq	#127,d3			; Dummy delay loop value cause we don't have one yet
	moveq	#1,d7			; Select card number 1
	bsr	io_selcard		; Tho just interested in the returned a4 IO address
	lea	ideo.alt(a4),a5

	move.w	sys_rand(a0),d7		; Good for JS/JSL1 etc not sure if this works on SMSQ

io_1secwait
	cmp.w	sys_rand(a0),d7		; wait for sys_rand to change
	beq.s	io_1secwait

	move.w	sys_rand(a0),d7		; get current value of sys_rand
	moveq	#0,d6

io_1seclup1
	move.w	#4096/50,d5
	moveq	#0,d0
io_1seclup2
	and.b	(a5),d0
	bne.s	io_1seclup2		; never true
	subq.w	#1,d5
	bgt.s	io_1seclup2		; time-out loop

	addq.l	#1,d6
	beq.s	io_1secbreak

	cmp.w	sys_rand(a0),d7		; wait for sys_rand to change
					; which should indicate that poll routine has triggered
	beq.s	io_1seclup1

io_1secbreak
	lsl.l	#8,d6			; multiply loop timer by 4096
	lsl.l	#4,d6

	move.l	d6,d0

	movem.l (sp)+,onesecreg
	rts

;+++
; Return hardware identity string
;
;       a1  r	pointer to hardware version string
;	d0	0 if multiple ROMs are supported 
;---
identreg reg	d0-d1/d6

io_identstr
	lea	t.ident(pc),a1
	moveq	#err.nimp,d0
	rts

t.ident	mkstr	{A1200}

;+++
; Switch ROM and optionally reset
;
;      	d6    p ROM slot to switch to
;      	d5    p =0 if RESET not required
;---

io_romswitch
	moveq	#err.nimp,d0
	rts

	end
