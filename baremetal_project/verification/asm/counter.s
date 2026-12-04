; counter.s - Demo 1: print 1 to 10
; Must assemble to exactly the words of PROG_COUNTER in saga16_sim.c
        ADD   R2, R0, #1        ; counter = 1
        ADD   R3, R0, #10       ; limit   = 10
        ADD   R4, R0, #1        ; step    = 1
LOOP:   CMP   R2, R3            ; flags = counter - limit
        BRP   EXIT              ; counter > limit -> done
        MOV   R1, R2            ; PRINT_INT prints R1
        SYS   PRINT_INT
        ADD   R1, R0, #10       ; '\n'
        SYS   PUTC
        ADD   R2, R2, R4        ; counter += step
        BRNZP LOOP
EXIT:   HALT
