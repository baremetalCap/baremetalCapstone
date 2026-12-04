; nulldrf.s - NULL_ADJACENT_DEREF (non-fatal): two warnings, then a newline
        ADD   R2, R0, #7
        ADD   R1, R0, #2        ; R1 = 0x0002 (inside the null zone)
        ST    [R1 + #0], R2     ; blocked + flagged
        LD    R3, [R1 + #0]     ; flagged again
        ADD   R1, R0, #10
        SYS   PUTC
        HALT
