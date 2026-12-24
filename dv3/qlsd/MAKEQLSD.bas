1 DEV_USE 8,dos3_
2 :
100 DATA "Permamently delete build files on drive "
110 DATA "Build files will be gone for good on drive "
120 DATA "Begin permament delete on drive "
130 DATA ""
140 :
150 DATA "_lib","_rel","_map"
160 DATA ""
170 :
180 CH%=8
190 :
200 DEFine PROCedure CLEANUPF(M$,F$)
210  LOCal N$,N%,floop,Q$
220  N$=M$&F$:N%=LEN(N$)
230  RESTORE 150
240  REPeat floop
250   READ Q$: IF Q$="" THEN EXIT floop
260   IF N$(N%-3 TO N%)=Q$ THEN
270    PRINT N$:DELETE N$
280   END IF
290  END REPeat floop
300 END DEFine
310 :
320 DEFine PROCedure CLEANUPD(M$,D$)
330  LOCal MyCH%,L$,dloop,L%
340  MyCH%=CH%:CH%=CH%+1
350  OPEN_NEW#MyCH%;"ram1_D"&MyCH%
360  DIR#MyCH%;M$&D$
370  CLOSE#MyCH%
380  OPEN#MyCH%;"ram1_D"&MyCH%
390  INPUT#MyCH%;L$:REMark media name
400  INPUT#MyCH%;L$:REMark sectors
410  REPeat dloop
420   IF EOF(#MyCH%) THEN EXIT dloop
430   INPUT#MyCH%;L$
440   L%=LEN(L$)
450   IF L%>3 THEN
460    IF L$(L%-2 TO L%)=" ->" THEN
470     L$=L$(1 TO L%-3)
475     IF L$<>D$ THEN
480      CLEANUPD M$,L$
485     END IF
490    ELSE
500     CLEANUPF M$,L$
510    END IF
520   ELSE
530    CLEANUPF M$,L$
540   END IF
550  END REPeat dloop
560  CLOSE#MyCH%
570  DELETE "ram1_D"&MyCH%
580  CH%=MyCH%
590 END DEFine
600 :
610 DEFine PROCedure CLEANUPM(M$)
620  LOCal loop,Q$,K$
630  CLS:CLS#0:RESTORE 100
640  REPeat loop
650   READ Q$: IF Q$="" THEN EXIT loop
660   PRINT#0;Q$;M$;" (Y/N)? ";:K$=INKEY$(-1):PRINT#0;K$
670  IF K$<>"Y" AND K$<>"y" THEN EXIT loop
680  END REPeat loop
690  IF K$="Y" OR K$="y" THEN
700   PRINT "Cleaning up files on ";M$;"..."
710   CLEANUPD M$,""
720  END IF
730 END DEFine
735 :
741 EW dev3_qmake;"\C dev8_dv3_qlsd_rom \B \K1"
742 EW dev3_qmake;"\C dev8_dv3_qlsd_respr \B \K1"
743 EW dev3_qmake;"\C dev8_dv3_qlsd_resprWQ \B \K1"
751 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_std_r \B \K1"
752 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_std_b \B \K1"
753 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_std_wq \B \K1"
755 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_q68_r \B \K1"
756 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_q68_b \B \K1"
757 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_q68_wq \B \K1"
760 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_a4k_r \B \K1"
762 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_a4k_b \B \K1"
764 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_a4k_wq \B \K1"
770 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_a1k_r \B \K1"
772 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_a1k_b \B \K1"
774 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_a1k_wq \B \K1"
780 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_q40_r \B \K1"
782 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_q40_b \B \K1"
784 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_q40_wq \B \K1"
790 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_qub_r \B \K1"
792 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_qub_b \B \K1"
794 EW dev3_qmake;"\C dev8_dv3_qlsd_hw_qub_wq \B \K1"
800 CLEANUPM "dev8_"
805 STOP
