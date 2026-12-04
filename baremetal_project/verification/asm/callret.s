; callret.s - CALL / RET, PUSH / POP and the MUL extension
; Expected output: 42
        ADD   R2, R0, #6
        ADD   R3, R0, #7
        CALL  MULT              ; pushes the return address
        MOV   R1, R6
        SYS   PRINT_INT
        ADD   R1, R0, #10
        SYS   PUTC
        HALT

MULT:   PUSH  R2                ; callee saves R2
        MUL   R6, R2, R3        ; R6 = 6 * 7
        POP   R2
        RET
