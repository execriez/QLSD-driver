; Q68 Initilaise an SHDC card (via bit-banging)  1.04 (C) W. Lenerz 2017-2024
; QLSD physical i/o - Tony Tebby 1999, W. Lenerz & Marcel Kilgus 2016-2018
;
; 2018-05-??  1.01  Implemented multiblock write (MK)
; 2018-06-??  1.01  Added multiblock read (MK)
; 2026-06-05  1.03  new. Collected all QLSD specific physical io routines together (MS)
; 2026-12-17  1.04  Removed 16 bit transfer code to keep code within 16K


;+++
;
; COMMAND NOTES
;
; When you send a command to the card, you will expect a response.
; In order to receive the response data, you must transmit something to generate the clock.
; Normally, you transmit 0xFF.
;
; Suppose you have just sent CMD0: Now you need to read the response.
; You transmit 0xFF repeatedly until the card responds with something other than 0xFF
;
; An R1 status falways forms part of the response structure as the first byte
;
; Bit  Meaning
; 7    Always 0 (start bit)
; 6    Parameter error
; 5    Address error
; 4    Erase sequence error
; 3    Command CRC error
; 2    Illegal command
; 1    Erase reset
; 0    In idle state
;
; If the response is 0xFF, then the status byte is not yet ready to read.
; So the routine should loop until the received status is not 0xFF
;
; TYPICAL INITIALISATION sends commands follow this order
; Although, we are not interested in identifying card types
;
; Command    SDSC v1.x  SDSC v2.0  SDHC       SDXC       Response
; CMD0       Yes        Yes        Yes        Yes        R1
; CMD8       No         Yes        Yes        Yes        R7
; CMD55      Yes        Yes        Yes        Yes        R1
; ACMD41     Yes        Yes        Yes        Yes        R1
; CMD58      Yes        Yes        Yes        Yes        R3
; CMD16      Yes        Yes        No need    No need    R1
;
; CMD0 – GO_IDLE_STATE
; Command:  Byte 0 0x40 (CMD0), Bytes 1–4 0x00000000 (argument), Byte 5 0x95 (CRC)
; Response: R1, Expected: 0x01
; Indicates the card has entered idle state.
;
; Put the card into SPI mode (Provide at least 74 clock cycles)
;
; CMD8 – SEND_IF_COND
; Command:  Byte 0 (CMD8), Bits 31–12 0x00000 (reserved) 11–8 0x1 (2.7–3.6 V) 7–0 0xAA Check pattern, Byte 5 0x87 (CRC)
; Response: R7, Expected: 01 00 00 01 AA
;         = R1 status, Reserved, Reserved, Voltage acceptance Check pattern (0xAA)
;
;
; CMD55 – APP_CMD
; Command:  Byte 0 0x77 (CMD55), Bytes 1–4 0x00000000 (argument), Byte 5 0xFF (CRC disabled in SPI mode)
; Response: R1, Expected: 0x01
;
; ACMD41 – SD_SEND_OP_COND
; Command:  Byte 0 0x69 (ACMD41), Bytes 1–4 0x40000000 (Bit 30, Host supports high-capacity cards), Byte 5 0xFF
; Response: R1, Expected: 0x01 Still initialising
;                         0x00 Initialisation complete
;
; CMD58 – READ_OCR
; Command:  Byte 0 0x7A (CMD58), Bytes 1–4 0x00000000 (argument), Byte 5 0xFF (CRC disabled in SPI mode)
; Response: R3, Expected: 0x00, folowed by 4 byte OCR
;         = R1 status, OCR Bit 31 Power Up Status, 1 = Card power-up complete
;                          Bit 30 CCS, 1 = SDHC/SDXC, 0 = SDSC
;                          Bit 29 UHS-II, UHS-II status
;                          Bit 23 to 15 Voltage window, Supported voltage ranges
;
; CMD16 - SET_BLOCKLEN
; Command:  Byte 0 0x50 (CMD16), Bytes 1–4 0x00000200 (Block length argument), Byte 5 0xFF (CRC disabled in SPI mode)
; Response: R1, Expected: 0x00 Success
;                         0x04 Illegal command
;                         0x40 Parameter error
;
;+++

	section dv3

	xdef	io_1sec
	xdef	io_inicard
	xdef	io_selcard
	xdef	io_deselcard
	xdef	io_wscard
	xdef	io_rscard
	xdef	io_identstr
	xdef	io_romswitch

	include 'dev8_keys_err'
	include 'dev8_keys_sys'
	include 'dev8_keys_qlhw'
	include 'dev8_keys_qdos_sms'
	include 'dev8_dv3_qlsd_keys'
	include 'dev8_mac_text'

	include 'dev8_keys_q68'

readreg reg	d1-d7/a1-a3
sendreg reg	d1-d7/a1-a3

;+++
; Set up 1 second loop timer
;
;	d0  r	1 second timer
;
;---
io.1sec reg	d5/d6/d7/a0/a5
io_1sec
	movem.l io.1sec,-(sp)
	move.w	sr,d7
	moveq	#sms.info,d0
	trap	#1

	trap	#0
	ori.w	#$0700,sr		 ; disable interrupts for this

	lea	mmc1_cs+drv_read,a5	 ; address of read register
	moveq	#2,d6

sd1s_wait
	moveq	#pc.intrf,d0
	and.b	pc_intr,d0		 ; frame interrupt?
	beq.s	sd1s_wait		 ; ... no
	or.b	sys_qlir(a0),d0 	 ; clear interrupt flag value
	move.b	d0,pc_intr		 ; clear interrupt bit

	subq.w	#1,d6			 ; make sure it is genuine
	bgt.s	sd1s_wait

sd1s_count
	move.l	#4096/50,d5		 ; dummy (large) counter
	moveq	#0,d0
sd1s_loop
	and.b	(a5),d0
	bne.s	sd1s_loop		 ; never true
	subq.l	#1,d5
	bgt.s	sd1s_loop		 ; time-out loop

	addq.l	#1,d6

	moveq	#pc.intrf,d0
	and.b	pc_intr,d0		 ; frame interrupt?
	beq.s	sd1s_count		 ; ... no
	or.b	sys_qlir(a0),d0 	 ; clear interrupt flag value
	move.b	d0,pc_intr		 ; clear interrupt bit

	lsl.l	#8,d6			 ; multiply loop timer by 4096
	lsl.l	#4,d6

	move.l	d6,d0
	move.w	d7,sr
	movem.l (sp)+,io.1sec
	rts


;+++
; This routine initialises an sdhc card
; *** read/write via bit bang
;
;	d0  r	error code
;	d1    s
;	d2    s
;	d3 c  s delay loop value
;	d5 c  p card number (1...3)
;	a2 c  p pointer to interface base
;	a3 c  p driver linkage block
;
;	status return 0, ERR.MCHK or ERR.FDIU
;
; algo :
; put into spi mode
; cmd0
; cmd8
; cmd58
; cmd55
; cmd58
;---

io_inicard:
	move.l	#mmc1_cs,a2		; point to card physical addresses
	move.l	d5,d0
	subq.b	#1,d0
	mulu	#q68.coff,d0
	add.w	d0,a2			; a2 points to the correct addresses for this drive

	sf	drv_cs(a2)		; unselect drive

	st	drv_clk(a2)		; set clock low
	st	drv_dout(a2)		; set output to high

	move.w	sr,d0
	trap	#0
	move.w	d0,-(a7)

; now put card into SPI mode		; pretend to send many bytes, toggles clock
	moveq	#15,d2
inilp1	moveq	#-1,d0
	bsr	sendbyte
	dbf	d2,inilp1

	st	drv_cs(a2)		; enable the card

; CMD0 – GO_IDLE_STATE

; send cmd0 101 times or until correct response
	moveq	#100,d2 		; nbr of loop iterations +1
inilp2	move.l	#$40000000,d0
	move.w	#$95,d1
	bsr	snd_cmdbb 		; send command 0 - put to idle
	bne.s	lp2dbf			; command sending went wrong ->
	subq.b	#1,d1			; sent OK, but correct response?
	beq.s	reply1			; ... yes ->
lp2dbf	dbf	d2,inilp2		; ... no, try again
	bra	ini_err 		; if we get here, no correct answer from card

; CMD8 – SEND_IF_COND

; here I got a valid reply , so cmd0 was successful
; now try to send command8

reply1
	move.l	#$48000001,d0		; prepare cmd8
	move.w	#$aa87,d1
	bsr	snd_cmdbb 		; send command 8, return 1 + 4 more bytes
	bne.s	docmd55	 		; tx error, could be a SDSC v1.x card
	cmp.b	#1,d1			; correct response?
	bne.s	docmd55	 		; no, could be a SDSC v1.x card

	bsr	readbyte		; 2
	bsr	readbyte		; 3
	bsr	readbyte		; 4
	move.b	d0,d2			; keep 4th response byte
	bsr	readbyte		; 5
	cmp.b	#1,d2			; 4th response byte must be 1
	bne	ini_err 		; but it isn't
	cmp.b	#$aa,d0 		; 5th response byte must be $aa
	bne	ini_err 		; but is isn't

; CMD58 – READ_OCR

; here I got a correct reply from command8, now do command58

docmd55
	move.l	#$7a000000,d0		; send command 58 -read ocr
	move.w	#$87,d1
	bsr	snd_cmdbb 		;
	bne.s	ini_err
	bsr.s	readbyte		; 1 get 4 more response bytes
	bsr.s	readbyte		; 2
	bsr.s	readbyte		; 3
	bsr.s	readbyte		; 4

; Now do cmd55 followed by cmd41  (acmd41)

; CMD55 – APP_CMD

	move.w	#$9fff,d2		; should be enough on a slow machine

inilp3	move.l	#$77000000,d0		; send command 55 (special command to follow)
	move.w	#$87,d1
	bsr.s	snd_cmdbb
	bne.s	ini_err 		; pb on send command

; ACMD41 – SD_SEND_OP_COND

	move.l	#$69400000,d0		; send acmd41 (sd_send_op_cond)
	move.w	#$87,d1
	bsr.s	snd_cmdbb 		; reply will be 0 if success
	bne.s	ini_err
	tst.b	d1			; check for correct reply from card
	beq.s	reply2			; got correct reply
	dbf	d2,inilp3		; still initialising, so try again
	bra.s	ini_err 		; if we get here, reply never was 0

; CMD58 – READ_OCR

reply2
	move.l	#$7a000000,d0		; send command 58 -read ocr
	move.w	#$87,d1
	bsr.s	snd_cmdbb 		;
	bne.s	ini_err
	bsr.s	readbyte		; 1 get 4 more response bytes
	move.b	d0,d2			; keep response 1
	bsr.s	readbyte		; 2
	bsr.s	readbyte		; 3
	bsr.s	readbyte		; 4
	andi.b	#$40,d2 		; is this an SDHC or SDXC card?
	bne.s	ini_ok			; ... yes

					; ... no, must be a SDSC v2.0
; CMD16 - SET_BLOCKLEN

blk_sz	
	move.l	#$FFFFFFFF,131072	; dbgmsw

	move.l	#$50000002,d0		; ... no, try CMD16, to set 512 block size
	move.w	#$00ff,d1
	bsr.s	snd_cmdbb 		; set block size
	cmp.b	#0,d1			; correct reply?
	bne.s	ini_err

ini_ok	moveq	#0,d0

ini_out move.w	(a7)+,sr

	clr.b	drv_cs(a2)		; unselect drive
	tst.l	d0
	rts
		
ini_err 
	moveq	#err.mchk,d0
	bra.s	ini_out
		

;+++
; This routine reads a byte from an sdhc card through bit-banging.
; A byte is read bit by bit, the MSB comes first.
;
;      d0  r	byte read
;      d1    s
;      a2 c  p	pointer to interface base for the selected card
;
;      no error return
;+++

readbyte
	moveq	#7,d1			; dbf for 8 bits
	moveq	#0,d0			; d0 will contain result
rblp	clr.b	drv_clk(a2)		; set clock low
	tst.b	drv_din(a2)		; got a bit  ?
	beq.s	nextbit 		; ... no
	bset	d1,d0			; ... yes, show it
nextbit st	drv_clk(a2)		; set clock high
	dbf	d1,rblp
	rts

;+++
; This routine sends a command to an sdhc card. The command is 6 bytes long.
; Bytes are sent via bitbang.
; On entry d0 contains the first 4 bytes and d1.w the last two.
;
;	d0 cr	first 4 command bytes / error code
;	d1 cr	.W : 2 last command bytes / return byte
;	d3    s
;	a2 c  p pointer to interface base
;
;	status return 0 or ERR.MCHK (card didn't reply)
;
; It then reads the R1 status byte and returns it in d1.
;
;---

; I could loop this, but it's just a few bytes anyway

snd_cmdbb
	move.w	d1,-(a7)		; sendbyte destroys d1
	move.l	d0,d3
	moveq	#-1,d0
	bsr.s	sendbyte		; (pretend to) send a byte (sends 8 clock pulses)
	move.l	d3,d0
	rol.l	#8,d0
	bsr.s	sendbyte		; send first byte
	rol.l	#8,d0
	bsr.s	sendbyte		; send next byte
	rol.l	#8,d0
	bsr.s	sendbyte		; send 3rd byte
	rol.l	#8,d0
	bsr.s	sendbyte		; send 4th byte
	move.w	(a7)+,d3
	move.w	d3,d0
	ror.w	#8,d0
	bsr.s	sendbyte		; penultimate byte
	move.b	d3,d0
	bsr.s	sendbyte		; last byte
; now wait for response
	move.w	#99,d3
waitlp	bsr.s	readbyte		; get response byte, myst be <>-1 if success
	cmp.b	#-1,d0			; was reply -1 (=bad)?
	bne.s	got_rplyi		; ...  no, so we're done ok
	dbf	d3,waitlp		; ...  yes, command not finished yet
	moveq	#err.mchk,d0		; if we get here, card didn't reply in time
	rts
got_rplyi
	move.b	d0,d1			; return byte
	moveq	#0,d0			; all OK
	rts


;++++
; This routine sends a byte to an sdhc card through bit-banging.
; A byte is sent bit by bit, the MSb comes first.
;
;      d0 c  p byte to send
;      d1    s
;      a2 c  p	pointer to interface base for the selected card
;
;      no error return
;++++

sendbyte
	moveq	#7,d1			; dbf for 8 bits
sb_lp
	btst	d1,d0			; is this bit set?
	beq.s	not_set 		; ... no
	st	drv_dout(a2)		; ...yes output to high, bit was set
	bra.s	common
not_set clr.b	drv_dout(a2)		; output to low, bit was not set
common	clr.b	drv_clk(a2)		; clock low
	st	drv_clk(a2)		; clock high
	dbf	d1,sb_lp		; do for all bits
	rts


;+++
; Select card hardware
;
;	d0  r	error code
;	d3 c  p	delay loop value
;	d7 c	card number 1..3
;	a2  r	pointer to interface base
;
;	status return 0, ERR.MCHK or ERR.FDIU
;---

io_selcard:
	move.l	#mmc1_cs,a2		; point to card physical addresses
	move.l	d7,d0
	subq.b	#1,d0
	mulu	#q68.coff,d0
	add.w	d0,a2			; a2 points to the correct addresses for this drive
	st	drv_cs(a2)		; enable the card
	moveq	#0,d0
	rts


;+++
; Deselect card
;
;	a2 c  p pointer to interface base
;	a3 c  p pointer to DDB
;---
io_deselcard:
	clr.b	drv_cs(a2)		; unselect drive
	rts


;+++
; This routine writes a sector to an sd(hc) card via background transfer.
;
;	d0 cr	sector number / error code
;	d2 c  p number of sectors (at least 1!)
;	d7 c  p drive ID / number  (from 0 to 7)
;	a1 c  p address to read from
;	a2 c  p	pointer to interface base
;	a3 c  p linkage block
;
;	status return 0 or ERR.TRNS
;
;	The sector number is for sectors 512 bytes long. The interface needs
;	the sector (or "block") number.
;---

io_wscard
	move.b	q68_slug,-(a7)
	sf	q68_slug

	movem.l sendreg,-(a7)

	st	drv_cs(a2)		; enable the card


	move.l	d6,d7			; (first) sector to write

	moveq	#24,d0			; cmd24 = write single block
	move.w	#$fe,d6 		; start token for single block
	subq.w	#1,d2			; prepare for dbf
	beq.s	wrtlp8			; ...only single block
	moveq	#25,d0			; cmd25 = write multiple blocks
	move.w	#$fc,d6 		; start token for multi-block

; first send command24 or 25 to the card
wrtlp8
	move.l	d7,d1			; block to write
	bsr	snd_cmd 		; send command now
	bne.s	hdw_dis 		; ooops
	tst.b	d1			; return needs to be 0
	bne.s	hdw_dis 		; ooops again

	st	drv_xfer(a2)		; get another byte back from card
	move.b	drv_read(a2),d0 	; (to send some clocks)

	move.b	d6,drv_writ(a2) 	; "start write" token
	st	drv_xfer(a2)

; now write 512 times one byte, 8 bytes a pop
	lea	drv_xfer(a2),a3
	add.w	#drv_writ,a2
	moveq	#63,d3
sendlp8
	move.b	(a1)+,(a2)		; copy byte to write port
	st	(a3)			; start transfer
	move.b	(a1)+,(a2)
	st	(a3)
	move.b	(a1)+,(a2)
	st	(a3)
	move.b	(a1)+,(a2)
	st	(a3)
	move.b	(a1)+,(a2)
	st	(a3)
	move.b	(a1)+,(a2)
	st	(a3)
	move.b	(a1)+,(a2)
	st	(a3)
	move.b	(a1)+,(a2)
	st	(a3)
	dbf	d3,sendlp8		; do it for 512 bytes
		
	move.b	d3,(a2) 		; d3.b =$ff due to dbf
	st	(a3)
	move.b	d3,(a2)
	st	(a3)			; send 2 fake CRCs
	st	(a2)			; dumy write
	sub.w	#drv_writ,a2		; point start port again

waitlp8 st	(a3)
	cmp.b	#$ff,drv_read(a2)	; still busy?
	bne.s	waitlp8 		; yes ->

	addq.l	#1,d7			; next sector to write
	dbf	d2,wrtlp8

	cmp.b	#$fc,d6			; was it multi-block?
	bne.s	hdw_ok			; ... no

	moveq	#$fd,d0			; ... yes, send Stop Tran token: 0xFD
	move.b	d0,(a2)
	st	(a3)

hdw_ok	moveq	#0,d0			; done and ok
hdw_dis clr.b	drv_cs(a2)		; disable the card
hdw_out movem.l (a7)+,sendreg
	move.b	(a7)+,q68_slug
	tst.l	d0			; necessary due to clr.b
	rts

hdw_err
	moveq	#err.mchk,d0
	bra.s	hdw_dis


; Q68 Send a command to an SDHC   1.01  W. Lenerz 2017

;+++
; This routine sends a command to an sdhc card. The command is 6 bytes long.
; On entry d0 contains the first 4 bytes and d1.w the last two.
;
;	d0 cr	.b command byte / error code
;	d1 cr	command data / return byte
;	d3    s
;	a2 c  p pointer to interface base
;	a3    s
;
;	status return 0 or ERR.MCHK (card didn't reply correctly)
;---

snd_cmd lea	drv_xfer(a2),a3
	add.w	#drv_writ,a2
	st	(a2)		; send -1 (8 clock pulses)
	st	(a3)		; now

	moveq	#$40,d3
	add.b	d0,d3
	move.b	d3,(a2) 	; send first byte
	st	(a3)

	rol.l	#8,d1
	move.b	d1,(a2) 	; send 2nd byte
	st	(a3)
	rol.l	#8,d1
	move.b	d1,(a2) 	; send 3rd byte
	st	(a3)
	rol.l	#8,d1
	move.b	d1,(a2) 	; send 4th byte
	st	(a3)
	rol.l	#8,d1
	move.b	d1,(a2) 	; send fifth byte
	st	(a3)

	st	(a2)
	st	(a3)		; CRC is $FF

	sub.w	#drv_writ,a2
	cmp.b	#12,d0		; stop read command cmd12?
	bne.s	nodum		; ... no->
	st	(a3)		; ... yes, so...
	move.b	drv_read(a2),d1 ; ... get dummy byte
nodum	move.w	#250,d3 	; *** was 150 ***
sdcmdlp st	(a3)
	move.b	drv_read(a2),d1 ; get reply, which must be <> -1 to be valid
	cmp.b	#-1,d1		; is it valid?
	bne.s	got_rply	; ... yes, done
	dbf	d3,sdcmdlp	; ... no, try again
	moveq	#err.mchk,d0	; card didn't reply in time
	rts
got_rply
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
;	a2 c  p	pointer to interface base
;	a3 c  p linkage block
;
;	status return 0 or ERR.MCHK
;---

io_rscard:
	move.b	q68_slug,-(a7)
	sf	q68_slug

	movem.l readreg,-(a7)

	st	drv_cs(a2)		; enable the card

	move.l	d6,d7			; sector to get
	moveq	#17,d6			; single sector read
	subq.l	#1,d2			; go around d2 times
	beq.s	send_cmd		; is only 1 sector
	moveq	#18,d6			: multiple sector read

; first send command17 ($51) or 18($52) to the card, to determine block to be read
; ($51, 4 bytes with the address to read from, $ff)

send_cmd
	moveq	#127,d5 		; try this 51 times, for slower cards
rd_lp1
	move.l	d7,d1			; sector nbr to read (0a0b0c0d)
	move.l	d6,d0			; command
	bsr	snd_cmd 		; send command to card

	bne	hdr_rts 		; ooops

;chk_cont
	tst.b	d1			 ; return must be 0
	beq.s	chk_sz			; ... it is
	dbf	 d5,rd_lp1		  ; ... it is not, try again
	bne	hdr_err 		; finally give up

chk_sz

cpy8	macro
	move.b	(a2),d0 		; get byte
	st	(a3)			; prepare for next read already
	move.b	d0,(a1)+
	endm

eight_bitr

readlp8 				; wait for reply from card, should be datablock start token ($fe)
	moveq	#-2,d0			; datablock start token ($fe)
	moveq	#100,d3 		; outer loop counter
delay8
	move.w	#$fff8,d1		; inner loop counter
waitlp2
	st	drv_xfer(a2)
	cmp.b	drv_read(a2),d0 	; get byte ; was it $fe ?
	beq.s	go_on8			; ... yes, got correct reply->
	dbra	d1,waitlp2		; ... no, go round again - MSWFIX
	dbra	d3,delay8		; no correct reply after inner loop done
	bra.s	hdr_err 		; if we get here, no correct reply, give up
go_on8
	lea	drv_xfer(a2),a3 	; address whither to signal readiness
	st	(a3)			; send byte please
	add.w	#drv_read,a2		; where to read byte from
	move.w	#63,d3			; read loop is unrolled 8 times
get8lp8 				; label can't be on same line as macro
	cpy8
	cpy8
	cpy8
	cpy8
	cpy8
	cpy8
	cpy8
	cpy8

	dbf	d3,get8lp8		  ; get 64 * 8 bytes

	move.b	(a2),d0
	st	(a3)
	move.b	(a2),d0 		; forget the 2 CRC bytes
	sub.w	#drv_read,a2
	dbf	d2,readlp8		; (still used if SD card not sdhc)

hdr_cpe
	cmp.b	#18,d6			; was it multi-block?
	bne.s	hdr_ok			; ... no

	moveq	#12,d0			; ... yes, send cmd12 = stop reading
	moveq	#0,d1			; no parameter
	bsr	snd_cmd 		; send command to card

hdr_ok
	moveq	#0,d0
hdr_rts
	clr.b	drv_cs(a2)
	movem.l (a7)+,readreg
	move.b	(a7)+,q68_slug

	tst.l	d0
	rts

hdr_err
	moveq	#err.mchk,d0		; signal drive wasn't found
	bra.s	hdr_rts


;+++
; Switch ROM and optionally reset
;
;      	d6    p ROM slot to switch to
;      	d5    p =0 if RESET not required
;---

io_romswitch
	moveq	#err.nimp,d0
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

t.ident	mkstr	{Q68}


	end
