; QLSD physical i/o - Tony Tebby 1999, W. Lenerz & Marcel Kilgus 2016-2018
;
; 2018-05-??  1.01  Implemented multiblock write (MK)
; 2018-06-??  1.01  Added multiblock read (MK)
; 2026-06-05  1.03  new. Collected all QLSD specific physical io routines together (MS)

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

	lea	if_base+spi_read,a5	 ; address of QLSD read register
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
	move.w	#SPI_SELECT0,d3
	add.w	d5,d3
	move.l	#IF_BASE,a2		; point to card physical addresses

; set interface to a known state
	tst.b	IF_RESET(a2)		; reset the IF
	tst.b	IF_ENABLE(a2)		; enable it
	tst.b	SPI_SELECT0(a2) 	; deselect all
	tst.b	SPI_XFER_OFF(a2)	; use bitbang protocol

	move.w	sr,d0
	trap	#0
	move.w	d0,-(a7)

; now put I/F into SPI mode	       ; pretend to send many bytes, toggles clock
	moveq	#10,d2
inilp1	moveq	#-1,d0
	bsr	sendbyte
	dbf	d2,inilp1

	tst.b	(a2,d3.w)		; select the card

; send cmd0 101 times or until correct response
	moveq	#100,d2 		; nbr of loop iterations +1
inilp2	move.l	#$40000000,d0
	move.w	#$95,d1
	bsr	snd_cmd 		; send command 0 - put to idle
	bne.s	lp2dbf			; command sending went wrong ->
	subq.b	#1,d1			; sent OK, but correct response?
	beq.s	reply1			; ... yes ->
lp2dbf	dbf	d2,inilp2		; ... no, try again
	bra	ini_err 		; if we get here, no correct answer from card

; here I got a valid reply , so cmd0 was successful
; now try to send command8
reply1
	move.l	#$48000001,d0		; prepare cmd8
	move.w	#$aa87,d1
	bsr	snd_cmd 		; send command 8, return 1 + 4 more bytes
	bne	ini_err 		; ooos
	cmp.b	#1,d1			; correct response?
	bne	ini_err 		; no
	bsr	readbyte		; 2
	bsr	readbyte		; 3
	bsr	readbyte		; 4
	move.b	d0,d2			; keep 4th response byte
	bsr	readbyte		; 5
	cmp.b	#1,d2			; 4th response byte must be 1
	bne.s	ini_err 		; but it isn't
	cmp.b	#$aa,d0 		; 5th response byte must be $aa
	bne.s	ini_err 		; but is isn't

; here I got a correct reply from command8, now do command58
	move.l	#$7a000000,d0
	move.w	#$87,d1

	bsr	snd_cmd 		; send command 58, 1 + 4 more bytes
	bne.s	ini_err 		; oops on send command

	bsr.s	readbyte		; 2
	bsr.s	readbyte		; 3
	bsr.s	readbyte		; 4
	bsr.s	readbyte		; 5

; now do cmd55 followed by acmd41
	move.w	#$9fff,d2		; should be enough on a slow machine

inilp3	move.l	#$77000000,d0		; send command55 (special command to follow)
	move.w	#$87,d1
	bsr.s	snd_cmd
	bne.s	ini_err 		; pb on send command
	move.l	#$69400000,d0		; send acmd41 (sd_send_op_cond)
	move.w	#$87,d1
	bsr.s	snd_cmd 		; reply will be 0 if success
	bne.s	ini_err
	tst.b	d1			; check for correct reply from card
	beq.s	reply2			; got correct reply
	dbf	d2,inilp3		; didn't, so try again
	bra.s	ini_err 		; if we get here, reply never was 0
reply2
	move.l	#$7a000000,d0		; send command58 -read ocr
	move.w	#$87,d1
	bsr.s	snd_cmd 		;
	bne.s	ini_err
	bsr.s	readbyte		; 1 get 4 more response bytes
	move.b	d0,d2			; keep response 1
	bsr.s	readbyte		; 2
	bsr.s	readbyte		; 3
	bsr.s	readbyte		; 4
	andi.b	#$40,d2 		; is this an SDHC card?
	beq.s	ini_err 		; no! -->
	tst.b	SPI_XFER_FAST(a2)	; yes, all good, set fast commo mode
	moveq	#0,d0
ini_out move.w	(a7)+,sr
	tst.b	SPI_SELECT0(a2) 	; deselect all
	tst.l	d0
	rts
		
ini_err moveq	#err.mchk,d0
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
	tst.b	SPI_SET_MOSI(a2)	; output high
	moveq	#7,d1			; dbf for 8 bits
	moveq	#0,d0			; d0 will contain result

rblp	tst.b	SPI_CLR_SCLK(a2)	; set clock low
	nop				; wait
	tst.b	SPI_READ(a2)		; got a bit  ?
	beq.s	nextbit 		; no
	bset	d1,d0			; ... yes, show it
nextbit
	tst.b	SPI_SET_SCLK(a2)	; set clock high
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
;---
; I could loop this, but it's just a few bytes anyway

snd_cmd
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
	bne.s	got_rply		; ...  no, so we're done ok
	dbf	d3,waitlp		; ...  yes, command not finished yet
	moveq	#err.mchk,d0		; if we get here, card didn't reply in time
	rts
got_rply
	move.b	d0,d1			; return byte
	moveq	#0,d0			; all OK
	rts


;+++++++++++++++++++++++
; This routine sends a byte to an sdhc card through bit-banging.
; A byte is sent bit by bit, the MSb comes first.
;
;      d0 c  p byte to send
;      d1    s
;      a2 c  p	pointer to interface base
;
;      no error return
;+++++++++++++++++++++++
sendbyte
	moveq	#7,d1			; dbf for 8 bits
sb_lp
	btst	d1,d0			; is this bit set?
	beq.s	not_set 		; ... no

bit_set tst.b	SPI_SET_MOSI(a2)	; output high
	bra.s	common
not_set tst.b	SPI_CLR_MOSI(a2)	; output low
common	tst.b	SPI_CLR_SCLK(a2)	; clock low
	nop				; wait
	tst.b	SPI_SET_SCLK(a2)	; clock high
	dbf	d1,sb_lp		; do for all bits
	rts





;+++
; Select card hardware
;
;	d0  r	error code
;	d3 c  p	delay loop value
;	d7 c	card number 1..3
;	a2  r	pointer to interface base
;	a4  r	pointer to spi_xfer
;
;	status return 0, ERR.MCHK or ERR.FDIU
;---

io_selcard:
	move.l	#if_base,a2
	move.l	#spi_xfer,a4
	tst.b	spi_select0(a2,d7.w)	; select the card
	tst.b	spi_bg_read(a4) 	; dummy clock to force DO enabled
	bra.s	card_wait_ready

;+++
; Select card
;
;	a2 c  p pointer to interface base
;	a3 c  p pointer to DDB
;	a4 c	pointer to spi_xfer
;---
io_deselcard
	tst.b	spi_select0(a2) 	; disable the card
	tst.b	spi_bg_read(a4) 	; dummy clock to force DO into high-Z
	tst.l	d0			; make error ccr active again
	rts

;+++
; Wait for card to become ready
;
;	d0  r	error code
;	d3    s
;	a2 c  p pointer to interface base
;	a3 c  p pointer to DDB
;	a4 c	pointer to spi_xfer
;---
card_wait_ready
	moveq	#$ff,d0 		; wait for $ff
card_wait_generic
	move.l	hdl_1sec(a3),d3 	; one second should be plenty
wait_loop
	tst.b	spi_bg_read(a4) 	; prep for transfer
	cmp.b	spi_read(a2),d0 	; get byte, check for $ff or $fe
	beq.s	wait_ok 		; card is ok
	subq.l	#2,d3			; we've got two h/w accesses...
	bgt.s	wait_loop		; ... wait some more
	moveq	#err.mchk,d0		; card has problems
	rts
wait_ok
	moveq	#0,d0
	rts

;+++
; Wait for data to become ready
;
;	d0  r	error code
;	d3    s
;	a2 c  p pointer to interface base
;	a3 c  p pointer to DDB
;	a4 c	pointer to spi_xfer
;---
card_wait_reply
	moveq	#$fe,d0
	bra.s	card_wait_generic



;+++
; This routine sends a command to an sdhc card.
; On entry d0.b contains the command to issue, d1.l the 4 command bytes
;
;	d0 cr	command byte / error code
;	d1 cr	4 bytes arguments for command / return byte
;	d3    s
;	a2 c  p pointer to interface base
;	a3 c  p pointer to DDB
;	a4 c	pointer to spi_xfer
;
;	status return 0 or ERR.MCHK (card didn't reply correctly)
;---
snd_cmda4
	tst.b	spi_bg_read(a4) ; send some pulses

	moveq	#$40,d3 	; our commands have bit 6 set and 7 cleared
	or.b	d0,d3		; command byte
	tst.b	(a4,d3.w)	; send first byte

	rol.l	#8,d1
	move.b	d1,d3
	tst.b	(a4,d3.w)	; send 2nd byte
	rol.l	#8,d1
	move.b	d1,d3
	tst.b	(a4,d3.w)	; send 3rd byte
	rol.l	#8,d1
	move.b	d1,d3
	tst.b	(a4,d3.w)	; send 4th byte
	rol.l	#8,d1
	move.b	d1,d3
	tst.b	(a4,d3.w)	; send 5th byte

	move.b	#spi_bg_read,d3
	tst.b	(a4,d3.w)	; send 6th & last byte (CRC is always $FF)

	cmp.b	#12,d0		; stop cmd12?
	bne.s	wait_answer	; ... no
	tst.b	(a4,d3.w)	; ... yes, skip stuff byte

wait_answer
	move.l	hdl_1sec(a3),d0 ; 1 second timer
sdcmdlp tst.b	(a4,d3.w)
	move.b	spi_read(a2),d1 ; get reply, which must be <> -1 to be valid
	cmp.b	#$ff,d1 	; is it valid?
	bne.s	gotreply	; ...yes, done
	subq.l	#4,d0		; We have two h/w read and maybe 1s is too long
	bgt.s	sdcmdlp 	; ...no, try again
	moveq	#err.mchk,d0	; card didn't reply in time
	rts
gotreply
	moveq	#0,d0
	rts

;+++
; write sectors to a SD card - select drive before calling
;
;	d0  r	error code
;	d2 c  p number of sectors (at least 1!)
;	d3 c  p delay loop value
;	d6 c  p	sector number
;	a1 c  p address to read from
;	a3 c  p linkage block
;
;	status return 0 or ERR.MCHK
;---

io_wscard:
	movem.l	d2/d3/d4/d5/d6/a4,-(a7)

	moveq	#24,d0			; cmd24 = write single block
	move.w	#$fe,d7 		; start token for single block
	subq.w	#1,d2			; prepare for dbf
	beq.s	hdw_send_command	; ...only single block
	moveq	#25,d0			; cmd25 = write multiple blocks
	move.w	#$fc,d7 		; start token for multi-block

; first send command24 or 25 to the card
hdw_send_command
	move.l	d6,d1			; block to write
	bsr	snd_cmda4 		; send command now
	bne.s	hdw_rts 		; ooops
	tst.b	d1			; return needs to be 0
	bne.s	hdw_err 		; ooops again

write_loop
	bsr	card_wait_ready
	bne.s	hdw_rts
	tst.b	(a4,d7.w)		; send start block write token

; now write 512 times one byte
	move.w	#511,d4 		; for 512 bytes
	clr.l	d1
sendlp	move.b	(a1)+,d1
	tst.b	(a4,d1.w)
	dbf	d4,sendlp		; do it for 512 bytes
		
	tst.b	$ff(a4) 		;
	tst.b	$ff(a4) 		; send 2 dummy crcs
	dbf	d2,write_loop

	bsr	card_wait_ready
	bne.s	hdw_rts

	cmp.b	#$fc,d7 		; was it multi-block?
	bne.s	hwd_ok			; ...no

	tst.b	$fd(a4) 		; terminate multi-write token
hwd_ok
	moveq	#0,d0			; done and ok
hdw_rts
	movem.l	(a7)+,d2/d3/d4/d5/d6/a4
	rts

hdw_err
	moveq	#err.mchk,d0		; signal drive wasn't found
	bra.s	hdw_rts


;+++
; read sectors from a SD card - select drive before calling
;
;	d0  r	error code
;	d2 c  p number of sectors (at least 1!)
;	d3 c  p delay loop value
;	d6 c  p	sector number
;	a1 c  p address to write to
;	a3 c  p linkage block
;
;	status return 0 or ERR.MCHK
;---

io_rscard:
	movem.l	d2/d3/d4/d5/d6/a4,-(a7)

	moveq	#17,d7			; cmd17 = read single block
	subq.l	#1,d2			; go around d2 times
	beq.s	hdr_send_command
	moveq	#18,d7			; cmd18 = read multiple blocks

; first send command17 or 18 to the card
hdr_send_command
	move.b	d7,d0			; cmd17 or cmd18
	move.l	d6,d1			; sector nbr to read
	bsr	snd_cmda4 		; send command to card
	bne.s	hdr_rts 		; ooops
	tst.b	d1			; return must be 0
	bne.s	hdr_err 		; ooops again

read_loop
	bsr	card_wait_reply 	; wait for reply from card
	bne.s	hdr_rts 		; timeout

; got a correct answer back from card, it's ready for transfer
; now read 512 times one byte
	move.w	#511,d4 		; read 512 bytes
get_loop
	tst.b	spi_bg_read(a4) 	; transfer byte
	move.b	spi_read(a2),d1 	; get byte
	move.b	d1,(a1)+
	dbf	d4,get_loop

; get rid of the 2 crcs sent
	tst.b	spi_bg_read(a4)
	tst.b	spi_bg_read(a4)
	dbf	d2,read_loop

	cmp.b	#18,d7			; was it multi-block?
	bne.s	hdr_ok			; ... no

	moveq	#12,d0			; ... yes, send cmd12 = stop reading
	moveq	#0,d1			; no parameter
	bsr	snd_cmda4 		; send command to card

hdr_ok	moveq	#0,d0
hdr_rts
	movem.l	(a7)+,d2/d3/d4/d5/d6/a4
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

romswapreg reg	d7/a1-a2

io_romswitch
	movem.l romswapreg,-(sp)

	bsr.s	io_identstr
	bne.s	romswitchx

	lea	if_base,a1
	lea	spi_xfer,a2

	move.w	sr,d7
	trap	#0			; go to supervisor mode to fiddle
	ori.w	#$0700,sr		; inhibit interrupts, too!

	tst.b	if_enable(a1)

; Push code to stack to ensure it's not executed from ROM space as that would
; destroy the needed access order

	move.w	#$4e75,-(a7)		; rts
	move.l	#$4a326000,-(a7)	; tst.b (a2,d6.w)
	move.l	#$4a2a0055,-(a7)	; tst.b $55(a2)
	move.l	#$4a290018,-(a7)	; tst.b if_rom_select(a1)
	jsr	(a7)
	adda.w	#14,a7			; remove code from stack

	tst.w	d5
	beq.s	romswitchdone

	reset				; Do hard reset

romswitchdone
	move.w	d7,sr
	moveq	#0,d0

romswitchx
	movem.l (sp)+,romswapreg
	rts

;+++
; Return hardware identity string
;
;       a1  r	pointer to hardware version string
;	d0	0 if multiple ROMs are supported 
;---
identreg reg	d0-d1/d6

io_identstr
	movem.l identreg,-(sp)

	lea	if_base,a1
	move.b	if_enable(a1),d1	; Reference ROM byte
	move.b	if_version(a1),d6	; Read hardware version register
	moveq	#if.ver_mask+if.io_mode,d0
	cmp.b	d6,d1			; v1 has ROM at if_version...
	bne.s	ver_lookup		; ... so it should match if_enable
	move.w	d0,d6			; did match, we use the mask as ID
ver_lookup
	and.w	d0,d6
	lea	t.table(pc),a1
ver_loop
	move.w	(a1)+,d1
	tst.b	d1
	beq.s	ver_from_table
	cmp.b	d1,d6
	bne.s	ver_loop

ver_from_table
	lsr.w	#8,d1
	lea	-2(a1,d1.w),a1

	moveq	#if.ver_v3_rom,d0
	sub.b	d6,d0			; Zero if ROM version of QLSD
	beq.s	ver_exit

	moveq	#err.nimp,d0

ver_exit
	movem.l (sp)+,identreg
	rts

;+++
; Hardware version strings
;---

t.table dc.b	t.v1-*,if.ver_mask+if.io_mode
	dc.b	t.v2sp-*,if.ver_v2+if.io_mode
	dc.b	t.v2sw-*,if.ver_v2
	dc.b	t.v3rom-*,if.ver_v3_rom
	dc.b	t.un-*,0

t.v1	mkstr	{QLSDv1}
t.v2sw	mkstr	{QLSDv2 (Sw)}
t.v2sp	mkstr	{QLSDv2 (SPI)}
t.v3rom mkstr	{QLSDv3 (ROM)}
t.un	mkstr	{unknown}

	end
