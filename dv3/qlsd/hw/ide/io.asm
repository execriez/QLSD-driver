; IDE physical i/o - Mark J Swift 2026

; 2026-06-05  1.00  new. IDE physical io routines to allow porting QLSD to IDE h/w (MS)

	xdef	io_inicard
	xdef	io_selcard
	xdef	io_deselcard
	xdef	io_wscard
	xdef	io_rscard

	include 'dev8_dv3_qlsd_keys'
	include 'dev8_keys_err'

ide.0	  equ	ide0
ide.1	  equ	ide1

ideo.alt  equ	IDE0A-IDE0

ideo.data equ	ideo_data+QHW_IOw-QHW_IO
ideo.errr equ	ideo_errr
ideo.scnt equ	ideo_scnt
ideo.sect equ	ideo_sect
ideo.cyll equ	ideo_cyll
ideo.cylh equ	ideo_cylh
ideo.head equ	ideo_head
ideo.cmd  equ	ideo_cmd
ideo.stat equ	ideo_stat

DATA_L_ENDIAN	EQU 1


;+++
; Initialise drive hardware
;
;	d0  r	error code
;	d3 c  p	delay loop value
;	d5 c  p	card number 1..3
;
;	status return 0, ERR.MCHK or ERR.FDIU
;---
io_inicard:
	movem.l	d3/d4/d7/a4,-(a7)

	; Kill the interrupts on primary
	lea	ide.0,a4
	move.b	#ide.nint,ideo.alt(a4)

	; Kill the interrupts on secondary
	lea	ide.1,a4
	move.b	#ide.nint,ideo.alt(a4)

	; Get IDE I/O address and drive/head value
	move.l	d5,d7
	bsr	ide_getio

	; Select drive and set LBA mode
	move.b	d4,ideo.head(a4)

; Note, ideo.alt
;  bit 1 nIEN Set this to stop the current device from sending interrupts.
;  bit 2 SRST Set, then clear (after 5us), this to do a "Software Reset" on all ATA drives on a bus

	; Assert software reset, interrupts disabled
	move.b	#ide.srst+ide.nint,ideo.alt(a4)

	; Delay at least 5 microseconds (it's always going to busy while reset is asserted)
	bsr	ide_wait_nbusy

	; Release software reset
	move.b	#ide.nint,ideo.alt(a4)

	; Allow reset recovery. IDE spec says reset can take up to 31 seconds
	; Wait for BSY to clear

	moveq	#32,d4

io_inicard_busy:
	bsr	ide_wait_nbusy
	beq.s	io_inicard_nbusy

	dbra	d4,io_inicard_busy

	; We've hit the end of the count, signal an error
	moveq	#err.mchk,d0
	bra.s	io_iniexit

io_inicard_nbusy:
	bsr	ide_wait_ready

io_iniexit
	movem.l	(a7)+,d3/d4/d7/a4
	rts

;+++
; Select card hardware
;
;	d0  r	error code
;	d3 c  p	delay loop value
;	d7 c	card number 1..3
;	a4  r	IDE I/O address
;
;	status return 0, ERR.MCHK or ERR.FDIU
;---

io_selcard:
	movem.l	d4/d7,-(a7)

	; dbgmsw
	;move.l	#$00ff00ff,131072+26624+32
	;move.l	#$ff00ff00,131072+26624+32+128
	;move.l	#$00ff00ff,131072+26624+32+256
	;move.l	#$ff00ff00,131072+26624+32+384

	andi.w	#3,d7
	beq.s	io_selcard_ipar

	bsr	ide_getio

	bsr	ide_wait_nbusy
	bne.s	io_selcard_done

	bsr	ide_wait_ready
	bne.s	io_selcard_done

	move.b	d4,ideo.head(a4)

	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0

	moveq	#$0,d0

io_selcard_done:
	movem.l	(a7)+,d4/d7
	rts

io_selcard_ipar
	moveq	#err.ipar,d0
	bra.s	io_selcard_done
	

;+++
; Deselect card hardware
;
;	d0  r	error code
;---

io_deselcard:
	moveq	#0,d0
	rts

;+++
; read sectors from a SD card - select drive before calling
;
;	d0  r	error code
;	d2 c  p number of sectors (at least 1!)
;	d3 c  p delay loop value
;	d6 c  p	sector number
;	a1 c  p address to write to
;	a4 c  p	IDE I/O address
;
;	status return 0 or ERR.MCHK
;---

io_rscard:
	movem.l	d1/d3,-(a7)

	; dbgmsw
	;move.l	#$00ff00ff,131072+26624+48
	;move.l	#$00ff00ff,131072+26624+48+128
	;move.l	#$00ff00ff,131072+26624+48+256
	;move.l	#$00ff00ff,131072+26624+48+384

	moveq	#4,d1		; number of retries on error

io_rscard_start:
	movem.l	d2/d3/d4/d5/d6/a4,-(a7)

	bsr	ide_wait_nbusy
	bne.s	io_rscard_err

	; kill the interrupts
	move.b	#ide.nint,ideo.alt(a4)

	; clear interupts (ideo.alt doesn't do that)
	move.b	ideo.stat(a4),d0

	; Set up sector count
	move.b  d2,ideo_scnt(a4) ; sectors

	; Set up LBA address
	move.b  d6,ideo.sect(a4)  ; LBA low byte

	lsr.l	#8,d6
	move.b  d6,ideo.cyll(a4)    ; LBA mid byte

	lsr.l	#8,d6
	move.b  d6,ideo.cylh(a4)    ; LBA high byte

 	move.b	#ide.read,ideo_cmd(a4)

	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0

	bsr	ide_wait_nbusy
	bne.s	io_rscard_err

io_rscard_wait:
	move.w	#255,d5

	bsr	ide_wait_drq
	bne.s	io_rscard_err

io_rscard_rlup:
	move.w	ideo.data(a4),d0
	DCB.w	(IO_L_ENDIAN+DATA_L_ENDIAN)&1,$E058
	
	move.w	d0,(a1)+
	dbra	d5,io_rscard_rlup
	
	subq.b	#1,d2
	bne.s	io_rscard_wait
	
	bsr	ide_wait_nbusy
	beq.s	io_rscard_done			; exit with no error

io_rscard_err:
	move.l	d0,d2
	move.l	d7,d5
	bsr	io_inicard
	bsr	io_selcard
	move.l	d2,d0

io_rscard_done:
	movem.l	(a7)+,d2/d3/d4/d5/d6/a4
	tst.l	d0
	beq.s	io_rscard_exit

	dbra	d1,io_rscard_start

io_rscard_exit:
	movem.l	(a7)+,d1/d3
	rts

;+++
; write sectors to a SD card - select drive before calling
;
;	d0  r	error code
;	d2 c  p number of sectors (at least 1!)
;	d3 c  p delay loop value
;	d6 c  p	sector number
;	a1 c  p address to read from
;	a4 c  p	IDE I/O address
;
;	status return 0 or ERR.MCHK
;---

io_wscard:
	movem.l	d1/d3,-(a7)

	; dbgmsw
	;move.l	#$ff00ff00,131072+26624+64
	;move.l	#$ff00ff00,131072+26624+64+128
	;move.l	#$ff00ff00,131072+26624+64+256
	;move.l	#$ff00ff00,131072+26624+64+384

	moveq	#4,d1		; number of retries on error

io_wscard_start:
	movem.l	d2/d3/d4/d5/d6/a4,-(a7)

	bsr	ide_wait_nbusy ; 4
	bne.s	io_wscard_err

	; kill the interrupts
	move.b	#ide.nint,ideo.alt(a4)

	; clear interupts (ideo.alt doesn't do that)
	move.b	ideo.stat(a4),d0

	; Set up sector count
	move.b  d2,ideo_scnt(a4) ; sectors

	; Set up LBA address
	move.b  d6,ideo.sect(a4)  ; LBA low byte

	lsr.l	#8,d6
	move.b  d6,ideo.cyll(a4)    ; LBA mid byte

	lsr.l	#8,d6
	move.b  d6,ideo.cylh(a4)    ; LBA high byte

	move.b	#ide.write,ideo_cmd(a4)

	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0
	move.b	ideo.alt(a4),d0

io_wscard_wait:
	move.w	#255,d5

	bsr.s	ide_wait_nbusy ; 5
	bne.s	io_wscard_err

	bsr	ide_wait_drq
	bne.s	io_wscard_err

io_wscard_rlup:
	move.w	(a1)+,d0
	DCB.w	(QHW_L_ENDIAN+DATA_L_ENDIAN)&1,$E058

	move.w	d0,ideo.data(a4)

	dbra	d5,io_wscard_rlup
	
	subq.b	#1,d2
	bne.s	io_wscard_wait
	
	bsr.s	ide_wait_nbusy ; 6
	beq.s	io_wscard_done			; exit with no error

io_wscard_err:
	move.l	d0,d2
	move.l	d7,d5
	bsr	io_inicard
	bsr	io_selcard
	move.l	d2,d0

io_wscard_done:
	movem.l	(a7)+,d2/d3/d4/d5/d6/a4
	tst.l	d0
	beq.s	io_wscard_exit

	dbra	d1,io_wscard_start

io_wscard_exit:
	movem.l	(a7)+,d1/d3
	rts

;+++
; Get IDE I/O address and drive/head value
;
;	d4  r	drive/head value for ideo_head
;	d7 c  p Card number (1..3)
;	a4 c  p	IDE I/O address
;
;
; BIT assignments in ideo_head
;
;	bit 7   = 1
;	bit 6   = 1	LBA mode enabled, rather than default CHS mode
;	bit 5   = 1
;	bit 4   = 0	drive 0 select
;	        = 1	drive 1 select
;	bit 3-0 =	head select bits (CHS mode)
;			logical block address, bits 27-24 (LBA mode)
;---

ide_getio:
	move.b	d7,d4
	subq.w	#1,d4

	lea	ide.0,a4		 ; assume primary
	roxr.b	#2,d4			 ; primary / secondary in C
	bcc.s	ide_getio_stslave
	lea	ide.1,a4		 ; it is secondary

ide_getio_stslave
	; kill the interrupts
	move.b	#ide.nint,ideo.alt(a4)

	; clear interupts
	move.b	ideo.stat(a4),d0

	lsr.b	#7-ide..slv,d4		 ; set prmary / slave bit
	ori.b	#ide.head,d4		 ; set basic head reg value
	ori.b	#ide.lba,d4		 ; set basic LBA msb reg value

ide_getio_exit
	moveq	#0,d0
	rts

;+++
; Wait for drive not busy (BSY=0)
;
;	d0  r	error code
;	d3 c  p	delay loop value
;	a4 c  p	IDE I/O address
;
;	status return 0 or ERR.MCHK
;---

ide_wait_nbusy:
	move.l	d3,d0

ide_wait_nbusy_lup:

	btst	#ide..busy,ideo.alt(a4)		; busy?
	beq.s	ide_err_chk			; ... no, exit
	subq.l	#1,d0				; wait
	bgt.s	ide_wait_nbusy_lup

ide_err_fdiu
	moveq	#err.fdiu,d0		; still in use, give up
	rts

;+++
; Wait for drive ready (RDY=1)
;
;	d0  r	error code
;	d3 c  p	delay loop value
;	a4 c  p	IDE I/O address
;
;	status return 0 or ERR.MCHK
;---

ide_wait_ready:
	move.l	d3,d0

ide_wait_ready_lup:

	btst	#ide..drdy,ideo.alt(a4)		; ready?
	bne.s	ide_err_chk			; ... yes, exit
	subq.l	#1,d0				; wait
	bgt.s	ide_wait_ready_lup

ide_err_mchk
	moveq	#err.mchk,d0
	rts

;+++
; Wait for data request ready (DRQ=1)
;
;	d0  r	error code
;	d3 c  p	delay loop value
;	a4 c  p	IDE I/O address
;
;	status return 0 or ERR.MCHK
;---

ide_wait_drq:
	move.l	d3,d0

ide_wait_drq_lup:

	btst	#ide..drq,ideo.alt(a4)		; DRQ ready?
	bne.s	ide_err_chk			; ... yes, exit
	subq.l	#1,d0				; wait
	bgt.s	ide_wait_drq_lup

	bra.s	ide_err_mchk

;+++
; Check for errors and clear interrupt (if enabled)
;
;	a4 c  p	IDE I/O address
;	d0  r	error code
;
;	status return 0 or ERR.MCHK
;---

ide_err_chk
	negx.l  d0
	add.l	d3,d0
	addq.l	#1,d0

ide_err_chk_lup:
	btst	#ide..err,ideo.stat(a4)		; error?
	bne.s	ide_err_mchk			; yes, exit error
	subq.l	#1,d0				; wait
	bgt.s	ide_err_chk_lup

	move.b	ideo.stat(a4),d0		; get status, clear interupts (ideo.alt doesn't do that)

ide_err_ok
	moveq	#0,d0
	rts


