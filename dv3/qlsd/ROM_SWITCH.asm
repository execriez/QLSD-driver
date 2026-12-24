; ROM_SWITCH for QLSD	1.01   @  Marcel kilgus
;
; 2022-01-25  1.00  add rom switching capability
; 2026-11-21  1.01  moved QLSD specific ROM switch code into inicrd_asm (MS)


	section procs

	xdef	rom_switch

	xref	romswitch

	include 'dev8_keys_qlv'
	include 'dev8_keys_err'
	include 'dev8_keys_qlhw'
	include 'dev8_keys_sbasic'
	include 'dev8_dv3_qlsd_keys'

;+++
; Switch to different ROM
;
; ROM_SWITCH 0-7,(0=no reset, 1=reset)
;---
rom_switch
	moveq	#1,d5			; Reset by default
	move.w	sb.gtint,a2
	jsr	(a2)
	subq.w	#1,d3
	beq.s	sw_do
	subq.w	#1,d3
	bne.s	rom_ipar

	move.w	2(a6,a1.l),d5		; reset?
sw_do
	move.w	(a6,a1.l),d6		; ROM number
	cmp.w	#7,d6
	bhi.s	rom_ipar

	bra	romswitch

rom_ipar
	moveq	#err.ipar,d0
	rts

	end
