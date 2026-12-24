; QLSD init code 1.06				 W. Lenerz + M. Kilgus 2021
;
; 2018-29-05  1.01  Output the recognised hardware revison (MK)
; 2020-04-05  1.02  Removed CARD_INIT (wl)
; 2020-05-08  1.03  Added network driver call (MK)
; 2021-02-07  1.04  Changed Minerva detection to version-based (MK)
; 2021-02-07  1.05  Added support for QLSD-ROM card (MK)
; 2026-11-20  1.06  removed QLSD version identify code and added it to inicrd_asm (MS)


	section init

	include 'dev8_dv3_qlsd_keys'
	include 'dev8_keys_qdos_sms'
	include 'dev8_keys_qlv'
	include 'dev8_keys_sys'
	include 'dev8_mac_proc'
	include 'dev8_mac_text'
	include 'dev8_mac_assert'

	xdef	init

	xref	win_init
	xref	dv3_addfd
	xref	qlf_table
	xref	inicrd
	xref	nd_init
	xref	boot_init
	xref	identstr

inirgs	reg	d7/a0/a3
ini.d7	equ	0
ini.a0	equ	4

; d7: 0 = ROM start, 1 = RESPR start
init	movem.l inirgs,-(a7)
	lea	qlf_table,a1
	jsr	dv3_addfd		; return d7 = "thing"
	jsr	win_init

	moveq	#sms.info,d0
	trap	#1
	move.l	a0,qlsd_sysvars(a3)	; save so we don't need sms.info again
	clr.b	sys_qlsd(a0)		; make sure it's clean

	assert	qlsd.smsq,0		; so we can reuse d0=0
	cmp.l	#sysid.sq,(a0)		; SMSQ/E
	beq.s	set_os

; Minerva always had the unfortunate "feature" that channel open calls cannot
; change the address of the channel definition block. Earliest version I could
; find is 1.61, which already had this problem. But it cannot be identified by
; the "Minerva extension block", which was only created later. So we check
; the version number. GoldCard patches do the same, so I think we should be fine
	moveq	#qlsd.minerva,d0
	cmp.w	#'60',d2
	bcc.s	set_os

	moveq	#qlsd.qdos,d0		; Otherwise we assume QDOS
set_os	move.b	d0,qlsd_os(a3)

	moveq	#1,d5			; init drive 1
	jsr	inicrd
	move.l	d0,d7			; remember error for later

; Output hardware version information
	move.l	ini.a0(sp),a0		; channel ID
	move.w	ut.wtext,a2
	lea	t.hw(pc),a1		; "H/W"
	jsr	(a2)

	bsr	identstr		; identify hardware 
	move.l	d0,d6			; save error. Zero if ROM switch is supported

write_hw
	jsr	(a2)			; HW revision

	lea	t.c1(pc),a1		; "card 1"
	jsr	(a2)

	lea	t.nf(pc),a1		; "not found"
	tst.l	d7
	bne.s	write_msg		; ... not found

	lea	t.in(pc),a1		; "initialised"
write_msg
	jsr	(a2)

	move.l	qlsd_sysvars(a3),a4	; nd_init needs sysVar in a4
	bsr	nd_init 		; RESPR version will have empty stub
	bsr	boot_init		; Also init BOOT device in ROM version

	movem.l (a7)+,inirgs

	move.w	sb.inipr,a2
	tst.b	d6			; ROM switching supported?
	bne.s	no_rom
	lea	procs_rom,a1		; ROM_SWITCH only for ROM version
	jsr	(a2)
no_rom
	lea	procs,a1		; Remaining procedures
	jmp	(a2)

procs
	proc_stt
	proc_def WIN_DRIVE
	proc_def WIN_USE
	proc_def WIN_CHECK
	proc_end
	proc_stt
	proc_end

procs_rom
	proc_stt
	proc_def ROM_SWITCH
	proc_end
	proc_stt
	proc_end

t.hw	mkstr	{H/W }
t.c1	mkstr	{: Card 1 }
t.nf	mkstr	{not found\}
t.in	mkstr	{initialised\}

	end
