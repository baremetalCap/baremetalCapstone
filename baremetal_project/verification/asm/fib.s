; fib.s - Demo 2: first 8 Fibonacci numbers
; Must assemble to exactly the words of PROG_FIBONACCI in saga16_sim.c
        ADD   R2, R0, #1        ; a = 1
        ADD   R3, R0, #1        ; b = 1
        ADD   R4, R0, #8        ; terms left
LOOP:   MOV   R1, R2
        SYS   PRINT_INT
        ADD   R1, R0, #10       ; '\n'
        SYS   PUTC
        ADD   R6, R2, R3        ; next = a + b
        MOV   R2, R3
        MOV   R3, R6
        SUB   R4, R4, #1
        BRP   LOOP
        HALT
