; gfx_test.s - checks the XGFX graphics instructions and memory-mapped I/O
; Expected output (one number per line):  15  4  0  1  -7568  28984
; Expected screen (run with --fb gfx.bmp): blue background, white diagonal
; line from top-left, red tiles on every other square of the top row,
; one green tile in the middle drawn by plain ST instructions.

        ADD   R1, R0, #1        ; colour 1 = blue
        CLS   R1                ; whole screen blue

; ---- white diagonal: PLOT (i, i) for i = 0..119 ----
        ADD   R2, R0, #0        ; i = 0
        ADD   R3, R0, #15       ; colour 15 = white
        ADD   R4, R0, #15
        SHL   R4, R4, #3        ; R4 = 120
DIAG:   PLOT  R2, R2, R3
        ADD   R2, R2, #1
        CMP   R2, R4
        BRN   DIAG              ; while i < 120

; ---- red tiles on the top row: TILE (tx, 0) for tx = 0, 2, 4 .. 38 ----
        ADD   R2, R0, #0        ; tx = 0
        ADD   R5, R0, #4        ; colour 4 = red
        ADD   R4, R0, #5
        SHL   R4, R4, #3        ; R4 = 40
TOP:    TILE  R2, R0, R5
        ADD   R2, R2, #2
        CMP   R2, R4
        BRN   TOP

; ---- read pixels back with PEEK ----
        ADD   R2, R0, #10
        PEEK  R1, R2, R2        ; (10,10) is on the diagonal -> 15
        CALL  PRINTLN
        ADD   R2, R0, #0
        PEEK  R1, R2, R0        ; (0,0) is in a red tile -> 4
        CALL  PRINTLN

; ---- software path: draw tile (20,15) green with plain ST ----
; framebuffer word = 0x8000 + y*40 + x/4 ; tile (20,15) = pixels x 80..83, y 60..63
        ADD   R6, R0, #1
        SHL   R6, R6, #15       ; R6 = 0x8000 (framebuffer base)
        ADD   R7, R0, #15
        SHL   R7, R7, #2        ; R7 = 60 (first row y)
        ADD   R2, R0, #5
        SHL   R2, R2, #3        ; R2 = 40 (words per row)
        MUL   R7, R7, R2        ; R7 = 60 * 40 = 2400
        ADD   R7, R7, R6        ; + base
        ADD   R7, R7, #10
        ADD   R7, R7, #10       ; + x/4 = 20  -> R7 = 0x8000 + 2420
        ADD   R5, R0, #2        ; colour 2 = green ...
        ADD   R3, R0, #0
        ADD   R3, R3, R5
        SHL   R3, R3, #4
        ADD   R3, R3, R5
        SHL   R3, R3, #4
        ADD   R3, R3, R5
        SHL   R3, R3, #4
        ADD   R3, R3, R5        ; ... repeated in 4 nibbles = 0x2222
        ST    [R7 + #0], R3     ; row 60
        ADD   R7, R7, R2
        ST    [R7 + #0], R3     ; row 61
        ADD   R7, R7, R2
        ST    [R7 + #0], R3     ; row 62
        ADD   R7, R7, R2
        ST    [R7 + #0], R3     ; row 63
        ADD   R2, R0, #10
        SHL   R2, R2, #3        ; x = 80
        ADD   R3, R0, #15
        SHL   R3, R3, #2        ; y = 60
        PEEK  R1, R2, R3        ; PEEK sees what ST wrote -> 2
        ADD   R1, R1, #-2       ; print 0 if it was 2
        CALL  PRINTLN

; ---- memory-mapped I/O: LEDs and frame counter ----
        ADD   R6, R0, #-1
        SHL   R6, R6, #8        ; R6 = 0xFF00 (I/O base)
        VSYNC                   ; frame counter 0 -> 1
        LD    R1, [R6 + #3]     ; IO_FRAME
        CALL  PRINTLN           ; -> 1
        ADD   R2, R0, #5
        ST    [R6 + #0], R2     ; LEDs = 000101 (LED0 and LED2 on)

; ---- RAND: first two values of the LFSR ----
        RAND  R1
        CALL  PRINTLN           ; -> -7568 (0xE270)
        RAND  R1
        CALL  PRINTLN           ; -> 28984 (0x7138)
        HALT

; ---- subroutine: print R1 then a newline ----
PRINTLN: SYS  PRINT_INT
        ADD   R1, R0, #10
        SYS   PUTC
        RET
