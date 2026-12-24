; QLSD data i/o code - Tony Tebby 1999, W. Lenerz & Marcel Kilgus 2016-2018

; 2018-05-??  1.01  Implemented multiblock write (MK)
; 2018-05-29  1.02  Added hw_wscard/hw_wscard_api (MK)
; 2018-06-10  1.01  card_select optionally takes a card number (MK)
; 2018-06-11  1.01  Take the QLSD hardware lock before initialising card (MK)
; 2018-06-??  1.01  Added multiblock read (MK)
; 2018-06-12  1.02  Added hd_rscard_api (MK)
; 2026-06-05  1.03  new. Separated data io from physical io to allow porting QLSD to other h/w (MS)

	section dv3

	xdef	qlsd_1sec
	xdef	identstr
	xdef	inicrd
	xdef	romswitch
	xdef	card_select
	xdef	hd_rdirect		; direct read sector
	xdef	hd_rsint		; internal read sector
	xdef	hd_rscard		; read card sector
	xdef	hd_rscard_api		; read card sector (external)
	xdef	hd_ckroot		; read root sector
	xdef	hd_wdirect		; direct write sector
	xdef	hd_wsint		; internal write sector
	xdef	hd_wscard		; card write sector
	xdef	hd_wscard_api		; card write sector (external)

	xref	io_1sec
	xref	io_identstr
	xref	io_inicard
	xref	io_romswitch
	xref	io_selcard
	xref	io_deselcard
	xref	io_rscard
	xref	io_wscard
	xref	hd_hold 		; reserve the interface
	xref	hd_release		; release the interface

	include 'dev8_keys_qlv'
	include 'dev8_keys_err'
	include 'dev8_keys_sys'
	include 'dev8_keys_qlhw'
	include 'dev8_keys_qdos_sms'
	include 'dev8_dv3_qlsd_keys'

;+++
; Set up 1 second loop timer
;
;	d0  r	1 second timer
;
; Relies on interrupts not being disabled
;---

qlsd_1sec
	bra	io_1sec


;+++
; Return hardware identity string
;
;       a1  r	pointer to hardware version string
;	d0	0 if ROM version of QLSD 
;---

identstr
	bra	io_identstr


;+++
; Return hardware identity string
;
;       a1  r	pointer to hardware version string
;	d0	0 if ROM version of QLSD 
;---

romswitch
	bra	io_romswitch


;+++
; This routine initialises an sdhc card
;
;	d0  r	error code
;	d5 c  p card number (1...3)
;	a3 c  p driver linkage block
;
;	status return 0, ERR.MCHK or ERR.FDIU
;---

inireg	reg	d1/d2/d3/d5/a2/a6

inicrd	andi.w	#3,d5
	beq.s	inicrd_ipar
	movem.l inireg,-(a7)
	move.l	qlsd_sysvars(a3),a6	; so caller doesn't have to provide it
	move.l	hdl_1sec(a3),d0 	; something like one second timeout
lock_wait
	bset	#7,sys_qlsd(a6) 	; prevent poll from accessing device
	beq.s	lock_ok 		; got the lock, proceed
	subq.l	#3,d0
	bgt.s	lock_wait
	movem.l (a7)+,inireg
	moveq	#err.fdiu,d0		; still in use, give up
	rts

inicrd_ipar
	moveq	#err.ipar,d0
	rts


lock_ok
	move.l	hdl_1sec(a3),d3 	; something like one second timeout

	bsr	io_inicard

ini_rts bclr	#7,sys_qlsd(a6) 	; release device
	movem.l (a7)+,inireg
	tst.l	d0
	rts
	
	
;+++
; Select card
;
;	d0  r	error code
;	d7 cr	drive number 1..8 or card nmbr+128 / card number 1..3
;	a2  r	I/O pointer #1 for use by IO routines (each io routine will decide use)
;	a3 c  p driver linkage block
;	a4  r	I/O pointer #2 for use by IO routines (each io routine will decide use)
;
;	status return 0, ERR.MCHK or ERR.FDIU
;---

selreg	reg	d7/a2


card_select
	bclr	#7,d7
	bne.s	was_card_number
	lea	hdl_unit-1(a3),a2
	move.b	(a2,d7.w),d7		; card nbr (1...3)

was_card_number
	move.l	hdl_1sec(a3),d3 	; something like one second timeout
	bsr	io_selcard

	tst.l	d0
	rts


;+++
; Deselect error code
;
;	d0 cr	error code
;	a2 c  p I/O pointer #1 for use by IO routines (each io routine will decide use)
;	a3 c  p pointer to DDB
;	a4 c	I/O pointer #2 for use by IO routines (each io routine will decide use)
;
;	status returns whatever was in d0 at entry
;---
card_deselect
	bsr	io_deselcard
	tst.l	d0			; make error ccr active again
	rts


;+++
; External API for reading absolute sectors from a SD card.
;
;	d0 cr	sector number (abs or rel to partition) / error code
;	d2 c  p number of sectors to read (1 = 1 sector, 2 = 2 sects etc)
;	d7 c  p card number (1 to 3)
;	a1 c  p address to read into, MUST be large enough to hold the total nbr of sectors requested
;	a3 c  p linkage block
;
;	status return 0 or ERR.MCHK
;---
hd_rscard_api
	andi.w	#3,d7
	beq.s	hdr_ipar
	bset	#7,d7			; mark as "card number" for card_select
	move.l	a6,-(sp)
	move.l	qlsd_sysvars(a3),a6	; so caller doesn't have to provide it
	bsr.s	hd_rscard
	move.l	(sp)+,a6
	rts

hdr_ipar
	moveq	#err.ipar,d0
hdr_exit
	rts


;+++
; This routine reads a sector from an sdhc card.
;
; For hd_rscard the sector number is absolute to the SD card, all other take
; a sector number relative to the mounted partition file.
;
; All normal read accesses to the card go through here.
; Read is done via background transfer.
;
;	d0 cr	sector number (abs or rel to partition) / error code
;	d1    p
;	d2 c  p number of sectors to read (1 = 1 sector, 2 = 2 sects etc)
;	d7 c  p drive ID / number  (from 1 to 8)
;	a1 c  p address to read into, MUST be large enough to hold the total nbr of sectors requested
;	a3 c  p linkage block
;	a4 c  p drive definition (not for hd_rscard)
;	a6 c  p system variables
;
;	status return 0 or ERR.MCHK
;	The sector number is for sectors 512 bytes long.
;---
rscardreg reg	d1/d2/d3/d6/d7/a1/a2/a4

hd_ckroot
	moveq	#0,d0			; root sector
	moveq	#1,d2			; one sector only
hd_rdirect
hd_rsint
	add.l	sdf_partoffset(a4),d0	; sector relative to container file!

; Read card sector without partition offset (a4 not needed in this case)
hd_rscard
	jsr	hd_hold 		; hold the drive for me
	bne.s	hdr_exit		; can't
	movem.l rscardreg,-(a7)

	move.l	d0,d6

	bsr	card_select		; select the card. Sets a2/a4!
	bne.s	hdr_rts 		; ...didn't work

	move.l	hdl_1sec(a3),d3 	; something like one second timeout
	bsr	io_rscard

hdr_rts	bsr	card_deselect		; de-select the card and re-set ccr
	movem.l (a7)+,rscardreg
	jmp	hd_release		; will jump to hd_release & test d0


;+++
; External API for writing absolute sectors to a SD card
;
;	d0 cr	sector number / error code
;	d2 c  p number of sectors (at least 1!)
;	d7 c  p drive ID / number  (from 1 to 8)
;	a1 c  p address to read from
;	a3 c  p linkage block
;
;	status return 0 or ERR.MCHK
;---
hd_wscard_api
	andi.w	#3,d7
	beq.s	hdw_ipar
	bset	#7,d7			; mark as "card number" for card_select
	move.l	a6,-(sp)
	move.l	qlsd_sysvars(a3),a6	; so caller doesn't have to provide it
	bsr.s	hd_wscard
	move.l	(sp)+,a6
	rts

hdw_ipar
	moveq	#err.ipar,d0
hdw_exit
	rts


;+++
; This routine writes a sector to a sdhc card via background transfer.
;
; For hd_wscard the sector number is absolute to the SD card, all other take
; a sector number relative to the mounted partition file.
;
;	d0 cr	sector number / error code
;	d2 c  p number of sectors (at least 1!)
;	d7 c  p drive ID / number  (from 1 to 8)
;	a1 c  p address to read from
;	a3 c  p linkage block
;	a4 c  p drive definition (not for hd_wscard)
;
;	status return 0 or ERR.MCHK
;
;	The sector number is for sectors 512 bytes long.
;---
wscardreg reg	d1-d4/d6/d7/a1/a2/a4

hd_wdirect
hd_wsint
	add.l	sdf_partoffset(a4),d0	; sector relative to container file!

; Write sector without partition offset (a4 not needed in this case)
hd_wscard
	jsr	hd_hold 		; hold the drive for me
	bne	hdw_exit		; can't
	movem.l wscardreg,-(a7)

	move.l	d0,d6

	bsr	card_select		; select the card. Sets a2/a4!
	bne.s	hdw_rts 		; ...didn't work

	move.l	hdl_1sec(a3),d3 	; something like one second timeout
	bsr	io_wscard

hdw_rts	bsr	card_deselect		; de-select the card and re-set ccr
	movem.l (a7)+,wscardreg
	jmp	hd_release		; release & return

	end
