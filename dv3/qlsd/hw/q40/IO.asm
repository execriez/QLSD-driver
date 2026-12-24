; Q40 physical i/o - Mark J Swift 2026

; 2026-06-05  1.00  New. Q40 physical io routines (MS)

	section dv3

	include 'dev8_keys_q40_multiIO'
	include 'dev8_keys_q40'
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
	move.w	sr,d7
	moveq	#sms.info,d0
	trap	#1

	trap	#0
	ori.w	#$0700,sr		 ; disable interrupts for this

	moveq	#127,d3			; Dummy delay loop value cause we don't have one yet
	moveq	#1,d7			; Select card number 1
	bsr	io_selcard		; Tho just interested in the returned a4 IO address

	moveq	#0,d0
	moveq	#0,d6

	st	q40_fack		 ; clear interrupt flag
fd1s_wait
	btst	#Q40..frame,q40_ir	 ; frame interrupt?
	beq.s	fd1s_wait		 ; ... no
	st	q40_fack		 ; clear interrupt flag

fd1s_count
	move.l	#4096/50,d5		 ; dummy (large) counter
fd1s_loop
	and.b	ideo.alt(a4),d0
	bne.s	fd1s_loop		 ; never true
	subq.l	#1,d5
	bgt.s	fd1s_loop		 ; time-out loop

	addq.l	#1,d6
	btst	#Q40..frame,q40_ir	 ; frame interrupt?
	beq.s	fd1s_count		 ; ... no
	st	q40_fack		 ; clear interrupt flag

	lsl.l	#8,d6			 ; multiply loop timer by 4096
	lsl.l	#4,d6

	move.l	d6,d0
	move.w	d7,sr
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

t.ident	mkstr	{Q40}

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
