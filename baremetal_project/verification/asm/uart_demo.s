; uart_demo.s - Section 4 board test: SAGA-16 talks to the laptop over USB.
; 1. Prints a banner and waits for any key.
; 2. Runs four small demos and prints their results.
; 3. Echo mode: every key you type is sent back, and its code is shown on the LEDs.

        LEA   R1, BANNER
        SYS   PUTS
        SYS   GETC              ; wait for any key

; ---- demo 1: count 1 to 10 on one line ----
        LEA   R1, T_COUNT
        SYS   PUTS
        ADD   R2, R0, #1        ; counter
        ADD   R3, R0, #10       ; limit
CLOOP:  MOV   R1, R2
        CALL  PRNUM             ; print number and a space
        ADD   R2, R2, #1
        CMP   R2, R3
        BRNZ  CLOOP             ; while counter <= limit
        CALL  NEWLINE

; ---- demo 2: first 12 Fibonacci numbers ----
        LEA   R1, T_FIB
        SYS   PUTS
        ADD   R2, R0, #1        ; a
        ADD   R3, R0, #1        ; b
        ADD   R4, R0, #12       ; how many
FLOOP:  MOV   R1, R2
        CALL  PRNUM
        ADD   R6, R2, R3        ; next = a + b
        MOV   R2, R3
        MOV   R3, R6
        SUB   R4, R4, #1
        BRP   FLOOP
        CALL  NEWLINE

; ---- demo 3: signed numbers ----
        LEA   R1, T_SIGN
        SYS   PUTS
        LEA   R7, NUMS
        LD    R1, [R7 + #0]     ; -1234
        CALL  PRNUM
        LD    R1, [R7 + #1]     ; 32767
        CALL  PRNUM
        LD    R1, [R7 + #2]     ; -32768
        CALL  PRNUM
        CALL  NEWLINE

; ---- demo 4: hardware multiply ----
        LEA   R1, T_MUL
        SYS   PUTS
        LD    R2, [R7 + #3]     ; 123
        LD    R3, [R7 + #4]     ; 45
        MOV   R1, R2
        CALL  PRNUM
        LEA   R1, T_X
        SYS   PUTS
        MOV   R1, R3
        CALL  PRNUM
        LEA   R1, T_EQ
        SYS   PUTS
        MUL   R1, R2, R3        ; 123 x 45 = 5535
        SYS   PRINT_INT
        CALL  NEWLINE

; ---- echo mode ----
        LEA   R1, T_ECHO
        SYS   PUTS
        ADD   R6, R0, #-1
        SHL   R6, R6, #8        ; R6 = 0xFF00, the LED register
        ADD   R5, R0, #13       ; R5 = 13, the Enter key (carriage return)
ECHO:   SYS   GETC              ; wait for a key -> R1
        ST    [R6 + #0], R1     ; show its code on the LEDs (low 6 bits)
        SYS   PUTC              ; send it back
        CMP   R1, R5
        BRNP  ECHO              ; not Enter: next key
        ADD   R1, R0, #10       ; Enter: also send a line feed
        SYS   PUTC
        BRNZP ECHO

; ---- subroutines ----
PRNUM:  SYS   PRINT_INT         ; print R1, then a space
        ADD   R1, R0, #8
        SHL   R1, R1, #2        ; R1 = 32 = ' '
        SYS   PUTC
        RET

NEWLINE: ADD  R1, R0, #13       ; carriage return
        SYS   PUTC
        ADD   R1, R0, #10       ; line feed
        SYS   PUTC
        RET

; ---- data ----
NUMS:   .word -1234, 32767, -32768, 123, 45
BANNER: .string "\r\n==== SAGA-16 is alive on the Tang Primer 20K ====\r\nPress any key to run the demos...\r\n"
T_COUNT: .string "\r\nCounting:   "
T_FIB:  .string "Fibonacci:  "
T_SIGN: .string "Signed:     "
T_MUL:  .string "Multiply:   "
T_X:    .string "x "
T_EQ:   .string "= "
T_ECHO: .string "\r\nEcho mode: type anything. Each key comes back and its code shows on the LEDs.\r\n"
