; badjump.s - INVALID_JUMP (non-fatal): jumps to 0x0000 once.
; Words 0x0000-0x0003 are 0 (= ADD R0,R0,R0, harmless), so the CPU
; runs 4 flagged instructions, falls into 0x0004 and starts again.
; On the second pass it halts. Expected: 4 anomalies, R2 = 2.
        ADD   R2, R2, #1        ; pass counter
        ADD   R3, R0, #2
        CMP   R2, R3
        BRZ   DONE              ; second pass -> stop
        JMP   R0                ; R0 = 0 -> null zone
DONE:   HALT
