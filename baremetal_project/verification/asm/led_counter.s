; led_counter.s - first program for the real board.
; Shows a binary count 0..63 on the 6 LEDs, about 4 counts per second.
        ADD   R6, R0, #-1
        SHL   R6, R6, #8        ; R6 = 0xFF00, the LED register
        ADD   R2, R0, #0        ; R2 = count
LOOP:   ST    [R6 + #0], R2     ; LEDs = count
        ADD   R4, R0, #1
        SHL   R4, R4, #5        ; R4 = 32 outer delay loops
OUTER:  ADD   R3, R0, #-1
        SHR   R3, R3, #1        ; R3 = 0x7FFF inner delay loops
INNER:  SUB   R3, R3, #1
        BRP   INNER
        SUB   R4, R4, #1
        BRP   OUTER
        ADD   R2, R2, #1        ; count + 1 (the LED register keeps the low 6 bits)
        BRNZP LOOP
