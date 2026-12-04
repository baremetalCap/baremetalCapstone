; ============================================================================
;  os.s - SAGA-16 OS 1.1 (Section 10)
;
;  The program the board starts at power-on. It shows a boot screen on the
;  HDMI monitor, then a menu of programs. You choose with the laptop keyboard
;  (through the dashboard) or with the buttons S1 (up) S2 (down) S3 (open).
;  S0 restarts the CPU, which brings you back here.
;
;  The screen has two layers:
;    graphics  160 x 120 pixels, 16 colours, at 0x8000 (PLOT, TILE, CLS ...)
;    text      80 x 25 characters on top, at 0xA000; each word is
;              character | letter colour << 8 | background colour << 12,
;              background 0 = see-through (the graphics show behind).
;
;  SYSTEM CALLS - any program can use them with   ADD R7, R0, #n   CALL R7
;    6  CHAR    character R1 at column R2 (0-79), row R3 (0-24), colour R4
;               (low 4 bits = letter colour, next 4 bits = background, 0 = see-through)
;    7  TEXT    the string at R1, same way; returns R2 = next column
;    8  NUM     the number R1 (0-32767), same way; returns R2 = next column
;    9  KEY     R1 = the next key (0 = none). Buttons: S1 = 'W', S2 = 'S', S3 = Enter
;   10  WAITKEY like KEY, but waits for a key
;   11  RANDOM  R1 = a random number from 0 to R1-1
;   12  TIME    R1 = minutes, R2 = seconds since the board started
;   13  CLRTEXT clear the whole text layer (all see-through)
;  System calls keep R5 and R6 (CHAR keeps R1-R6); R7 is always changed.
; ============================================================================

; ---- fixed addresses ----
        LD    R7, [R0 + #14]      ; 0x0004  start: jump to BOOT
        JMP   R7                  ; 0x0005
        BR    SC_CHAR             ; 0x0006  system call 6
        BR    SC_TEXT             ; 0x0007  7
        BR    SC_NUM              ; 0x0008  8
        BR    SC_KEY              ; 0x0009  9
        BR    SC_WAITKEY          ; 0x000A  10
        BR    SC_RANDOM           ; 0x000B  11
        BR    SC_TIME             ; 0x000C  12
        BR    SC_CLRTEXT          ; 0x000D  13
        .word BOOT                ; 0x000E  where the OS starts
        .word DRAWLIST            ; 0x000F  draws a list of texts (used by the programs)
        .word FONT                ; 0x0010  small 3 x 5 font, for big letters made of squares
        .word BV                  ; 0x0011  SAGA BASIC: its variables
        .word BK                  ; 0x0012  SAGA BASIC: addresses of tables and messages
        .word BC                  ; 0x0013  SAGA BASIC: characters it looks for
        .word BX                  ; 0x0014  SAGA BASIC: more constants
        .word BVEC                ; 0x0015  SAGA BASIC: addresses of routines called from far away

; =============================================================================
;  SYSTEM CALLS
; =============================================================================

; 6 CHAR: one word into the text memory. Keeps R1-R6.
SC_CHAR: PUSH R1
        PUSH  R3
        PUSH  R5
        LEA   R7, OSK
        LD    R5, [R7 + #1]       ; 80 columns
        CMP   R2, R5
        BRZP  CHX                 ; off the screen: nothing
        ADD   R5, R0, #12
        ADD   R5, R5, #13         ; 25 rows
        CMP   R3, R5
        BRZP  CHX
        LD    R5, [R7 + #1]
        MUL   R3, R3, R5          ; row * 80
        ADD   R3, R3, R2
        LD    R5, [R7 + #0]       ; 0xA000
        ADD   R3, R3, R5          ; address of the cell
        LD    R5, [R7 + #3]       ; 0x00FF
        AND   R1, R1, R5
        SHL   R5, R4, #8          ; colours in the top byte
        OR    R1, R1, R5
        ST    [R3 + #0], R1
CHX:    POP   R5
        POP   R3
        POP   R1
        RET

; 7 TEXT: R1 = string, R2 = column, R3 = row, R4 = colour. Returns R2 = next column.
SC_TEXT: PUSH R1
        PUSH  R5
        MOV   R5, R1
TX1:    LD    R1, [R5 + #0]
        BRZ   TX2                 ; 0 = end of the string
        CALL  SC_CHAR
        ADD   R2, R2, #1
        ADD   R5, R5, #1
        BR    TX1
TX2:    POP   R5
        POP   R1
        RET

; 8 NUM: R1 = number 0..32767, R2 = column, R3 = row, R4 = colour. Returns R2.
SC_NUM: PUSH  R1
        PUSH  R5
        PUSH  R6
        MOV   R5, R1
        LEA   R6, POW10
NM1:    LD    R7, [R6 + #0]       ; skip leading zeros
        ADD   R1, R7, #-1
        BRZ   NM2                 ; the last digit is always drawn
        CMP   R5, R7
        BRZP  NM2
        ADD   R6, R6, #1
        BR    NM1
NM2:    LD    R7, [R6 + #0]
        BRZ   NM5
        ADD   R1, R0, #0          ; this digit
NM3:    CMP   R5, R7
        BRN   NM4
        SUB   R5, R5, R7
        ADD   R1, R1, #1
        BR    NM3
NM4:    ADD   R1, R1, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #3          ; + '0'
        CALL  SC_CHAR
        ADD   R2, R2, #1
        ADD   R6, R6, #1
        BR    NM2
NM5:    POP   R6
        POP   R5
        POP   R1
        RET

; 9 KEY: R1 = next key or 0. Keeps R2-R6.
SC_KEY: PUSH  R2
        ADD   R7, R0, #-1
        SHL   R7, R7, #8          ; 0xFF00
        LD    R1, [R7 + #2]       ; KEY register: bit 15 = a key is waiting
        BRZP  KY2
        LEA   R2, OSK
        LD    R2, [R2 + #3]       ; 0x00FF
        AND   R1, R1, R2
        POP   R2
        RET
KY2:    LD    R1, [R7 + #1]       ; buttons now (bit 0 = S1, 1 = S2, 2 = S3)
        LEA   R7, BTNPREV
        LD    R2, [R7 + #0]
        ST    [R7 + #0], R1
        NOT   R2, R2
        AND   R1, R1, R2          ; buttons that have just been pressed
        AND   R2, R1, #1
        BRNP  KYUP
        AND   R2, R1, #2
        BRNP  KYDN
        AND   R2, R1, #4
        BRNP  KYOK
        ADD   R1, R0, #0
        POP   R2
        RET
KYUP:   LEA   R1, OSK
        LD    R1, [R1 + #4]       ; 'W'
        POP   R2
        RET
KYDN:   LEA   R1, OSK
        LD    R1, [R1 + #5]       ; 'S'
        POP   R2
        RET
KYOK:   ADD   R1, R0, #13         ; Enter
        POP   R2
        RET

; 10 WAITKEY: like KEY, but waits (one screen frame between looks)
SC_WAITKEY: CALL SC_KEY
        ADD   R1, R1, #0
        BRNP  WK1
        VSYNC
        BR    SC_WAITKEY
WK1:    RET

; 11 RANDOM: R1 = n (1..32767) -> R1 = 0..n-1. Keeps R2-R6.
SC_RANDOM: PUSH R2
        PUSH  R3
        ADD   R3, R1, #-1         ; largest allowed answer
        ADD   R2, R0, #0          ; mask = 1, 3, 7, 15 ... just covering n-1
RM1:    CMP   R2, R3
        BRZP  RM2
        ADD   R2, R2, R2
        ADD   R2, R2, #1
        BR    RM1
RM2:    RAND  R1                  ; neighbouring RAND values share bits,
        RAND  R1                  ; so step the generator a few times
        RAND  R1
        RAND  R1
        RAND  R1
        RAND  R1
        AND   R1, R1, R2
        CMP   R1, R3
        BRP   RM2                 ; too big: try again
        POP   R3
        POP   R2
        RET

; 12 TIME: R1 = minutes, R2 = seconds since start (from the 60 Hz frame counter;
; it wraps after about 18 minutes). Keeps R3-R6.
SC_TIME: PUSH R3
        ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R2, [R7 + #3]       ; frames
        ADD   R1, R0, #0          ; seconds
        LEA   R7, OSK
        LD    R3, [R7 + #8]       ; 60
TM0:    ADD   R2, R2, #0
        BRZP  TM1                 ; above 32767: take away 546 seconds' worth first
        LD    R3, [R7 + #6]       ; 32760 frames
        SUB   R2, R2, R3
        LD    R3, [R7 + #7]       ; 546 seconds
        ADD   R1, R1, R3
        LD    R3, [R7 + #8]
        BR    TM0
TM1:    CMP   R2, R3
        BRN   TM2
        SUB   R2, R2, R3
        ADD   R1, R1, #1
        BR    TM1
TM2:    MOV   R2, R1              ; seconds -> minutes and seconds
        ADD   R1, R0, #0
TM3:    CMP   R2, R3
        BRN   TM4
        SUB   R2, R2, R3
        ADD   R1, R1, #1
        BR    TM3
TM4:    POP   R3
        RET

; 13 CLRTEXT: all 2000 text cells = 0 (see-through). Keeps R1-R6.
SC_CLRTEXT: PUSH R1
        PUSH  R2
        LEA   R7, OSK
        LD    R1, [R7 + #0]       ; 0xA000
        LD    R2, [R7 + #2]       ; 250 rounds of 8 cells
CT1:    ST    [R1 + #0], R0
        ST    [R1 + #1], R0
        ST    [R1 + #2], R0
        ST    [R1 + #3], R0
        ST    [R1 + #4], R0
        ST    [R1 + #5], R0
        ST    [R1 + #6], R0
        ST    [R1 + #7], R0
        ADD   R1, R1, #8
        SUB   R2, R2, #1
        BRP   CT1
        POP   R2
        POP   R1
        RET

; ---- system call data ----
OSK:    .word 0xA000, 80, 250, 0x00FF, 87, 83, 32760, 546, 60
POW10:  .word 10000, 1000, 100, 10, 1, 0
BTNPREV: .word 0
PTRS:   .word BOOTTXT, BOOTMSG, MENUTXT, OS_TRAP   ; far-away data, by address

; =============================================================================
;  THE OS: boot screen and menu
; =============================================================================
BOOT:   LEA   R1, PTRS
        LD    R1, [R1 + #3]       ; arm the anomaly trap: a fault in any program now
        ADD   R7, R0, #-1         ; shows the crash report instead of stopping the CPU
        SHL   R7, R7, #8
        ST    [R7 + #6], R1
        LD    R1, [R7 + #1]       ; buttons held at start do not count as presses
        LEA   R7, BTNPREV
        ST    [R7 + #0], R1
        LEA   R7, PTRS
        LD    R1, [R7 + #1]       ; BOOTMSG
        SYS   PUTS                ; also tell the laptop
        CALL  SC_CLRTEXT
        CLS   R0                  ; black screen
        LEA   R7, PTRS
        LD    R6, [R7 + #0]       ; BOOTTXT
        CALL  DRAWLIST            ; banner, chip, empty loading bar
        ADD   R5, R0, #0          ; six "[  OK  ]" lines, one every 12 frames
BT1:    ADD   R1, R0, #12
BTW:    VSYNC
        SUB   R1, R1, #1
        BRP   BTW
        ADD   R3, R5, #9          ; row 9, 10 ...
        LEA   R1, OKS
        ADD   R2, R0, #10
        ADD   R4, R0, #7
        CALL  SC_TEXT             ; "[  OK  ]" in grey
        LEA   R1, OKW
        ADD   R2, R0, #13
        ADD   R4, R0, #10
        CALL  SC_TEXT             ; "OK" in green
        LEA   R7, LOGS
        ADD   R7, R7, R5
        LD    R1, [R7 + #0]
        ADD   R2, R0, #15
        ADD   R2, R2, #4          ; column 19
        ADD   R4, R0, #7
        CALL  SC_TEXT
        ADD   R5, R5, #1
        ADD   R7, R0, #6
        CMP   R5, R7
        BRN   BT1
        ADD   R5, R0, #0          ; loading bar: 50 '#', one per frame
BT2:    VSYNC
        ADD   R1, R0, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #5          ; '#'
        ADD   R2, R5, #15
        ADD   R2, R2, #10         ; column 25 + n
        ADD   R3, R0, #9
        ADD   R3, R3, #9          ; row 18
        ADD   R4, R0, #11         ; light cyan
        CALL  SC_CHAR
        ADD   R5, R5, #1
        ADD   R7, R0, #15
        ADD   R7, R7, #15
        ADD   R7, R7, #15
        ADD   R7, R7, #5          ; 50
        CMP   R5, R7
        BRN   BT2
        ADD   R1, R0, #15
        ADD   R1, R1, #15         ; half a second more
BT3:    VSYNC
        SUB   R1, R1, #1
        BRP   BT3

MENU:   CLS   R0
        CALL  SC_CLRTEXT
        LEA   R7, PTRS
        LD    R6, [R7 + #2]       ; MENUTXT
        LD    R7, [R0 + #15]      ; DRAWLIST (the list is long, so through its address)
        CALL  R7
        CALL  DRAWITEMS
MLOOP:  VSYNC
        CALL  SHOWTIME
        CALL  SC_KEY
        ADD   R1, R1, #0
        BRZ   MLOOP
        LEA   R7, KD
        LD    R2, [R7 + #0]       ; '1'
        SUB   R2, R1, R2          ; key '1'..'9' -> 0..8
        BRN   MK1
        ADD   R3, R2, #-9
        BRZP  MK1
        LEA   R7, SEL
        ST    [R7 + #0], R2
        BR    RUN
MK1:    LD    R2, [R7 + #1]       ; 'W' = up
        CMP   R1, R2
        BRZ   MUP
        LD    R2, [R7 + #3]       ; 'w'
        CMP   R1, R2
        BRZ   MUP
        LD    R2, [R7 + #2]       ; 'S' = down
        CMP   R1, R2
        BRZ   MDN
        LD    R2, [R7 + #4]       ; 's'
        CMP   R1, R2
        BRZ   MDN
        ADD   R2, R0, #13         ; Enter = open
        CMP   R1, R2
        BRZ   RUN
        LD    R2, [R7 + #9]       ; space = open
        CMP   R1, R2
        BRZ   RUN
        BR    MLOOP
MUP:    LEA   R7, SEL
        LD    R2, [R7 + #0]
        ADD   R2, R2, #-1
        BRZP  MSET
        ADD   R2, R0, #8
        BR    MSET
MDN:    LEA   R7, SEL
        LD    R2, [R7 + #0]
        ADD   R2, R2, #1
        ADD   R3, R2, #-9
        BRN   MSET
        ADD   R2, R0, #0
MSET:   ST    [R7 + #0], R2
        CALL  DRAWITEMS
        BR    MLOOP
RUN:    CLS   R0                  ; every program starts with a clean screen
        CALL  SC_CLRTEXT
        LEA   R7, SEL
        LD    R2, [R7 + #0]
        LEA   R7, APPS
        ADD   R7, R7, R2
        LD    R7, [R7 + #0]
        CALL  R7                  ; run the program; it comes back with RET
        BR    MENU

; DRAWLIST: R6 = list of (string, column, row, colour), ended by 0
DRAWLIST: LD  R1, [R6 + #0]
        BRZ   DL2
        LD    R2, [R6 + #1]
        LD    R3, [R6 + #2]
        LD    R4, [R6 + #3]
        CALL  SC_TEXT
        ADD   R6, R6, #4
        BR    DRAWLIST
DL2:    RET

; DRAWITEMS: the 7 menu lines in the PROGRAMS box; the chosen one is a light-blue bar
DRAWITEMS: PUSH R5
        ADD   R5, R0, #0
DI1:    ADD   R3, R5, #12         ; row 12 .. 18
        LEA   R6, DIC             ; colours of a normal line
        LEA   R7, SEL
        LD    R7, [R7 + #0]
        CMP   R7, R5
        BRNP  DI2
        ADD   R6, R6, #5          ; colours of the chosen line
DI2:    LD    R1, [R6 + #0]       ; the bar: 43 spaces, or "> " and 41 spaces
        LD    R4, [R6 + #1]
        ADD   R2, R0, #3
        CALL  SC_TEXT
        LEA   R7, KD
        LD    R1, [R7 + #0]       ; '1'
        ADD   R1, R1, R5          ; '1' .. '7'
        LD    R4, [R6 + #2]
        ADD   R2, R0, #5
        CALL  SC_CHAR
        LEA   R7, ITEMS
        ADD   R7, R7, R5
        LD    R1, [R7 + #0]       ; the name
        LD    R4, [R6 + #3]
        ADD   R2, R0, #8
        CALL  SC_TEXT
        LEA   R7, WHATS
        ADD   R7, R7, R5
        LD    R1, [R7 + #0]       ; what it shows
        LD    R4, [R6 + #4]
        ADD   R2, R0, #11
        ADD   R2, R2, #11         ; column 22
        CALL  SC_TEXT
        ADD   R5, R5, #1
        ADD   R7, R0, #9
        CMP   R5, R7
        BRN   DI1
        POP   R5
        RET

; SHOWTIME: uptime mm:ss in the title bar and in the SYSTEM box
SHOWTIME: LEA R7, KD
        LD    R2, [R7 + #10]      ; column 74
        ADD   R3, R0, #0
        LD    R4, [R7 + #6]       ; yellow on blue
        CALL  TIMEAT
        LEA   R7, KD
        LD    R2, [R7 + #11]      ; column 71
        ADD   R3, R0, #9
        ADD   R3, R3, #9          ; row 18
        ADD   R4, R0, #14         ; yellow
        CALL  TIMEAT
        RET
; TIMEAT: draw mm:ss at column R2, row R3, colour R4
TIMEAT: PUSH  R5
        PUSH  R6
        MOV   R6, R2
        CALL  SC_TIME             ; R1 minutes, R2 seconds
        MOV   R5, R2
        MOV   R2, R6
        CALL  NUM2
        LEA   R7, KD
        LD    R1, [R7 + #7]       ; ':'
        CALL  SC_CHAR
        ADD   R2, R2, #1
        MOV   R1, R5
        CALL  NUM2
        POP   R6
        POP   R5
        RET
; NUM2: draw R1 (0..99) with 2 digits at R2
NUM2:   ADD   R7, R0, #10
        CMP   R1, R7
        BRZP  N2A
        PUSH  R1
        LEA   R7, KD
        LD    R1, [R7 + #8]       ; '0'
        CALL  SC_CHAR
        ADD   R2, R2, #1
        POP   R1
N2A:    CALL  SC_NUM
        RET

; ---- OS data ----
KD:     .word 49, 87, 83, 119, 115, 0x9F, 0x1E, 58, 48, 32, 74, 71   ; '1' 'W' 'S' 'w' 's' colours ':' '0' ' ' columns
SEL:    .word 0                   ; chosen menu line
APPS:   .word APP_BARS, APP_RAIN, APP_TYPE, APP_CLOCK, APP_KEYS, APP_CRASH, APP_SNAKE, APP_BASIC, APP_RACE
ITEMS:  .word I1, I2, I3, I4, I5, I6, I7, I8, I9
WHATS:  .word W1, W2, W3, W4, W5, W6, W7, W8, W9
DIC:    .word DIBAR, 0x07, 0x0E, 0x0F, 0x08      ; normal line: bar, number, name, what
        .word DISEL, 0x9F, 0x9F, 0x9F, 0x9F      ; chosen line: white on light blue
LOGS:   .word L1, L2, L3, L4, L5, L6
OKS:    .string "[      ]"
OKW:    .string "OK"
BOOTMSG: .string "\r\nSAGA-16 OS 1.2 started - the menu is on the HDMI screen\r\n"
BOOTTXT:.word BN0, 10, 1, 0x0F,  BN1, 10, 2, 0x0B,  BN2, 10, 3, 0x0B,
        .word BN3, 10, 4, 0x03,  BN4, 10, 5, 0x03,  BSUB, 10, 7, 0x07,
        .word CH0, 54, 8, 0x07,  CH1, 54, 9, 0x07,  CH1, 54, 10, 0x07,
        .word CH3, 54, 11, 0x07,  CH4, 54, 12, 0x07,  CH5, 54, 13, 0x07,
        .word CH6, 54, 14, 0x07,  CH7, 54, 15, 0x07,  CHN, 60, 10, 0x0E,
        .word LDM, 10, 18, 0x07,  LDD, 25, 18, 0x08,  LDE, 75, 18, 0x07,
        .word 0
MENUTXT:.word M1, 0, 0, 0x1F,  BN0, 10, 2, 0x0F,  BN1, 10, 3, 0x0B,
        .word BN2, 10, 4, 0x0B,  BN3, 10, 5, 0x03,  BN4, 10, 6, 0x03,
        .word SEP, 1, 9, 0x08,  BOXE, 2, 10, 0x07,  BOXM, 2, 11, 0x07,
        .word BOXM, 2, 12, 0x07,  BOXM, 2, 13, 0x07,  BOXM, 2, 14, 0x07,
        .word BOXM, 2, 15, 0x07,  BOXM, 2, 16, 0x07,  BOXM, 2, 17, 0x07,
        .word BOXM, 2, 18, 0x07,  BOXM, 2, 19, 0x07,  BOXM, 2, 20, 0x07,
        .word BOXE, 2, 21, 0x07,  TPRG, 4, 10, 0x0E,  TSYS, 52, 10, 0x0E,
        .word IK0, 52, 12, 0x07,  IV0, 61, 12, 0x0F,  IK1, 52, 13, 0x07,
        .word IV1, 67, 13, 0x0F,  IK2, 52, 14, 0x07,  IV2, 61, 14, 0x0F,
        .word IK3, 52, 15, 0x07,  IV3, 71, 15, 0x0A,  IK4, 52, 16, 0x07,
        .word IV3, 71, 16, 0x0A,  IK5, 52, 17, 0x07,  IV5, 74, 17, 0x0A,
        .word IK6, 52, 18, 0x07,  FT1, 3, 22, 0x08,  FT2, 3, 23, 0x08,
        .word 0
BN0:    .string "  ____      _       ____      _                 _      __   "
BN1:    .string " / ___|    / \\     / ___|    / \\               / |    / /_  "
BN2:    .string " \\___ \\   / _ \\   | |  _    / _ \\     _____    | |   | '_ \\ "
BN3:    .string "  ___) | / ___ \\  | |_| |  / ___ \\   |_____|   | |   | (_) |"
BN4:    .string " |____/ /_/   \\_\\  \\____| /_/   \\_\\            |_|    \\___/ "
BSUB:   .string "A 16-bit computer of our own design, on a Gowin GW2A FPGA"
CH0:    .string "   _|_|_|_|_|_|_|_|_   "
CH1:    .string " -|                 |- "
CH3:    .string " -|   16-bit  CPU   |- "
CH4:    .string " -|   ___________   |- "
CH5:    .string " -|  |_|_|_|_|_|_|  |- "
CH6:    .string " -|_________________|- "
CH7:    .string "    | | | | | | | |    "
CHN:    .string "S A G A - 1 6"
LDM:    .string "Loading menu  ["
LDD:    .string ".................................................."
LDE:    .string "]"
M1:     .string " SAGA-16 OS 1.2                                                        UP       "
SEP:    .string "=============================================================================="
BOXE:   .string "+--------------------------------------------+  +--------------------------+"
BOXM:   .string "|                                            |  |                          |"
TPRG:   .string " PROGRAMS "
TSYS:   .string " SYSTEM "
IK0:    .string "CPU"
IV0:    .string "SAGA-16, 16-bit"
IK1:    .string "Memory"
IV1:    .string "32K words"
IK2:    .string "Screen"
IV2:    .string "640x480, 16 col"
IK3:    .string "Anomaly engine"
IV3:    .string "ARMED"
IK4:    .string "Shadow stack"
IK5:    .string "Flight rec."
IV5:    .string "ON"
IK6:    .string "Uptime"
FT1:    .string "Keys 1-9 or W/S + Enter     Buttons S1 up, S2 down, S3 open     S0 restart"
FT2:    .string "TIET Patiala  .  Capstone CPG 264  .  Team BAREMETAL"
L1:     .string "SAGA-16 CPU running at 27 MHz"
L2:     .string "Anomaly engine armed (6 faults)"
L3:     .string "Shadow stack armed (32 deep)"
L4:     .string "Flight recorder on (1024 instr.)"
L5:     .string "Video 640 x 480, text 80 x 25"
L6:     .string "Keys from laptop and S1 S2 S3"
I1:     .string "Colour bars"
I2:     .string "Rain"
I3:     .string "Typewriter"
I4:     .string "Big clock"
I5:     .string "Key tester"
I6:     .string "Crash lab"
I7:     .string "Snake"
I8:     .string "BASIC"
I9:     .string "XGFX race"
W1:     .string "all 16 colours"
W2:     .string "XGFX animation"
W3:     .string "80 x 25 text"
W4:     .string "uptime"
W5:     .string "keys + buttons"
W6:     .string "5 bugs, all caught"
W7:     .string "game"
W8:     .string "programming language"
W9:     .string "custom vs plain"
DIBAR:  .string "                                           "
DISEL:  .string ">                                          "


; small 3 x 5 font (tools/make_font.py), for big letters made of squares
FONT:
        .word 0x0000, 0x2482, 0x5A00, 0x5F7D, 0x3C9E, 0x42A1, 0x2AAB, 0x2400   ;  !"#$%&'
        .word 0x1491, 0x4494, 0x0AA8, 0x05D0, 0x0014, 0x01C0, 0x0002, 0x12A4   ; ()*+,-./
        .word 0x7B6F, 0x2C97, 0x73E7, 0x72CF, 0x5BC9, 0x79CF, 0x79EF, 0x7292   ; 01234567
        .word 0x7BEF, 0x7BCF, 0x0410, 0x0414, 0x1511, 0x0E38, 0x4454, 0x7282   ; 89:?<=>?
        .word 0x7B67, 0x2BED, 0x6BAE, 0x3923, 0x6B6E, 0x79A7, 0x79A4, 0x396B   ; @ABCDEFG
        .word 0x5BED, 0x7497, 0x126A, 0x5BAD, 0x4927, 0x5FED, 0x5FFD, 0x2B6A   ; HIJKLMNO
        .word 0x6BA4, 0x2B7B, 0x6BAD, 0x388E, 0x7492, 0x5B6F, 0x5B6A, 0x5BFD   ; PQRSTUVW
        .word 0x5AAD, 0x5A92, 0x72A7, 0x6926, 0x4889, 0x324B, 0x2A00, 0x0007   ; XYZ[/]^_


; =============================================================================
;  PROGRAMS - each one is called by the menu (screen already cleared)
;  and goes back with RET
; =============================================================================

; ---- 1 COLOUR BARS: all 16 colours ----
APP_BARS: ADD R6, R0, #10
        SHL   R6, R6, #4          ; 160
        ADD   R7, R0, #15
        SHL   R7, R7, #3          ; 120
        ADD   R5, R0, #10         ; bar width
        ADD   R2, R0, #0
AB1:    ADD   R1, R0, #0
        ADD   R3, R0, #0
        ADD   R4, R0, #0
AB2:    PLOT  R1, R2, R3
        ADD   R1, R1, #1
        ADD   R4, R4, #1
        CMP   R4, R5
        BRN   AB3
        ADD   R3, R3, #1
        ADD   R4, R0, #0
AB3:    CMP   R1, R6
        BRN   AB2
        ADD   R2, R2, #1
        CMP   R2, R7
        BRN   AB1
        LEA   R1, AB_T
        ADD   R2, R0, #15
        ADD   R2, R2, #10         ; column 25
        ADD   R3, R0, #12
        ADD   R3, R3, #12         ; row 24
        ADD   R4, R0, #15
        ADD   R4, R4, #15
        ADD   R4, R4, #1          ; white on blue
        ADD   R7, R0, #7
        CALL  R7                  ; TEXT
        ADD   R7, R0, #10
        CALL  R7                  ; WAITKEY
        RET
AB_T:   .string "  16 colours - press any key  "

; ---- 2 RAIN: random squares, 8 per frame, until a key ----
APP_RAIN: LEA R1, RN_T
        ADD   R2, R0, #0
        ADD   R3, R0, #0
        ADD   R4, R0, #15
        ADD   R4, R4, #15
        ADD   R4, R4, #1          ; white on blue
        ADD   R7, R0, #7
        CALL  R7
RN1:    ADD   R5, R0, #8
RN2:    ADD   R1, R0, #10
        SHL   R1, R1, #2          ; 40
        ADD   R7, R0, #11
        CALL  R7                  ; RANDOM -> column 0..39
        MOV   R6, R1
        ADD   R1, R0, #15
        ADD   R1, R1, #15         ; 30
        ADD   R7, R0, #11
        CALL  R7                  ; RANDOM -> row 0..29
        MOV   R2, R1
        ADD   R1, R0, #15
        ADD   R1, R1, #1          ; 16
        ADD   R7, R0, #11
        CALL  R7                  ; RANDOM -> colour 0..15
        MOV   R3, R1
        TILE  R6, R2, R3
        SUB   R5, R5, #1
        BRP   RN2
        VSYNC
        ADD   R7, R0, #9
        CALL  R7                  ; KEY
        ADD   R1, R1, #0
        BRZ   RN1
        RET
RN_T:   .string " Rain: RANDOM + TILE + VSYNC, 8 squares per frame                Any key = back "

; ---- 3 TYPEWRITER ----
APP_TYPE: CALL TY_HEAD
        ADD   R5, R0, #0          ; column
        ADD   R6, R0, #2          ; row
TY1:    LEA   R7, TY_K
        LD    R1, [R7 + #0]       ; '_' cursor
        MOV   R2, R5
        MOV   R3, R6
        ADD   R4, R0, #14         ; yellow
        ADD   R7, R0, #6
        CALL  R7                  ; CHAR
        ADD   R7, R0, #10
        CALL  R7                  ; WAITKEY
        PUSH  R1
        ADD   R1, R0, #0          ; rub the cursor out
        ADD   R4, R0, #0
        ADD   R7, R0, #6
        CALL  R7
        POP   R1
        ADD   R7, R0, #15
        ADD   R7, R7, #12         ; 27 = Esc
        CMP   R1, R7
        BRZ   TYX
        ADD   R7, R0, #13         ; Enter
        CMP   R1, R7
        BRZ   TYNL
        ADD   R7, R0, #8          ; Backspace
        CMP   R1, R7
        BRZ   TYBS
        MOV   R2, R5
        MOV   R3, R6
        ADD   R4, R0, #15         ; white
        ADD   R7, R0, #6
        CALL  R7                  ; draw the letter
        ADD   R5, R5, #1
        LEA   R7, TY_K
        LD    R7, [R7 + #1]       ; 80 columns
        CMP   R5, R7
        BRN   TY1
TYNL:   ADD   R5, R0, #0
        ADD   R6, R6, #1
        ADD   R7, R0, #12
        ADD   R7, R7, #13         ; 25 rows
        CMP   R6, R7
        BRN   TY1
        ADD   R7, R0, #13
        CALL  R7                  ; page full: CLRTEXT and start again
        CALL  TY_HEAD
        ADD   R6, R0, #2
        BR    TY1
TYBS:   ADD   R5, R5, #0
        BRZ   TY1
        ADD   R5, R5, #-1
        BR    TY1
TYX:    RET
TY_HEAD: LEA  R1, TY_T
        ADD   R2, R0, #0
        ADD   R3, R0, #0
        ADD   R4, R0, #15
        ADD   R4, R4, #15
        ADD   R4, R4, #1
        ADD   R7, R0, #7
        CALL  R7
        RET
TY_K:   .word 95, 80
TY_T:   .string " Typewriter - type anything (Enter = new line)                       Esc = back "

; ---- 4 BIG CLOCK: uptime in big digits made of 4 x 4 squares (TILE) ----
APP_CLOCK: LEA R6, CK_L
        LD    R7, [R0 + #15]      ; DRAWLIST
        CALL  R7
CK1:    VSYNC
        ADD   R7, R0, #12
        CALL  R7                  ; TIME: R1 minutes, R2 seconds
        MOV   R5, R2
        CALL  CKD                 ; minutes -> tens R1, ones R2
        MOV   R6, R2
        CALL  CK48
        ADD   R2, R0, #8
        CALL  BIG
        MOV   R1, R6
        CALL  CK48
        ADD   R2, R0, #12
        CALL  BIG
        LEA   R7, CK_C
        LD    R1, [R7 + #0]       ; ':'
        ADD   R2, R0, #15
        ADD   R2, R2, #1          ; 16
        CALL  BIG
        MOV   R1, R5
        CALL  CKD                 ; seconds
        MOV   R6, R2
        CALL  CK48
        ADD   R2, R0, #10
        ADD   R2, R2, #10         ; 20
        CALL  BIG
        MOV   R1, R6
        CALL  CK48
        ADD   R2, R0, #12
        ADD   R2, R2, #12         ; 24
        CALL  BIG
        ADD   R7, R0, #9
        CALL  R7                  ; KEY
        ADD   R1, R1, #0
        BRZ   CK1
        RET
CKD:    ADD   R2, R1, #0          ; R1 (0..99) -> R1 = tens, R2 = ones
        ADD   R1, R0, #0
CKD1:   ADD   R7, R0, #10
        CMP   R2, R7
        BRN   CKD2
        ADD   R2, R2, #-10
        ADD   R1, R1, #1
        BR    CKD1
CKD2:   RET
CK48:   ADD   R1, R1, #15         ; digit -> '0'..'9'
        ADD   R1, R1, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #3
        RET
; BIG: draw character R1 with its left edge at square column R2, square row 10
BIG:    PUSH  R1
        PUSH  R2
        PUSH  R3
        PUSH  R4
        PUSH  R5
        PUSH  R6
        LD    R7, [R0 + #16]      ; small font (the OS keeps its address at 0x0010)
        ADD   R7, R7, R1
        LD    R5, [R7 + #-32]
        ADD   R6, R0, #14         ; dot number 14 .. 0
        ADD   R3, R0, #10
BG1:    ADD   R4, R0, #0
BG2:    SHR   R1, R5, R6
        AND   R1, R1, #1
        BRZ   BG3
        ADD   R1, R0, #10         ; green square
BG3:    ADD   R7, R2, R4
        TILE  R7, R3, R1
        ADD   R6, R6, #-1
        ADD   R4, R4, #1
        ADD   R7, R0, #3
        CMP   R4, R7
        BRN   BG2
        ADD   R3, R3, #1
        ADD   R6, R6, #0
        BRZP  BG1
        POP   R6
        POP   R5
        POP   R4
        POP   R3
        POP   R2
        POP   R1
        RET
CK_C:   .word 58
CK_L:   .word CK_T, 0, 0, 0x1F,  CK_T2, 22, 18, 0x08,  0
CK_T:   .string " Big clock - each digit is 15 squares drawn with TILE            Any key = back "
CK_T2:  .string "Time since the board started (minutes : seconds)"

; ---- 5 KEY TESTER: shows each key's code and the buttons, live ----
APP_KEYS: LEA R6, KT_L
        LD    R7, [R0 + #15]      ; DRAWLIST (address kept at 0x000F)
        CALL  R7
        ADD   R5, R0, #0          ; keys so far
KT1:    VSYNC
        ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R6, [R7 + #1]       ; buttons, as they are now
        LEA   R1, KT_S1
        ADD   R2, R0, #10
        ADD   R2, R2, #10         ; column 20
        AND   R4, R6, #1
        CALL  KTB
        LEA   R1, KT_S2
        ADD   R2, R0, #12
        ADD   R2, R2, #12         ; 24
        AND   R4, R6, #2
        CALL  KTB
        LEA   R1, KT_S3
        ADD   R2, R0, #14
        ADD   R2, R2, #14         ; 28
        AND   R4, R6, #4
        CALL  KTB
        ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R1, [R7 + #2]       ; the KEY register itself, so we see exact codes
        BRZP  KT1
        ADD   R2, R0, #-1
        SHR   R2, R2, #8
        AND   R1, R1, R2
        ADD   R7, R0, #15
        ADD   R7, R7, #12         ; Esc
        CMP   R1, R7
        BRZ   KTX
        ADD   R5, R5, #1
        PUSH  R1
        ADD   R3, R0, #4
        CALL  KTCLR
        POP   R1
        PUSH  R1
        ADD   R2, R0, #10
        ADD   R2, R2, #10
        ADD   R4, R0, #14
        ADD   R7, R0, #8
        CALL  R7                  ; NUM: the code
        POP   R1
        ADD   R2, R0, #10
        ADD   R2, R2, #10
        ADD   R3, R0, #6
        ADD   R7, R0, #6
        CALL  R7                  ; CHAR: how it looks
        ADD   R3, R0, #8
        CALL  KTCLR
        MOV   R1, R5
        ADD   R2, R0, #10
        ADD   R2, R2, #10
        ADD   R7, R0, #8
        CALL  R7                  ; NUM: how many keys
        BR    KT1
KTX:    RET
KTB:    ADD   R4, R4, #0          ; a button name: white on green if pressed, grey if not
        BRZ   KTB1
        ADD   R4, R0, #15
        ADD   R4, R4, #15
        ADD   R4, R4, #15
        ADD   R4, R4, #2          ; 0x2F
        BR    KTB2
KTB1:   ADD   R4, R0, #8
KTB2:   ADD   R3, R0, #11
        ADD   R7, R0, #7
        CALL  R7
        RET
KTCLR:  LEA   R1, KT_BL           ; blank the number field on row R3
        ADD   R2, R0, #10
        ADD   R2, R2, #10
        ADD   R4, R0, #14
        ADD   R7, R0, #7
        CALL  R7
        RET
KT_S1:  .string " S1 "
KT_S2:  .string " S2 "
KT_S3:  .string " S3 "
KT_BL:  .string "       "
KT_L:   .word KT_T, 0, 0, 0x1F,  KT_1, 4, 4, 0x07,  KT_2, 4, 6, 0x07,  KT_3, 4, 8, 0x07
        .word KT_4, 4, 11, 0x07,  KT_5, 4, 16, 0x08,  KT_6, 4, 17, 0x08,  0
KT_T:   .string " Key tester                                                          Esc = back "
KT_1:   .string "Last key code:"
KT_2:   .string "Looks like:"
KT_3:   .string "Keys so far:"
KT_4:   .string "Buttons now:"
KT_5:   .string "Keys come from the laptop through the dashboard (Live board, Keys box)."
KT_6:   .string "Section 9 will add a PS/2 keyboard; it feeds the same 16-key buffer."



; =============================================================================
;  6 CRASH LAB: pick a bug; the anomaly engine catches it, the OS explains it
; =============================================================================
APP_CRASH: CLS R0
        LEA   R6, XC_LAB_L
        LD    R7, [R0 + #15]      ; DRAWLIST
        CALL  R7
XC_LB1:    ADD   R7, R0, #10
        CALL  R7                  ; WAITKEY
        ADD   R7, R0, #15
        ADD   R7, R7, #12
        CMP   R1, R7
        BRZ   XC_LBX                 ; Esc: back to the menu
        LEA   R7, XC_LKEYS
        LD    R2, [R7 + #0]       ; '1'
        SUB   R2, R1, R2          ; 0 .. 4
        BRN   XC_LB1
        ADD   R3, R2, #-5
        BRZP  XC_LB1
        PUSH  R2
        LEA   R1, XC_LMSG            ; tell the laptop which bug runs
        SYS   PUTS
        POP   R2
        MOV   R1, R2
        ADD   R1, R1, #1
        SYS   PRINT_INT
        LEA   R1, XC_LNL
        SYS   PUTS
        ADD   R2, R2, #0
        BRZ   XC_BUG1
        ADD   R3, R2, #-1
        BRZ   XC_BUG2
        ADD   R3, R2, #-2
        BRZ   XC_BUG3
        ADD   R3, R2, #-3
        BRZ   XC_BUG4
XC_BUG5:   POP   R1                  ; pops the menu's return address too, then
        BR    XC_BUG5                ; the stack is empty: STACK UNDERFLOW
XC_BUG1:   ADD   R5, R0, #7
        PUSH  R5
        CALL  XC_POPBUG              ; RETURN MISMATCH
        POP   R5
XC_LBX:    RET
XC_BUG2:   CALL  XC_RECUR               ; STACK OVERFLOW
XC_BUG3:   ADD   R2, R0, #0          ; a pointer that is 0 (null)
        LD    R1, [R2 + #2]       ; NULL POINTER
        RET
XC_BUG4:   ADD   R7, R0, #9
        SHL   R7, R7, #12         ; 0x9000: no program there
        JMP   R7                  ; INVALID JUMP
XC_POPBUG: PUSH  R1
        POP   R1
        POP   R2                  ; one POP too many: this takes the return address
        RET                       ; so RET uses the 7 pushed above: the shadow stack sees it
XC_RECUR:  PUSH  R1                  ; calls itself forever (each time 2 words of stack)
        CALL  XC_RECUR
XC_LKEYS:  .word 49
XC_LAB_L:  .word XC_LT, 0, 0, 0x4F,  XC_LI1, 3, 2, 0x07,  XC_LI2, 3, 3, 0x07,  XC_LK0, 6, 6, 0x0E,  XC_LW0, 10, 6, 0x0F,  XC_LN0, 52, 6, 0x0C,  XC_LK1, 6, 8, 0x0E,  XC_LW1, 10, 8, 0x0F,  XC_LN1, 52, 8, 0x0C,  XC_LK2, 6, 10, 0x0E,  XC_LW2, 10, 10, 0x0F,  XC_LN2, 52, 10, 0x0C,  XC_LK3, 6, 12, 0x0E,  XC_LW3, 10, 12, 0x0F,  XC_LN3, 52, 12, 0x0C,  XC_LK4, 6, 14, 0x0E,  XC_LW4, 10, 14, 0x0F,  XC_LN4, 52, 14, 0x0C,  XC_LI3, 3, 18, 0x08,  XC_LI4, 3, 21, 0x07,  0
XC_LMSG:   .string "crash lab: running bug "
XC_LNL:    .string "\r\n"
XC_LT:     .string " CRASH LAB                              pick a bug - the computer will catch it "
XC_LI1:    .string "Each key runs a small program with a real bug in it. The anomaly engine in"
XC_LI2:    .string "the CPU catches the bug in hardware, and the OS shows what went wrong."
XC_LK0:    .string "1"
XC_LW0:    .string "One POP too many in a function"
XC_LN0:    .string "RETURN MISMATCH"
XC_LK1:    .string "2"
XC_LW1:    .string "A function that calls itself forever"
XC_LN1:    .string "STACK OVERFLOW"
XC_LK2:    .string "3"
XC_LW2:    .string "Reading memory through a null pointer"
XC_LN2:    .string "NULL POINTER"
XC_LK3:    .string "4"
XC_LW3:    .string "Jumping to an address with no code"
XC_LN3:    .string "INVALID JUMP"
XC_LK4:    .string "5"
XC_LW4:    .string "Popping more than was pushed"
XC_LN4:    .string "STACK UNDERFLOW"
XC_LI3:    .string "Bug 2 fills the whole stack: BASIC's program memory is wiped by it."
XC_LI4:    .string "1-5 = run a bug        Esc = back"
; =============================================================================
;  OS_TRAP: the CPU comes here after a trapped anomaly
;  (SP = 0x7FFF, R1-R7 as they were at the fault, TRAP is 0 again)
; =============================================================================
OS_TRAP: PUSH R1                  ; R1 .. R7 go to 0x7FFE .. 0x7FF8
        PUSH  R2
        PUSH  R3
        PUSH  R4
        PUSH  R5
        PUSH  R6
        PUSH  R7
        LEA   R6, XC_CRV
        ADD   R5, R0, #-1
        SHL   R5, R5, #8          ; R5 = 0xFF00 (I/O) for the whole report
        LD    R1, [R5 + #8]       ; anomaly code
        ADD   R2, R1, #-1
        BRNP  XC_OT1
        LD    R7, [R0 + #17]      ; a stack overflow writes all over 0x4000-0x7FFF,
        ST    [R7 + #5], R0       ; so BASIC starts with an empty program next time
XC_OT1:    LD    R1, [R6 + #0]       ; tell the laptop
        SYS   PUTS
        LD    R1, [R5 + #8]
        SYS   PRINT_INT
        LD    R1, [R6 + #1]
        SYS   PUTS
        LD    R1, [R5 + #7]
        SYS   PRINT_INT
        LD    R1, [R6 + #2]
        SYS   PUTS
        CLS   R0
        ADD   R7, R0, #13
        CALL  R7                  ; CLRTEXT
        PUSH  R6
        LD    R6, [R6 + #3]       ; the fixed texts
        LD    R7, [R0 + #15]      ; DRAWLIST
        CALL  R7
        POP   R6
        LD    R4, [R5 + #8]       ; code -> its name, meaning, what caught it
        LD    R7, [R6 + #4]
        ADD   R7, R7, R4
        LD    R1, [R7 + #0]
        ADD   R2, R0, #12
        ADD   R3, R0, #2
        ADD   R4, R0, #14         ; yellow
        CALL  XC_OT_TXT
        LD    R1, [R5 + #8]       ; the code number after the name, then ')'
        ADD   R7, R0, #8
        CALL  R7                  ; NUM
        ADD   R1, R0, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #11         ; ')'
        ADD   R7, R0, #6
        CALL  R7                  ; CHAR
        LD    R4, [R5 + #8]
        LD    R7, [R6 + #5]
        ADD   R7, R7, R4
        LD    R1, [R7 + #0]
        ADD   R2, R0, #12
        ADD   R3, R0, #3
        ADD   R4, R0, #15
        CALL  XC_OT_TXT
        LD    R4, [R5 + #8]
        LD    R7, [R6 + #6]
        ADD   R7, R7, R4
        LD    R1, [R7 + #0]
        ADD   R2, R0, #12
        ADD   R3, R0, #4
        ADD   R4, R0, #15
        CALL  XC_OT_TXT
        LD    R4, [R5 + #8]
        LD    R7, [R6 + #7]
        ADD   R7, R7, R4
        LD    R1, [R7 + #0]
        ADD   R2, R0, #12
        ADD   R3, R0, #5
        ADD   R4, R0, #10         ; green
        CALL  XC_OT_TXT
        LD    R1, [R5 + #7]       ; row 7: where
        ADD   R2, R0, #15
        ADD   R2, R2, #5          ; column 20
        ADD   R3, R0, #7
        ADD   R4, R0, #14
        CALL  XC_HEX4
        LD    R1, [R5 + #10]
        ADD   R2, R0, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #10         ; column 40
        CALL  XC_HEX4
        ADD   R2, R2, #2
        LD    R1, [R5 + #10]
        CALL  XC_MNEM
        CALL  XC_OT_TXT
        ADD   R3, R0, #10         ; row 10: R1 .. R7 as they were
        ADD   R4, R0, #15
        ADD   R2, R0, #5
        ADD   R7, R0, #-1
        SHR   R7, R7, #1          ; 0x7FFF
        PUSH  R5
        MOV   R5, R7
XC_ORG:    ADD   R5, R5, #-1         ; 0x7FFE = R1 ... 0x7FF8 = R7
        LD    R1, [R5 + #0]
        CALL  XC_HEX4
        ADD   R2, R2, #5
        ADD   R7, R0, #8
        ADD   R7, R7, R7
        ADD   R7, R7, R7          ; 32
        ADD   R7, R7, R7          ; 64
        ADD   R7, R7, #4          ; column 68: all 7 done
        CMP   R2, R7
        BRN   XC_ORG
        POP   R5
        LD    R1, [R5 + #9]       ; SP before the fault
        ADD   R2, R0, #8
        ADD   R3, R0, #11
        CALL  XC_HEX4
        LD    R1, [R5 + #11]      ; FLAGS
        ADD   R2, R0, #15
        ADD   R2, R2, #12         ; column 27: 1 or 0 after Z, N, C, V
        ADD   R7, R0, #8          ; bit 3 = Z
XC_OFL:    AND   R3, R1, R7
        PUSH  R1
        ADD   R1, R0, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #3          ; '0'
        ADD   R3, R3, #0
        BRZ   XC_OF2
        ADD   R1, R1, #1          ; '1'
XC_OF2:    ADD   R3, R0, #11
        PUSH  R7
        ADD   R7, R0, #6
        CALL  R7                  ; CHAR
        POP   R7
        POP   R1
        ADD   R2, R2, #4
        SHR   R7, R7, #1
        BRNP  XC_OFL
        ADD   R3, R0, #13         ; rows 13-20: the 8 instructions before the fault
        PUSH  R5
XC_OHI:    ADD   R4, R5, R3
        LD    R1, [R4 + #3]       ; 0xFF10 + (row - 13)
        PUSH  R1
        ADD   R2, R0, #12
        ADD   R4, R0, #7
        CALL  XC_HEX4
        POP   R1
        LD    R1, [R1 + #0]       ; the instruction word at that address
        PUSH  R1
        ADD   R2, R0, #15
        ADD   R2, R2, #5          ; column 20
        CALL  XC_HEX4
        POP   R1
        ADD   R2, R2, #2
        CALL  XC_MNEM
        CALL  XC_OT_TXT
        ADD   R3, R3, #1
        ADD   R7, R3, #-12
        ADD   R7, R7, #-9         ; up to row 20
        BRN   XC_OHI
        POP   R5
        LD    R1, [R5 + #7]       ; row 21: the fault itself, in red
        ADD   R2, R0, #12
        ADD   R4, R0, #12
        CALL  XC_HEX4
        LD    R1, [R5 + #10]
        ADD   R2, R0, #15
        ADD   R2, R2, #5
        CALL  XC_HEX4
        ADD   R2, R2, #2
        LD    R1, [R5 + #10]
        CALL  XC_MNEM
        ADD   R4, R0, #12         ; in red too
        CALL  XC_OT_TXT
XC_OTK:    ADD   R7, R0, #10
        CALL  R7                  ; WAITKEY: Enter or Esc
        ADD   R2, R0, #13
        CMP   R1, R2
        BRZ   XC_OTX
        ADD   R2, R0, #15
        ADD   R2, R2, #12
        CMP   R1, R2
        BRNP  XC_OTK
XC_OTX:    POP   R7                  ; the saved registers off the stack
        POP   R6
        POP   R5
        POP   R4
        POP   R3
        POP   R2
        POP   R1
        LEA   R6, XC_CRV
        LD    R1, [R6 + #9]       ; arm the trap again
        ADD   R7, R0, #-1
        SHL   R7, R7, #8
        ST    [R7 + #6], R1
        LD    R7, [R6 + #8]
        JMP   R7                  ; to the menu

; OT_TXT: TEXT at R2, R3 in colour R4 (R2 = next column)
XC_OT_TXT: ADD   R7, R0, #7
        CALL  R7
        RET
; HEX4: R1 as 4 hex digits at R2, R3, colour R4; R2 moves on 4. Keeps R3-R6.
XC_HEX4:   PUSH  R5
        MOV   R5, R1
        SHR   R1, R5, #12
        CALL  XC_HEXD
        SHR   R1, R5, #8
        CALL  XC_HEXD
        SHR   R1, R5, #4
        CALL  XC_HEXD
        MOV   R1, R5
        CALL  XC_HEXD
        POP   R5
        RET
XC_HEXD:   AND   R1, R1, #15
        ADD   R7, R1, #-10
        BRN   XC_HD1
        ADD   R1, R1, #7          ; A-F
XC_HD1:    ADD   R1, R1, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #3          ; + '0'
        ADD   R7, R0, #6
        CALL  R7                  ; CHAR
        ADD   R2, R2, #1
        RET
; MNEM: R1 = an instruction word -> R1 = its name (string)
XC_MNEM:   SHR   R7, R1, #12         ; opcode
        ADD   R4, R7, #-14
        BRN   XC_MN1                 ; 0-13: one name each
        SHR   R1, R1, #9
        AND   R1, R1, #7          ; MISC / SYS: the sub-code picks the name
        SHL   R4, R4, #3
        ADD   R7, R4, R1
        ADD   R7, R7, #14
XC_MN1:    LEA   R1, XC_MNTAB
        ADD   R1, R1, R7
        LD    R1, [R1 + #0]
        ADD   R4, R0, #15         ; names in white
        RET

XC_MNTAB:  .word XC_MNS0, XC_MNS1, XC_MNS2, XC_MNS3, XC_MNS4, XC_MNS5, XC_MNS6, XC_MNS7, XC_MNS8, XC_MNS9, XC_MNS10, XC_MNS11, XC_MNS12, XC_MNS13, XC_MNS14, XC_MNS15, XC_MNS16, XC_MNS17, XC_MNS18, XC_MNS19, XC_MNS20, XC_MNS21, XC_MNS22, XC_MNS23, XC_MNS24, XC_MNS25, XC_MNS26, XC_MNS27, XC_MNS28, XC_MNS29
XC_CRV:    .word XC_RU1, XC_RU2, XC_RU3, XC_RLIST, XC_RNT, XC_RMT, XC_RMBT, XC_RCT, MENU, OS_TRAP
XC_RTITLE: .string " CRASH REPORT                  the OS caught it - the computer is still running "
XC_RF1:    .string "Fault"
XC_RF2:    .string "Meaning"
XC_RF3:    .string "Caught by"
XC_RF4:    .string "Where     address         instruction"
XC_RF5:    .string "Registers at that moment (the trap keeps them for the OS):"
XC_RF6:    .string "R1       R2       R3       R4       R5       R6       R7       "
XC_RF7:    .string "SP              Flags  Z   N   C   V"
XC_RF8:    .string "The 8 instructions it finished just before (oldest first):"
XC_RF9:    .string ">"
XC_RF11:   .string "<- the fault"
XC_RF10:   .string "Enter or Esc = back to the menu.   Dashboard: Flight recorder = the last 1024."
XC_RLIST:  .word XC_RTITLE, 0, 0, 0x4F,  XC_RF1, 2, 2, 0x07,  XC_RF2, 2, 3, 0x07,  XC_RF3, 2, 5, 0x07,  XC_RF4, 2, 7, 0x07,  XC_RF5, 2, 9, 0x08,  XC_RF6, 2, 10, 0x07,  XC_RF7, 2, 11, 0x07,  XC_RF8, 2, 12, 0x08,  XC_RF9, 9, 21, 0x0C,  XC_RF11, 34, 21, 0x0C,  XC_RF10, 2, 23, 0x08,  0
XC_RN0:    .string "ANOMALY  (anomaly "
XC_RM0:    .string ""
XC_RMB0:   .string ""
XC_RC0:    .string "the anomaly engine"
XC_RN1:    .string "STACK OVERFLOW  (anomaly "
XC_RM1:    .string "The stack grew into the memory below it (address 0x4000):"
XC_RMB1:   .string "far too many CALLs or PUSHes - often a function calling itself."
XC_RC1:    .string "the stack guard in the anomaly engine (on every PUSH and CALL)"
XC_RN2:    .string "STACK UNDERFLOW  (anomaly "
XC_RM2:    .string "A POP or RET found the stack empty: the program took more"
XC_RMB2:   .string "off the stack than it ever put on."
XC_RC2:    .string "the stack guard in the anomaly engine (on every POP and RET)"
XC_RN3:    .string "INVALID JUMP  (anomaly "
XC_RM3:    .string "The CPU was sent to run code where there is no program"
XC_RMB3:   .string "(below 0x0004 or above 0x7FFF): a bad jump target."
XC_RC3:    .string "the fetch check in the anomaly engine (on every instruction)"
XC_RN4:    .string "NULL POINTER  (anomaly "
XC_RM4:    .string "The program used memory address 0-3: a pointer that was 0"
XC_RMB4:   .string "(a null pointer). The instruction was cancelled."
XC_RC4:    .string "the null-pointer check in the anomaly engine (on every LD / ST)"
XC_RN5:    .string "ANOMALY  (anomaly "
XC_RM5:    .string ""
XC_RMB5:   .string ""
XC_RC5:    .string "the anomaly engine"
XC_RN6:    .string "RETURN MISMATCH  (anomaly "
XC_RM6:    .string "A RET tried to go back to a place its CALL never came from:"
XC_RMB6:   .string "the return address on the stack had been overwritten."
XC_RC6:    .string "the shadow stack: a private hardware copy of return addresses"
XC_RN7:    .string "ANOMALY  (anomaly "
XC_RM7:    .string ""
XC_RMB7:   .string ""
XC_RC7:    .string "the anomaly engine"
XC_RNT:    .word XC_RN0, XC_RN1, XC_RN2, XC_RN3, XC_RN4, XC_RN5, XC_RN6, XC_RN7
XC_RMT:    .word XC_RM0, XC_RM1, XC_RM2, XC_RM3, XC_RM4, XC_RM5, XC_RM6, XC_RM7
XC_RMBT:   .word XC_RMB0, XC_RMB1, XC_RMB2, XC_RMB3, XC_RMB4, XC_RMB5, XC_RMB6, XC_RMB7
XC_RCT:    .word XC_RC0, XC_RC1, XC_RC2, XC_RC3, XC_RC4, XC_RC5, XC_RC6, XC_RC7
XC_MNS0:   .string "ADD"
XC_MNS1:   .string "SUB"
XC_MNS2:   .string "AND"
XC_MNS3:   .string "OR"
XC_MNS4:   .string "XOR"
XC_MNS5:   .string "NOT"
XC_MNS6:   .string "SHL"
XC_MNS7:   .string "SHR"
XC_MNS8:   .string "LD"
XC_MNS9:   .string "ST"
XC_MNS10:  .string "LEA"
XC_MNS11:  .string "BR"
XC_MNS12:  .string "JMP"
XC_MNS13:  .string "CALL"
XC_MNS14:  .string "RET"
XC_MNS15:  .string "PUSH"
XC_MNS16:  .string "POP"
XC_MNS17:  .string "HALT"
XC_MNS18:  .string "NOP"
XC_MNS19:  .string "CMP"
XC_MNS20:  .string "MOV"
XC_MNS21:  .string "MUL"
XC_MNS22:  .string "SYS"
XC_MNS23:  .string "PLOT"
XC_MNS24:  .string "PEEK"
XC_MNS25:  .string "TILE"
XC_MNS26:  .string "CLS"
XC_MNS27:  .string "VSYNC"
XC_MNS28:  .string "RAND"
XC_MNS29:  .string "?"
XC_RU1:    .string "\r\ncrash report: anomaly "
XC_RU2:    .string " at address "
XC_RU3:    .string " - the OS caught it\r\n"

; ---- 7 SNAKE (Section 12) ----
; The screen itself is the game board: the field is 40 x 30 squares (TILE), and
; PEEK tells what is in a square: 0 = empty, 12 = food, anything else = wall or snake.
; Walls: square rows 5 and 29, columns 0 and 39. The snake lives in a ring buffer
; at 0x7000 (one word per square: row << 8 | column), head and tail indexes in SN_V.
; R6 points at SN_V the whole game.
;   keys: W A S D or arrows = steer, P or space = pause, Esc = back
;   buttons: S1 = turn left, S2 = turn right, S3 = pause
; ---- Snake data: variables 0-10, then constants and addresses (LD reaches 31 words) ----
SN_V:   .word 1, 1, 2, 0, 0, 0, 0, 7, 7, 0, 0     ; dir next head tail grow score best speed timer buttons paused
        .word 0x7000, 1023, 0xFF00, SN_KEYS, SN_DX, SN_DY, SN_L, SN_GO, SN_PA, SN_BL   ; 11-20
        .word 0x00FF, 38, 23, SN_U, SN_NL, 0x1112, 0x1E, 0x9F, 0x4F                    ; 21-29
SN_KEYS: .word 119, 0, 87, 0, 30, 0,  100, 1, 68, 1, 28, 1     ; w W up      d D right
        .word 115, 2, 83, 2, 31, 2,  97, 3, 65, 3, 29, 3       ; s S down    a A left
        .word 112, 4, 80, 4, 32, 4,  0                         ; p P space = pause
SN_DX:  .word 0, 1, 0, -1
SN_DY:  .word -256, 0, 256, 0
SN_L:   .word SN_T, 0, 0, 0x1F,  SN_H, 0, 1, 0x07,  0

APP_SNAKE: LEA R6, SN_V
SN_NEW: CLS   R0
        ADD   R7, R0, #13
        CALL  R7                  ; CLRTEXT
        PUSH  R6
        LD    R6, [R6 + #17]      ; the two lines of text at the top
        LD    R7, [R0 + #15]      ; DRAWLIST
        CALL  R7
        POP   R6
        ADD   R3, R0, #8          ; grey walls
        ADD   R1, R0, #0
SW1:    ADD   R2, R0, #5
        TILE  R1, R2, R3          ; top wall, square row 5
        ADD   R2, R0, #15
        ADD   R2, R2, #14
        TILE  R1, R2, R3          ; bottom wall, square row 29
        ADD   R1, R1, #1
        ADD   R7, R0, #10
        SHL   R7, R7, #2          ; 40 columns
        CMP   R1, R7
        BRN   SW1
        ADD   R2, R0, #6
        ADD   R1, R0, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #9          ; column 39
SW2:    TILE  R0, R2, R3          ; left wall
        TILE  R1, R2, R3          ; right wall
        ADD   R2, R2, #1
        ADD   R7, R0, #15
        ADD   R7, R7, #14         ; rows 6 .. 28
        CMP   R2, R7
        BRN   SW2
        ST    [R6 + #3], R0       ; tail index 0
        ST    [R6 + #4], R0       ; nothing left to grow
        ST    [R6 + #5], R0       ; score 0
        ST    [R6 + #10], R0      ; not paused
        ADD   R1, R0, #2
        ST    [R6 + #2], R1       ; head index 2
        ADD   R1, R0, #1
        ST    [R6 + #0], R1       ; going right
        ST    [R6 + #1], R1
        ADD   R1, R0, #7
        ST    [R6 + #7], R1       ; one step every 7 frames to start with
        ST    [R6 + #8], R1
        ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R1, [R7 + #1]       ; buttons held now do not count as presses
        ST    [R6 + #9], R1
        LD    R4, [R6 + #11]      ; the body buffer
        LD    R5, [R6 + #26]      ; first square: row 17, column 18
        ADD   R3, R0, #2          ; dark green body
SS1:    ST    [R4 + #0], R5
        CALL  SN_PUT
        ADD   R5, R5, #1          ; one column to the right
        ADD   R4, R4, #1
        LD    R7, [R6 + #11]
        ADD   R7, R7, #3          ; 3 squares long
        CMP   R4, R7
        BRN   SS1
        ADD   R5, R5, #-1         ; the head is bright green
        ADD   R3, R0, #10
        CALL  SN_PUT
        CALL  SN_FOOD
        CALL  SN_SCORE

SN_LOOP: VSYNC                    ; the game runs once per screen frame (60 per second)
        ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R1, [R7 + #2]       ; KEY register: bit 15 = a key is waiting
        BRZP  SN_BTN
        LD    R2, [R6 + #21]
        AND   R1, R1, R2
        ADD   R2, R0, #15
        ADD   R2, R2, #12         ; Esc = back to the menu
        CMP   R1, R2
        BRZ   SN_EXIT
        LD    R2, [R6 + #14]      ; look the key up in SN_KEYS
SK1:    LD    R3, [R2 + #0]
        BRZ   SN_BTN              ; not a game key
        CMP   R1, R3
        BRZ   SK2
        ADD   R2, R2, #2
        BR    SK1
SK2:    LD    R1, [R2 + #1]       ; 0-3 = up right down left, 4 = pause
        CALL  SN_TURN
SN_BTN: ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R1, [R7 + #1]       ; buttons now
        LD    R2, [R6 + #9]
        ST    [R6 + #9], R1
        NOT   R2, R2
        AND   R1, R1, R2          ; buttons that have just been pressed
        AND   R2, R1, #4
        BRZ   SB1
        PUSH  R1
        CALL  SN_PAUSE            ; S3
        POP   R1
SB1:    AND   R3, R1, #3
        BRZ   SN_TICK
        LD    R2, [R6 + #0]       ; turn from the way it is going now
        AND   R3, R1, #1
        BRZ   SB2
        ADD   R2, R2, #3          ; S1: a quarter turn left
SB2:    AND   R3, R1, #2
        BRZ   SB3
        ADD   R2, R2, #1          ; S2: a quarter turn right
SB3:    AND   R2, R2, #3
        ST    [R6 + #1], R2
SN_TICK: LD   R1, [R6 + #10]
        BRNP  SN_LOOP             ; paused
        LD    R1, [R6 + #8]
        ADD   R1, R1, #-1
        ST    [R6 + #8], R1
        ADD   R1, R1, #0
        BRP   SN_LOOP             ; not time to move yet
        LD    R1, [R6 + #7]
        ST    [R6 + #8], R1       ; wait 'speed' frames until the next step
        LD    R1, [R6 + #1]
        ST    [R6 + #0], R1       ; the chosen direction takes effect now
        LD    R4, [R6 + #11]
        LD    R2, [R6 + #2]
        ADD   R4, R4, R2
        LD    R5, [R4 + #0]       ; where the head is
        LD    R2, [R6 + #15]
        ADD   R2, R2, R1
        LD    R2, [R2 + #0]
        ADD   R5, R5, R2          ; column + DX
        LD    R2, [R6 + #16]
        ADD   R2, R2, R1
        LD    R2, [R2 + #0]
        ADD   R5, R5, R2          ; row + DY (DY is +-256: the row is the high byte)
        CALL  SN_LOOK             ; what is in the new square?
        ADD   R7, R0, #12
        CMP   R1, R7
        BRZ   SN_EAT
        LD    R1, [R6 + #4]       ; still growing? then the tail stays
        BRZ   SM1
        ADD   R1, R1, #-1
        ST    [R6 + #4], R1
        BR    SM2
SM1:    PUSH  R5                  ; move the tail: rub out its last square
        LD    R4, [R6 + #11]
        LD    R2, [R6 + #3]
        ADD   R4, R4, R2
        LD    R5, [R4 + #0]
        ADD   R3, R0, #0
        CALL  SN_PUT
        LD    R2, [R6 + #3]
        ADD   R2, R2, #1
        LD    R7, [R6 + #12]
        AND   R2, R2, R7          ; the buffer is a ring: index 1023 -> 0
        ST    [R6 + #3], R2
        POP   R5
SM2:    CALL  SN_LOOK             ; look again (the tail may just have left it)
        ADD   R1, R1, #0
        BRNP  SN_DEAD             ; wall or snake
        CALL  SN_HEAD
        BR    SN_LOOP

SN_EAT: CALL  SN_HEAD
        LD    R1, [R6 + #4]
        ADD   R1, R1, #2          ; the tail waits 2 more steps: 3 squares longer in all
        ST    [R6 + #4], R1
        LD    R1, [R6 + #5]
        ADD   R1, R1, #1
        ST    [R6 + #5], R1       ; score + 1
        AND   R2, R1, #3
        BRNP  SE1
        LD    R2, [R6 + #7]       ; every 4 foods: one frame faster, down to 3
        ADD   R3, R2, #-3
        BRNZ  SE1
        ADD   R2, R2, #-1
        ST    [R6 + #7], R2
SE1:    LD    R2, [R6 + #6]
        CMP   R1, R2
        BRNZ  SE2
        ST    [R6 + #6], R1       ; new best score
SE2:    CALL  SN_SCORE
        CALL  SN_FOOD
        BR    SN_LOOP

SN_DEAD: ADD  R3, R0, #4          ; a red square where it crashed
        CALL  SN_PUT
        LD    R1, [R6 + #24]      ; tell the laptop too
        SYS   PUTS
        LD    R1, [R6 + #5]
        SYS   PRINT_INT
        LD    R1, [R6 + #25]
        SYS   PUTS
        LD    R1, [R6 + #18]      ; GAME OVER box
        LD    R4, [R6 + #29]
        CALL  SN_MSG
SD1:    ADD   R7, R0, #10
        CALL  R7                  ; WAITKEY (buttons too: S3 = Enter)
        ADD   R2, R0, #13
        CMP   R1, R2
        BRZ   SN_NEW              ; Enter: play again
        ADD   R2, R0, #15
        ADD   R2, R2, #12
        CMP   R1, R2
        BRNP  SD1
SN_EXIT: ADD  R7, R0, #-1         ; Esc: LEDs off, back to the menu
        SHL   R7, R7, #8
        ST    [R7 + #0], R0
        RET

; SN_TURN: R1 = 0-3 a new direction, 4 = pause
SN_TURN: ADD  R2, R1, #-4
        BRZ   SN_PAUSE
        LD    R2, [R6 + #0]
        SUB   R2, R1, R2
        AND   R2, R2, #3
        ADD   R2, R2, #-2
        BRZ   STX                 ; straight back into itself: ignored
        ST    [R6 + #1], R1
STX:    RET
; SN_PAUSE: pause or go on, and show or rub out the message
SN_PAUSE: LD  R1, [R6 + #10]
        XOR   R1, R1, #1
        ST    [R6 + #10], R1
        ADD   R1, R1, #0
        BRZ   SP1
        LD    R1, [R6 + #19]
        LD    R4, [R6 + #28]
        BR    SN_MSG
SP1:    LD    R1, [R6 + #20]      ; blank and see-through: the field shows again
        ADD   R4, R0, #0
; SN_MSG: the 40-letter message R1 in colour R4, in the middle of the screen
SN_MSG: ADD   R2, R0, #10
        ADD   R2, R2, #10         ; column 20
        ADD   R3, R0, #12         ; row 12
        ADD   R7, R0, #7
        CALL  R7                  ; TEXT
        RET
; SN_PUT: square R5 (row << 8 | column) in colour R3. Changes R1 R2 R7.
SN_PUT: LD    R7, [R6 + #21]
        AND   R1, R5, R7
        SHR   R2, R5, #8
        TILE  R1, R2, R3
        RET
; SN_LOOK: R1 = the colour of square R5 (PEEK reads its top-left pixel). Changes R2 R7.
SN_LOOK: LD   R7, [R6 + #21]
        AND   R1, R5, R7
        SHR   R2, R5, #8
        SHL   R1, R1, #2
        SHL   R2, R2, #2
        PEEK  R1, R1, R2
        RET
; SN_HEAD: the old head turns dark green, R5 becomes the new head
SN_HEAD: PUSH R5
        LD    R4, [R6 + #11]
        LD    R2, [R6 + #2]
        ADD   R4, R4, R2
        LD    R5, [R4 + #0]
        ADD   R3, R0, #2
        CALL  SN_PUT
        POP   R5
        LD    R2, [R6 + #2]
        ADD   R2, R2, #1
        LD    R7, [R6 + #12]
        AND   R2, R2, R7
        ST    [R6 + #2], R2
        LD    R4, [R6 + #11]
        ADD   R4, R4, R2
        ST    [R4 + #0], R5
        ADD   R3, R0, #10
        CALL  SN_PUT
        RET
; SN_FOOD: food (light red) on a random empty square
SN_FOOD: PUSH R5
SF1:    LD    R1, [R6 + #22]
        ADD   R7, R0, #11
        CALL  R7                  ; RANDOM 0 .. 37
        ADD   R5, R1, #1          ; column 1 .. 38
        LD    R1, [R6 + #23]
        ADD   R7, R0, #11
        CALL  R7                  ; RANDOM 0 .. 22
        ADD   R1, R1, #6          ; row 6 .. 28
        SHL   R1, R1, #8
        OR    R5, R5, R1
        CALL  SN_LOOK
        ADD   R1, R1, #0
        BRNP  SF1                 ; taken: pick another square
        ADD   R3, R0, #12
        CALL  SN_PUT
        POP   R5
        RET
; SN_SCORE: score and best on the top line; the LEDs show the score too
SN_SCORE: LD  R1, [R6 + #5]
        ADD   R7, R0, #-1
        SHL   R7, R7, #8
        ST    [R7 + #0], R1
        ADD   R2, R0, #10
        ADD   R2, R2, #10         ; column 20
        ADD   R3, R0, #0
        LD    R4, [R6 + #27]      ; yellow on blue
        ADD   R7, R0, #8
        CALL  R7                  ; NUM
        LD    R1, [R6 + #6]
        ADD   R2, R0, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #5          ; column 35
        ADD   R7, R0, #8
        CALL  R7
        RET

SN_T:   .string " SNAKE      Score:           Best:                                   Esc = back "
SN_H:   .string " W A S D or arrow keys steer, P = pause.    Buttons: S1 left, S2 right, S3 pause"
SN_GO:  .string "  GAME OVER - Enter = again, Esc = back "
SN_PA:  .string "  PAUSED - P, space or S3 to go on      "
SN_BL:  .string "                                        "
SN_U:   .string "snake: game over, score "
SN_NL:  .string "\r\n"
; =============================================================================
;  8 SAGA BASIC - a small BASIC language, written in SAGA-16 assembly
;  Registers: R6 = text pointer (the next character to read), R1 = values,
;  R2-R4 and R7 are scratch, R5 is kept by every routine that uses it.
;  Errors never jump out of nested calls (the shadow stack would object): BERROR
;  records the message and points R6 at an empty line, so everything finishes
;  normally and the statement loop stops.
; =============================================================================
APP_BASIC:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #5]
        ADD   R1, R1, #0
        BRNP  BB_AB0
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #6]
        CALL  R7
BB_AB0:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #7]
        CALL  R7
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #13]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #14]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #8]
        CALL  R7
BB_B_READY:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #0]
        ADD   R1, R1, #0
        BRZ   BB_BR1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
BB_BR1:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #10]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
BB_B_PROMPT:
        LD    R7, [R0 + #17]
        ST    [R7 + #3], R0
        LD    R7, [R0 + #17]
        ST    [R7 + #4], R0
        LD    R7, [R0 + #17]
        ST    [R7 + #9], R0
        LD    R7, [R0 + #17]
        ST    [R7 + #10], R0
        LD    R7, [R0 + #17]
        ST    [R7 + #12], R0
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #19]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #9]
        CALL  R7
        LD    R7, [R0 + #17]
        LD    R6, [R7 + #19]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        BRZ   BB_B_PROMPT            ; empty line
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #12]
        CALL  R7
        BRZ   BB_AB1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #10]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #3]
        CALL  R7
        BR    BB_B_PROMPT
BB_AB1:    CALL  BB_EXEC                ; no number: do it now
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #11]
        ADD   R1, R1, #0
        BRNP  BB_AB_BYE
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #3]
        CALL  R7
        BR    BB_B_READY
BB_AB_BYE:
        LD    R7, [R0 + #17]
        ST    [R7 + #11], R0
        LD    R7, [R0 + #17]
        ST    [R7 + #0], R0
        ADD   R1, R0, #-1
        SHL   R1, R1, #8
        ST    [R1 + #0], R0       ; LEDs off
        RET

; ---- EXEC: run statements from R6 until the line (immediate) or program ends ----
BB_EXEC:
BB_EX1:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #3]
        ADD   R1, R1, #0
        BRNP  BB_EXR
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #10]
        ADD   R1, R1, #0
        BRNP  BB_EXR
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #11]
        ADD   R1, R1, #0
        BRNP  BB_EXR
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #11]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        BRZ   BB_EXEOL
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #1]
        CMP   R1, R7
        BRZ   BB_EXCOL
        CALL  BB_STMT
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #12]
        ADD   R1, R1, #0
        BRZ   BB_EX2
        LD    R7, [R0 + #17]
        ST    [R7 + #12], R0
        BR    BB_EX1
BB_EX2:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        BRZ   BB_EX1
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #1]
        CMP   R1, R7
        BRZ   BB_EX1
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #1]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        BR    BB_EX1
BB_EXCOL:  ADD   R6, R6, #1
        BR    BB_EX1
BB_EXEOL:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #4]
        ADD   R1, R1, #0
        BRZ   BB_EXR                 ; typed line finished
        LD    R2, [R1 + #1]
        ADD   R1, R1, R2          ; the next program line
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #5]
        CMP   R1, R2
        BRZP  BB_EXR                 ; past the last line: program finished
        LD    R7, [R0 + #17]
        ST    [R7 + #4], R1
        ADD   R6, R1, #2
        BR    BB_EX1
BB_EXR:    RET

; ---- STMT: find the keyword and run its routine (the routine's RET goes back to EXEC) ----
BB_STMT:   PUSH  R5
        LD    R7, [R0 + #18]
        LD    R5, [R7 + #0]
BB_ST1:    LD    R1, [R5 + #0]
        BRZ   BB_ST_NONE
        CALL  BB_MATCHKW
        BRNP  BB_ST_HIT
        ADD   R5, R5, #2
        BR    BB_ST1
BB_ST_HIT: LD    R7, [R5 + #1]
        POP   R5
        JMP   R7
BB_ST_NONE: POP  R5
        LD    R1, [R6 + #0]
        CALL  BB_ISVARCH             ; "X = ..." without LET
        BRZ   BB_ST_ERR
        BR    BB_DO_LET
BB_ST_ERR:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #1]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET

BB_DO_LET: CALL  BB_GETVAR
        PUSH  R1
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #5]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        CALL  BB_EXPR
        POP   R2
        ST    [R2 + #0], R1
        RET

; ---- small helpers ----
; SKIPSP: R6 past spaces (changes R7 only)
BB_SKIPSP: LD    R7, [R6 + #0]
        ADD   R7, R7, #-16
        ADD   R7, R7, #-16
        BRNP  BB_SS9
        ADD   R6, R6, #1
        BR    BB_SKIPSP
BB_SS9:    RET
; MATCHKW: R1 = keyword. If the text at R6 starts with it: R6 moves past it, R1 = 1.
; Otherwise R6 stays (after spaces) and R1 = 0. Flags follow R1. Changes R2-R4.
BB_MATCHKW: PUSH R1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        POP   R1
        MOV   R3, R6
BB_MK1:    LD    R2, [R1 + #0]
        BRZ   BB_MKY
        LD    R4, [R6 + #0]
        CMP   R2, R4
        BRNP  BB_MKN
        ADD   R1, R1, #1
        ADD   R6, R6, #1
        BR    BB_MK1
BB_MKY:    ADD   R1, R0, #1
        RET
BB_MKN:    MOV   R6, R3
        ADD   R1, R0, #0
        RET
; ISDIGIT: R2 = 1 if R1 is '0'..'9' (flags follow R2)
BB_ISDIGIT:
        LD    R7, [R0 + #19]
        LD    R2, [R7 + #18]
        SUB   R2, R1, R2
        BRN   BB_ID0
        ADD   R2, R2, #-10
        BRZP  BB_ID0
        ADD   R2, R0, #1
        RET
BB_ID0:    ADD   R2, R0, #0
        RET
; ISVARCH: R2 = 1 if R1 is 'A'..'Z' or '@'
BB_ISVARCH:
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #15]
        CMP   R1, R7
        BRZ   BB_IV1
        LD    R7, [R0 + #19]
        LD    R2, [R7 + #16]
        SUB   R2, R1, R2
        BRN   BB_IV0
        ADD   R2, R2, #-13
        ADD   R2, R2, #-13
        BRZP  BB_IV0
BB_IV1:    ADD   R2, R0, #1
        RET
BB_IV0:    ADD   R2, R0, #0
        RET
; EXPECT: the next character (after spaces) must be R1
BB_EXPECT: PUSH  R1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        POP   R1
        LD    R2, [R6 + #0]
        CMP   R1, R2
        BRNP  BB_EP1
        ADD   R6, R6, #1
        RET
BB_EP1:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #1]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET
; BERROR: R1 = message. Keeps the first one, and sends R6 to an empty line.
BB_BERROR:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #3]
        ADD   R2, R2, #0
        BRNP  BB_BE9
        LD    R7, [R0 + #17]
        ST    [R7 + #3], R1
BB_BE9:
        LD    R7, [R0 + #18]
        LD    R6, [R7 + #30]
        RET
; NUMBER: read digits at R6 into R1
BB_NUMBER: ADD   R1, R0, #0
BB_NB1:    LD    R2, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R3, [R7 + #18]
        SUB   R2, R2, R3
        BRN   BB_NB9
        ADD   R3, R2, #-10
        BRZP  BB_NB9
        ADD   R3, R0, #10
        MUL   R1, R1, R3
        ADD   R1, R1, R2
        ADD   R6, R6, #1
        BR    BB_NB1
BB_NB9:    RET
; GETVAR: R1 = address of the variable at R6 (A-Z or @(index))
BB_GETVAR:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #15]
        CMP   R1, R7
        BRZ   BB_GVARR
        LD    R7, [R0 + #19]
        LD    R2, [R7 + #16]
        SUB   R2, R1, R2
        BRN   BB_GVBAD
        ADD   R3, R2, #-13
        ADD   R3, R3, #-13
        BRZP  BB_GVBAD
        ADD   R6, R6, #1
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #15]
        ADD   R1, R1, R2
        RET
BB_GVARR:  ADD   R6, R6, #1
        CALL  BB_PAREXPR
        ADD   R1, R1, #0
        BRN   BB_GVIDX
        LD    R7, [R0 + #20]
        LD    R2, [R7 + #0]
        CMP   R1, R2
        BRP   BB_GVIDX
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #16]
        ADD   R1, R1, R2
        RET
BB_GVIDX:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #9]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        BR    BB_GVDUM
BB_GVBAD:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #1]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
BB_GVDUM:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #31]
        RET

; =============================================================================
;  EXPRESSIONS:  EXPR = REL {AND|OR REL};  REL = ADD [op ADD];  ADD = MUL {+|- MUL}
;                MUL = UN {*|/|% UN};  UN = -UN | PRIM.   The value comes back in R1.
; =============================================================================
BB_EXPR:   CALL  BB_RELX
BB_EXL:    PUSH  R1
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #16]
        CALL  BB_MATCHKW
        BRNP  BB_EXAND
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #17]
        CALL  BB_MATCHKW
        BRNP  BB_EXOR
        POP   R1
        RET
BB_EXAND:  CALL  BB_RELX
        POP   R2
        AND   R1, R1, R2
        BR    BB_EXL
BB_EXOR:   CALL  BB_RELX
        POP   R2
        OR    R1, R1, R2
        BR    BB_EXL

BB_RELX:   CALL  BB_ADDX
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R2, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #5]
        CMP   R2, R7
        BRZ   BB_RLEQ
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #6]
        CMP   R2, R7
        BRZ   BB_RLLT
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #7]
        CMP   R2, R7
        BRZ   BB_RLGT
        RET
BB_RLEQ:   ADD   R6, R6, #1
        ADD   R3, R0, #1          ; 1 =
        BR    BB_RLGO
BB_RLLT:   ADD   R6, R6, #1
        LD    R2, [R6 + #0]
        ADD   R3, R0, #2          ; 2 <
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #7]
        CMP   R2, R7
        BRZ   BB_RLNE
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #5]
        CMP   R2, R7
        BRZ   BB_RLLE
        BR    BB_RLGO
BB_RLNE:   ADD   R6, R6, #1
        ADD   R3, R0, #3          ; 3 <>
        BR    BB_RLGO
BB_RLLE:   ADD   R6, R6, #1
        ADD   R3, R0, #4          ; 4 <=
        BR    BB_RLGO
BB_RLGT:   ADD   R6, R6, #1
        LD    R2, [R6 + #0]
        ADD   R3, R0, #5          ; 5 >
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #5]
        CMP   R2, R7
        BRZ   BB_RLGE
        BR    BB_RLGO
BB_RLGE:   ADD   R6, R6, #1
        ADD   R3, R0, #6          ; 6 >=
BB_RLGO:   PUSH  R1
        PUSH  R3
        CALL  BB_ADDX
        MOV   R2, R1
        POP   R3
        POP   R1
        CALL  BB_SCMP                ; R1 = -1, 0 or 1
        ADD   R4, R3, #-1
        BRZ   BB_RE_EQ
        ADD   R4, R3, #-2
        BRZ   BB_RE_LT
        ADD   R4, R3, #-3
        BRZ   BB_RE_NE
        ADD   R4, R3, #-4
        BRZ   BB_RE_LE
        ADD   R4, R3, #-5
        BRZ   BB_RE_GT
        ADD   R1, R1, #0          ; >=
        BRZP  BB_RE_T
        BR    BB_RE_F
BB_RE_EQ:  ADD   R1, R1, #0
        BRZ   BB_RE_T
        BR    BB_RE_F
BB_RE_LT:  ADD   R1, R1, #0
        BRN   BB_RE_T
        BR    BB_RE_F
BB_RE_NE:  ADD   R1, R1, #0
        BRNP  BB_RE_T
        BR    BB_RE_F
BB_RE_LE:  ADD   R1, R1, #0
        BRNZ  BB_RE_T
        BR    BB_RE_F
BB_RE_GT:  ADD   R1, R1, #0
        BRP   BB_RE_T
BB_RE_F:   ADD   R1, R0, #0
        RET
BB_RE_T:   ADD   R1, R0, #1
        RET
; SCMP: R1 = -1, 0 or 1 as R1 is below, equal to or above R2 (signed, no overflow
; trouble: different signs are decided by the sign alone). Keeps R3.
BB_SCMP:   CMP   R1, R2
        BRZ   BB_SC0
        XOR   R4, R1, R2
        BRN   BB_SCD
        SUB   R4, R1, R2
        BRN   BB_SCL
BB_SCG:    ADD   R1, R0, #1
        RET
BB_SCD:    ADD   R1, R1, #0
        BRZP  BB_SCG
BB_SCL:    ADD   R1, R0, #-1
        RET
BB_SC0:    ADD   R1, R0, #0
        RET

BB_ADDX:   CALL  BB_MULX
BB_AX1:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R2, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #10]
        CMP   R2, R7
        BRZ   BB_AXP
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #11]
        CMP   R2, R7
        BRZ   BB_AXM
        RET
BB_AXP:    ADD   R6, R6, #1
        PUSH  R1
        CALL  BB_MULX
        POP   R2
        ADD   R1, R2, R1
        BR    BB_AX1
BB_AXM:    ADD   R6, R6, #1
        PUSH  R1
        CALL  BB_MULX
        POP   R2
        SUB   R1, R2, R1
        BR    BB_AX1

BB_MULX:   CALL  BB_UNX
BB_MX1:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R2, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #12]
        CMP   R2, R7
        BRZ   BB_MXM
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #13]
        CMP   R2, R7
        BRZ   BB_MXD
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #14]
        CMP   R2, R7
        BRZ   BB_MXR
        RET
BB_MXM:    ADD   R6, R6, #1
        PUSH  R1
        CALL  BB_UNX
        POP   R2
        MUL   R1, R2, R1
        BR    BB_MX1
BB_MXD:    ADD   R6, R6, #1
        PUSH  R1
        CALL  BB_UNX
        MOV   R2, R1
        POP   R1
        CALL  BB_DIVS
        BR    BB_MX1
BB_MXR:    ADD   R6, R6, #1
        PUSH  R1
        CALL  BB_UNX
        MOV   R2, R1
        POP   R1
        CALL  BB_DIVS
        MOV   R1, R2              ; % = what is left over
        BR    BB_MX1

BB_UNX:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R2, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #11]
        CMP   R2, R7
        BRZ   BB_UXM
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #10]
        CMP   R2, R7
        BRZ   BB_UXP
        BR    BB_PRIM
BB_UXM:    ADD   R6, R6, #1
        CALL  BB_UNX
        SUB   R1, R0, R1
        RET
BB_UXP:    ADD   R6, R6, #1
        BR    BB_UNX

BB_PRIM:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #12]
        CALL  R7
        BRZ   BB_PRNOT
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #5]
        CALL  R7
        RET
BB_PRNOT:
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #8]
        CMP   R1, R7
        BRZ   BB_PRPAR
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #21]
        CALL  BB_MATCHKW
        BRNP  BB_PF_RND
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #22]
        CALL  BB_MATCHKW
        BRNP  BB_PF_ABS
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #23]
        CALL  BB_MATCHKW
        BRNP  BB_PF_KEY
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #24]
        CALL  BB_MATCHKW
        BRNP  BB_PF_POINT
        LD    R1, [R6 + #0]
        CALL  BB_ISVARCH
        BRZ   BB_PRBAD
        CALL  BB_GETVAR
        LD    R1, [R1 + #0]
        RET
BB_PRBAD:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #1]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        ADD   R1, R0, #0
        RET
BB_PRPAR:  ADD   R6, R6, #1
        CALL  BB_EXPR
        PUSH  R1
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #9]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        POP   R1
        RET
BB_PF_RND: CALL  BB_PAREXPR
        ADD   R1, R1, #0
        BRNZ  BB_PFZ
        ADD   R7, R0, #11
        CALL  R7
        RET
BB_PFZ:    ADD   R1, R0, #0
        RET
BB_PF_ABS: CALL  BB_PAREXPR
        ADD   R1, R1, #0
        BRZP  BB_PFA
        SUB   R1, R0, R1
BB_PFA:    RET
BB_PF_KEY:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #8]
        ADD   R1, R1, #0
        BRZ   BB_PFK1
        LD    R7, [R0 + #17]
        ST    [R7 + #8], R0
        RET
BB_PFK1:   ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R1, [R7 + #2]       ; KEY register: bit 15 = a key is there
        BRZP  BB_PFK0
        LD    R7, [R0 + #19]
        LD    R2, [R7 + #29]
        AND   R1, R1, R2
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #26]
        CMP   R1, R7
        BRZ   BB_PFKE
        RET
BB_PFKE:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #8]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
BB_PFK0:   ADD   R1, R0, #0
        RET
BB_PF_POINT: CALL BB_PAR2               ; POINT(x, y) = colour of that pixel
        PEEK  R1, R1, R2
        RET
; PAREXPR: ( expr ) -> R1.   PAR2: ( a , b ) -> R1, R2
BB_PAREXPR:
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #8]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        CALL  BB_EXPR
        PUSH  R1
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #9]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        POP   R1
        RET
BB_PAR2:
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #8]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        CALL  BB_ARGS2
        PUSH  R1
        PUSH  R2
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #9]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        POP   R2
        POP   R1
        RET
; ARGS2: a , b -> R1, R2.   ARGS3: a , b , c -> R1, R2, R3
BB_ARGS2:  CALL  BB_EXPR
        PUSH  R1
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #3]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        CALL  BB_EXPR
        MOV   R2, R1
        POP   R1
        RET
BB_ARGS3:  CALL  BB_ARGS2
        PUSH  R1
        PUSH  R2
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #3]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        CALL  BB_EXPR
        MOV   R3, R1
        POP   R2
        POP   R1
        RET

; DIVS: R1 / R2 -> R1 (quotient), R2 (remainder, same sign as R1). Shift and subtract.
BB_DIVS:   ADD   R2, R2, #0
        BRNP  BB_DV0
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #3]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        ADD   R1, R0, #0
        ADD   R2, R0, #0
        RET
BB_DV0:    PUSH  R5
        XOR   R7, R1, R2
        PUSH  R7                  ; sign of the answer
        PUSH  R1                  ; sign of the remainder
        ADD   R1, R1, #0
        BRZP  BB_DV1
        SUB   R1, R0, R1
BB_DV1:    ADD   R2, R2, #0
        BRZP  BB_DV2
        SUB   R2, R0, R2
BB_DV2:    MOV   R3, R1              ; bits still to bring down
        ADD   R4, R0, #0          ; remainder
        ADD   R1, R0, #0          ; quotient
        ADD   R5, R0, #15
        ADD   R5, R5, #1          ; 16 rounds
BB_DV3:    ADD   R4, R4, R4
        ADD   R3, R3, #0
        BRZP  BB_DV4
        ADD   R4, R4, #1
BB_DV4:    ADD   R3, R3, R3
        ADD   R1, R1, R1
        ADD   R4, R4, #0
        BRN   BB_DV5                 ; above 32767: certainly big enough
        CMP   R4, R2
        BRN   BB_DV6
BB_DV5:    SUB   R4, R4, R2
        ADD   R1, R1, #1
BB_DV6:    SUB   R5, R5, #1
        BRP   BB_DV3
        POP   R7
        ADD   R7, R7, #0
        BRZP  BB_DV7
        SUB   R4, R0, R4
BB_DV7:    POP   R7
        ADD   R7, R7, #0
        BRZP  BB_DV8
        SUB   R1, R0, R1
BB_DV8:    MOV   R2, R4
        POP   R5
        RET

; =============================================================================
;  STATEMENTS
; =============================================================================
BB_DO_PRINT:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        BRZ   BB_PRNL
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #1]
        CMP   R1, R7
        BRZ   BB_PRNL
BB_PR1:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #4]
        CMP   R1, R7
        BRZ   BB_PRSTR
        CALL  BB_EXPR
        CALL  BB_PRNUM
BB_PR2:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #2]
        CMP   R1, R7
        BRZ   BB_PRSEMI
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #3]
        CMP   R1, R7
        BRZ   BB_PRCOMMA
BB_PRNL:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        RET
BB_PRSTR:  ADD   R6, R6, #1
BB_PS1:    LD    R1, [R6 + #0]
        BRZ   BB_PR2
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #4]
        CMP   R1, R7
        BRZ   BB_PS2
        CALL  BB_BPUTC
        ADD   R6, R6, #1
        BR    BB_PS1
BB_PS2:    ADD   R6, R6, #1
        BR    BB_PR2
BB_PRCOMMA: ADD  R6, R6, #1          ; , = spaces up to the next column 0, 10, 20 ...
BB_PC1:
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #0]
        CALL  BB_BPUTC
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #0]
BB_PC2:    ADD   R2, R2, #-10
        BRP   BB_PC2
        BRN   BB_PC1
        BR    BB_PRMORE
BB_PRSEMI: ADD   R6, R6, #1
BB_PRMORE:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        BRZ   BB_PRX                 ; ; or , at the end: no new line
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #1]
        CMP   R1, R7
        BRZ   BB_PRX
        BR    BB_PR1
BB_PRX:    RET

BB_DO_INPUT:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #4]
        CMP   R1, R7
        BRZ   BB_IP0
        BR    BB_INV
BB_IP0:    ADD   R6, R6, #1          ; INPUT "prompt"; X
BB_IP1:    LD    R1, [R6 + #0]
        BRZ   BB_INV
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #4]
        CMP   R1, R7
        BRZ   BB_IP2
        CALL  BB_BPUTC
        ADD   R6, R6, #1
        BR    BB_IP1
BB_IP2:    ADD   R6, R6, #1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #2]
        CMP   R1, R7
        BRZ   BB_IP3
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #3]
        CMP   R1, R7
        BRZ   BB_IP3
        BR    BB_INV
BB_IP3:    ADD   R6, R6, #1
BB_INV:    CALL  BB_GETVAR
        PUSH  R1
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #28]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #22]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #9]
        CALL  R7
        PUSH  R6                  ; read the number from the typed line
        LD    R7, [R0 + #17]
        LD    R6, [R7 + #22]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #11]
        CMP   R1, R7
        BRZ   BB_INNEG
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #5]
        CALL  R7
        BR    BB_INS
BB_INNEG:  ADD   R6, R6, #1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #5]
        CALL  R7
        SUB   R1, R0, R1
BB_INS:    POP   R6
        POP   R2
        ST    [R2 + #0], R1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #3]
        CMP   R1, R7
        BRZ   BB_INMORE
        RET
BB_INMORE: ADD   R6, R6, #1
        BR    BB_INV

BB_DO_IF:  CALL  BB_EXPR
        ADD   R1, R1, #0
        BRZ   BB_DO_REM              ; false: skip the rest of the line
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #20]
        CALL  BB_MATCHKW             ; THEN is optional
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #12]
        CALL  R7
        BRZ   BB_IFS
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #5]
        CALL  R7
        BR    BB_GOLINE
BB_IFS:    ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #12], R1
        RET
BB_DO_REM: LD    R1, [R6 + #0]
        BRZ   BB_RM9
        ADD   R6, R6, #1
        BR    BB_DO_REM
BB_RM9:    RET

BB_DO_GOTO: CALL BB_EXPR
BB_GOLINE: CALL  BB_FINDLINE
        ADD   R1, R1, #0
        BRZ   BB_GTERR
        LD    R7, [R0 + #17]
        ST    [R7 + #4], R1
        ADD   R6, R1, #2
        ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #12], R1
        LD    R7, [R0 + #17]
        ST    [R7 + #9], R1
        RET
BB_GTERR:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #2]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET
BB_DO_GOSUB: CALL BB_EXPR
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #6]
        ADD   R3, R2, #-16
        BRZP  BB_GSFULL
        ADD   R3, R2, R2          ; 2 words per GOSUB: line, place in the line
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #17]
        ADD   R3, R3, R4
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #4]
        ST    [R3 + #0], R4
        ST    [R3 + #1], R6
        ADD   R2, R2, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #6], R2
        BR    BB_GOLINE
BB_GSFULL:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #7]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET
BB_DO_RETURN:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #6]
        ADD   R2, R2, #-1
        BRN   BB_RTERR
        LD    R7, [R0 + #17]
        ST    [R7 + #6], R2
        ADD   R3, R2, R2
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #17]
        ADD   R3, R3, R4
        LD    R1, [R3 + #0]
        LD    R7, [R0 + #17]
        ST    [R7 + #4], R1
        LD    R6, [R3 + #1]
        ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #12], R1
        RET
BB_RTERR:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #4]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET
; FINDLINE: R1 = line number -> R1 = its address, or 0
BB_FINDLINE:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #13]
BB_FL1:
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #5]
        CMP   R2, R3
        BRZP  BB_FL0
        LD    R3, [R2 + #0]
        CMP   R3, R1
        BRZ   BB_FLY
        LD    R3, [R2 + #1]
        ADD   R2, R2, R3
        BR    BB_FL1
BB_FLY:    MOV   R1, R2
        RET
BB_FL0:    ADD   R1, R0, #0
        RET

; FOR v = a TO b [STEP s]: a frame of 5 words: variable, limit, step, line, place
BB_DO_FOR: CALL  BB_GETVAR
        LD    R7, [R0 + #17]
        ST    [R7 + #23], R1
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #5]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        CALL  BB_EXPR
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #23]
        ST    [R2 + #0], R1
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #18]
        CALL  BB_MATCHKW
        BRNP  BB_FR1
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #1]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
BB_FR1:    CALL  BB_EXPR
        LD    R7, [R0 + #17]
        ST    [R7 + #24], R1
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #19]
        CALL  BB_MATCHKW
        BRZ   BB_FR2
        CALL  BB_EXPR
        BR    BB_FR3
BB_FR2:    ADD   R1, R0, #1
BB_FR3:
        LD    R7, [R0 + #17]
        ST    [R7 + #25], R1
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #7]
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #18]
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #23]
        ADD   R1, R0, #0
BB_FR4:    CMP   R1, R2
        BRZP  BB_FR6
        LD    R7, [R3 + #0]
        CMP   R7, R4
        BRZ   BB_FR5
        ADD   R1, R1, #1
        ADD   R3, R3, #5
        BR    BB_FR4
BB_FR5:    MOV   R2, R1
BB_FR6:    ADD   R7, R2, #-8
        BRZP  BB_FRFULL
        ST    [R3 + #0], R4
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #24]
        ST    [R3 + #1], R1
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #25]
        ST    [R3 + #2], R1
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #4]
        ST    [R3 + #3], R1
        ST    [R3 + #4], R6
        ADD   R2, R2, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #7], R2
        RET
BB_FRFULL:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #7]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET
BB_DO_NEXT:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #7]
        ADD   R2, R2, #0
        BRZ   BB_NXERR
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        CALL  BB_ISVARCH
        BRZ   BB_NX2                 ; NEXT alone: the innermost loop
        CALL  BB_GETVAR
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #7]
        ADD   R2, R2, #-1
        ADD   R4, R2, R2
        ADD   R4, R4, R4
        ADD   R4, R4, R2          ; 5 * i
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #18]
        ADD   R3, R3, R4
BB_NX1:    LD    R7, [R3 + #0]
        CMP   R7, R1
        BRZ   BB_NXF
        ADD   R2, R2, #-1
        BRN   BB_NXERR
        ADD   R3, R3, #-5
        BR    BB_NX1
BB_NXF:    ADD   R2, R2, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #7], R2
BB_NX2:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #7]
        ADD   R2, R2, #-1
        ADD   R4, R2, R2
        ADD   R4, R4, R4
        ADD   R4, R4, R2
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #18]
        ADD   R3, R3, R4          ; the frame
        LD    R1, [R3 + #0]
        LD    R4, [R1 + #0]
        LD    R7, [R3 + #2]       ; step
        ADD   R4, R4, R7
        ST    [R1 + #0], R4       ; v = v + step
        MOV   R1, R4
        LD    R2, [R3 + #1]       ; limit
        PUSH  R7
        CALL  BB_SCMP                ; keeps R3
        POP   R7
        ADD   R7, R7, #0
        BRN   BB_NXNEG
        ADD   R1, R1, #0          ; counting up: again while v <= limit
        BRP   BB_NXDONE
        BR    BB_NXLOOP
BB_NXNEG:  ADD   R1, R1, #0          ; counting down: again while v >= limit
        BRN   BB_NXDONE
BB_NXLOOP: LD    R1, [R3 + #3]
        LD    R7, [R0 + #17]
        ST    [R7 + #4], R1
        LD    R6, [R3 + #4]
        ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #12], R1
        RET
BB_NXDONE:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #7]
        ADD   R2, R2, #-1
        LD    R7, [R0 + #17]
        ST    [R7 + #7], R2
        RET
BB_NXERR:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #5]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET

BB_DO_END: ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #10], R1
        RET
BB_DO_BYE: ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #11], R1
        RET
BB_DO_RUN: CALL  BB_CLRVARS
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #13]
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #5]
        CMP   R1, R2
        BRZP  BB_RN9                 ; no program
        LD    R7, [R0 + #17]
        ST    [R7 + #4], R1
        ADD   R6, R1, #2
        ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #12], R1
        LD    R7, [R0 + #17]
        ST    [R7 + #9], R1
BB_RN9:    RET
BB_DO_NEW:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #6]
        CALL  R7
        ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #10], R1
        RET
BB_B_NEW:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #13]
        LD    R7, [R0 + #17]
        ST    [R7 + #5], R1
BB_CLRVARS:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #15]
        ADD   R2, R0, #13
        ADD   R2, R2, #13
BB_CV1:    ST    [R1 + #0], R0
        ADD   R1, R1, #1
        SUB   R2, R2, #1
        BRP   BB_CV1
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #16]
        LD    R7, [R0 + #20]
        LD    R2, [R7 + #1]
BB_CV2:    ST    [R1 + #0], R0
        ST    [R1 + #1], R0
        ST    [R1 + #2], R0
        ST    [R1 + #3], R0
        ST    [R1 + #4], R0
        ST    [R1 + #5], R0
        ST    [R1 + #6], R0
        ST    [R1 + #7], R0
        ADD   R1, R1, #8
        SUB   R2, R2, #1
        BRP   BB_CV2
        LD    R7, [R0 + #17]
        ST    [R7 + #6], R0
        LD    R7, [R0 + #17]
        ST    [R7 + #7], R0
        LD    R7, [R0 + #17]
        ST    [R7 + #8], R0
        RET

BB_DO_LIST: PUSH R5
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #12]
        CALL  R7
        ADD   R1, R0, #0
        ADD   R2, R2, #0
        BRZ   BB_LS0
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #5]
        CALL  R7
BB_LS0:
        LD    R7, [R0 + #17]
        ST    [R7 + #23], R1
        LD    R7, [R0 + #17]
        LD    R5, [R7 + #13]
BB_LS1:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #5]
        CMP   R5, R2
        BRZP  BB_LS9
        LD    R1, [R5 + #0]
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #23]
        CMP   R1, R2
        BRN   BB_LS3
        CALL  BB_PRNUM
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #0]
        CALL  BB_BPUTC
        ADD   R2, R5, #2
BB_LS2:    LD    R1, [R2 + #0]
        BRZ   BB_LS2E
        CALL  BB_BPUTC
        ADD   R2, R2, #1
        BR    BB_LS2
BB_LS2E:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #11]
        CALL  R7
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #3]
        ADD   R1, R1, #0
        BRNP  BB_LS9
BB_LS3:    LD    R1, [R5 + #1]
        ADD   R5, R5, R1
        BR    BB_LS1
BB_LS9:    POP   R5
        RET

BB_DO_COLOR: CALL BB_EXPR               ; COLOR letters [, background]
        AND   R1, R1, #15
        PUSH  R1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R2, [R6 + #0]
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #3]
        CMP   R2, R7
        BRZ   BB_CL1
        POP   R1
        LD    R7, [R0 + #17]
        ST    [R7 + #2], R1
        RET
BB_CL1:    ADD   R6, R6, #1
        CALL  BB_EXPR
        AND   R1, R1, #15
        SHL   R1, R1, #4
        POP   R2
        OR    R1, R1, R2
        LD    R7, [R0 + #17]
        ST    [R7 + #2], R1
        RET
BB_DO_LOCATE: CALL BB_ARGS2             ; LOCATE row, column
        PUSH  R1
        MOV   R1, R2
        ADD   R2, R0, #0
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #21]
        ADD   R3, R3, #-1
        CALL  BB_CLAMP
        LD    R7, [R0 + #17]
        ST    [R7 + #0], R1
        POP   R1
        ADD   R2, R0, #1
        ADD   R3, R0, #12
        ADD   R3, R3, #12
        CALL  BB_CLAMP
        LD    R7, [R0 + #17]
        ST    [R7 + #1], R1
        RET
; CLAMP: R1 kept between R2 and R3
BB_CLAMP:  CMP   R1, R2
        BRZP  BB_CM1
        MOV   R1, R2
BB_CM1:    CMP   R1, R3
        BRNZ  BB_CM2
        MOV   R1, R3
BB_CM2:    RET
BB_DO_PLOT: CALL BB_ARGS3
        PLOT  R1, R2, R3
        RET
BB_DO_TILE: CALL BB_ARGS3
        TILE  R1, R2, R3
        RET
BB_DO_WAIT: CALL BB_EXPR                ; WAIT n: n screen frames (1/60 s each)
BB_WT1:    ADD   R1, R1, #0
        BRNZ  BB_WT9
        VSYNC
        PUSH  R1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #11]
        CALL  R7
        POP   R1
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #3]
        ADD   R2, R2, #0
        BRNP  BB_WT9
        ADD   R1, R1, #-1
        BR    BB_WT1
BB_WT9:    RET
; LINE x1, y1, x2, y2, colour  (Bresenham: only adds and compares)
BB_DO_LINE: PUSH R5
        CALL  BB_ARGS2
        PUSH  R1
        PUSH  R2
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #3]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #13]
        CALL  R7
        CALL  BB_ARGS3
        LD    R7, [R0 + #17]
        ST    [R7 + #23], R1
        LD    R7, [R0 + #17]
        ST    [R7 + #24], R2
        POP   R2                  ; y1
        POP   R1                  ; x1
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #23]
        SUB   R4, R4, R1
        ADD   R5, R0, #1
        ADD   R4, R4, #0
        BRZP  BB_LN1
        SUB   R4, R0, R4
        ADD   R5, R0, #-1
BB_LN1:
        LD    R7, [R0 + #17]
        ST    [R7 + #25], R4
        LD    R7, [R0 + #17]
        ST    [R7 + #27], R5
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #24]
        SUB   R4, R4, R2
        ADD   R5, R0, #1
        ADD   R4, R4, #0
        BRZP  BB_LN2
        SUB   R4, R0, R4
        ADD   R5, R0, #-1
BB_LN2:    SUB   R4, R0, R4
        LD    R7, [R0 + #17]
        ST    [R7 + #26], R4
        LD    R7, [R0 + #17]
        ST    [R7 + #28], R5
        LD    R7, [R0 + #17]
        LD    R5, [R7 + #25]
        ADD   R4, R5, R4          ; err = dx + dy
BB_LN3:    PLOT  R1, R2, R3
        LD    R7, [R0 + #17]
        LD    R5, [R7 + #23]
        CMP   R1, R5
        BRNP  BB_LN4
        LD    R7, [R0 + #17]
        LD    R5, [R7 + #24]
        CMP   R2, R5
        BRZ   BB_LN9
BB_LN4:    ADD   R5, R4, R4          ; e2 = 2 * err
        LD    R7, [R0 + #17]
        LD    R7, [R7 + #26]
        CMP   R5, R7
        BRN   BB_LN5
        ADD   R4, R4, R7
        LD    R7, [R0 + #17]
        LD    R7, [R7 + #27]
        ADD   R1, R1, R7
BB_LN5:
        LD    R7, [R0 + #17]
        LD    R7, [R7 + #25]
        CMP   R5, R7
        BRP   BB_LN3
        ADD   R4, R4, R7
        LD    R7, [R0 + #17]
        LD    R7, [R7 + #28]
        ADD   R2, R2, R7
        BR    BB_LN3
BB_LN9:    POP   R5
        RET

BB_DO_HELP:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #27]
        BR    BB_PLIST
BB_DO_DEMO:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R1, [R6 + #0]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #12]
        CALL  R7
        BRZ   BB_DMLIST
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #5]
        CALL  R7
        ADD   R2, R1, #-1
        BRN   BB_DMLIST
        LD    R7, [R0 + #20]
        LD    R3, [R7 + #4]
        CMP   R2, R3
        BRZP  BB_DMLIST
        PUSH  R6
        PUSH  R5
        LD    R7, [R0 + #18]
        LD    R3, [R7 + #25]
        ADD   R3, R3, R2
        LD    R5, [R3 + #0]       ; the demo: a list of program lines
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #6]
        CALL  R7
BB_DM1:    LD    R6, [R5 + #0]
        BRZ   BB_DM9
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #10]
        CALL  R7
        ADD   R5, R5, #1
        BR    BB_DM1
BB_DM9:    POP   R5
        POP   R6
        LD    R7, [R0 + #20]
        LD    R1, [R7 + #6]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        RET
BB_DMLIST:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #26]
; PLIST: print a list of strings, one per line
BB_PLIST:  PUSH  R5
        MOV   R5, R1
BB_PL1:    LD    R1, [R5 + #0]
        BRZ   BB_PL9
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        ADD   R5, R5, #1
        BR    BB_PL1
BB_PL9:    POP   R5
        RET

; =============================================================================
;  PROGRAM LINES:  [number] [size] [text ...] [0]    kept in order of number
; =============================================================================
BB_ENTERLINE:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #5]
        CALL  R7
        ADD   R1, R1, #0
        BRP   BB_EL0
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #1]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET
BB_EL0:    PUSH  R5
        MOV   R5, R1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #4]
        CALL  R7
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #13]
BB_EL1:
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #5]
        CMP   R2, R3
        BRZP  BB_EL3
        LD    R3, [R2 + #0]
        CMP   R3, R5
        BRZP  BB_EL2
        LD    R3, [R2 + #1]
        ADD   R2, R2, R3
        BR    BB_EL1
BB_EL2:    BRNP  BB_EL3                 ; (flags of the CMP above) a bigger number: insert here
        LD    R3, [R2 + #1]       ; the same number: remove the old line
        PUSH  R2
        PUSH  R3
        ADD   R1, R2, R3
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #5]
        CALL  BB_MOVEDN
        POP   R3
        POP   R2
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #5]
        SUB   R4, R4, R3
        LD    R7, [R0 + #17]
        ST    [R7 + #5], R4
BB_EL3:    LD    R1, [R6 + #0]
        BRZ   BB_EL9                 ; just a number: the line is gone
        MOV   R3, R6
BB_EL4:    LD    R1, [R3 + #0]
        BRZ   BB_EL5
        ADD   R3, R3, #1
        BR    BB_EL4
BB_EL5:    SUB   R3, R3, R6
        ADD   R3, R3, #3          ; number, size, text, 0
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #5]
        ADD   R1, R4, R3
        LD    R7, [R0 + #17]
        LD    R7, [R7 + #14]
        CMP   R1, R7
        BRP   BB_ELMEM
        PUSH  R2
        PUSH  R3
        LD    R7, [R0 + #17]
        ST    [R7 + #5], R1
        CALL  BB_MOVEUP              ; make room
        POP   R3
        POP   R2
        ST    [R2 + #0], R5
        ST    [R2 + #1], R3
        ADD   R2, R2, #2
BB_EL6:    LD    R1, [R6 + #0]
        ST    [R2 + #0], R1
        ADD   R1, R1, #0
        BRZ   BB_EL9
        ADD   R2, R2, #1
        ADD   R6, R6, #1
        BR    BB_EL6
BB_ELMEM:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #6]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
BB_EL9:    POP   R5
        RET
; MOVEDN: copy [R1, R4) to R2 onwards (R2 < R1)
BB_MOVEDN: CMP   R1, R4
        BRZP  BB_MD9
        LD    R7, [R1 + #0]
        ST    [R2 + #0], R7
        ADD   R1, R1, #1
        ADD   R2, R2, #1
        BR    BB_MOVEDN
BB_MD9:    RET
; MOVEUP: move [R2, R4) up by R3 words, last word first
BB_MOVEUP: ADD   R4, R4, #-1
BB_MU1:    CMP   R4, R2
        BRN   BB_MU9
        LD    R7, [R4 + #0]
        ADD   R1, R4, R3
        ST    [R1 + #0], R7
        ADD   R4, R4, #-1
        BR    BB_MU1
BB_MU9:    RET

; =============================================================================
;  THE CONSOLE: text rows 1-24 under the title bar, scrolling up
; =============================================================================
; BPUTC: print character R1 (13 = new line). Keeps R1-R6.
BB_BPUTC:  PUSH  R2
        PUSH  R3
        PUSH  R4
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #27]
        CMP   R1, R7
        BRZ   BB_BPNL
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #0]
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #1]
        LD    R7, [R0 + #17]
        LD    R4, [R7 + #2]
        ADD   R7, R0, #6
        CALL  R7
        ADD   R2, R2, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #0], R2
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #21]
        CMP   R2, R3
        BRN   BB_BP9
BB_BPNL:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
BB_BP9:    POP   R4
        POP   R3
        POP   R2
        RET
; BNL: new line; scrolls at the bottom. Keeps R1-R6.
BB_BNL:    PUSH  R1
        PUSH  R2
        LD    R7, [R0 + #17]
        ST    [R7 + #0], R0
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #1]
        ADD   R1, R1, #1
        ADD   R2, R1, #-12
        ADD   R2, R2, #-13
        BRN   BB_BN1
        CALL  BB_BSCROLL
        ADD   R1, R0, #12
        ADD   R1, R1, #12
BB_BN1:
        LD    R7, [R0 + #17]
        ST    [R7 + #1], R1
        POP   R2
        POP   R1
        RET
; BSCROLL: rows 2-24 move up to rows 1-23; row 24 is cleared. Keeps R1-R6.
BB_BSCROLL: PUSH R1
        PUSH  R2
        PUSH  R3
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #20]
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #21]
        ADD   R1, R1, R3          ; to:   row 1
        ADD   R2, R1, R3          ; from: row 2
        LD    R7, [R0 + #20]
        LD    R3, [R7 + #2]
BB_SCR1:   LD    R7, [R2 + #0]
        ST    [R1 + #0], R7
        LD    R7, [R2 + #1]
        ST    [R1 + #1], R7
        LD    R7, [R2 + #2]
        ST    [R1 + #2], R7
        LD    R7, [R2 + #3]
        ST    [R1 + #3], R7
        LD    R7, [R2 + #4]
        ST    [R1 + #4], R7
        LD    R7, [R2 + #5]
        ST    [R1 + #5], R7
        LD    R7, [R2 + #6]
        ST    [R1 + #6], R7
        LD    R7, [R2 + #7]
        ST    [R1 + #7], R7
        ADD   R1, R1, #8
        ADD   R2, R2, #8
        SUB   R3, R3, #1
        BRP   BB_SCR1
        ADD   R3, R0, #10         ; row 24 = empty
BB_SCR2:   ST    [R1 + #0], R0
        ST    [R1 + #1], R0
        ST    [R1 + #2], R0
        ST    [R1 + #3], R0
        ST    [R1 + #4], R0
        ST    [R1 + #5], R0
        ST    [R1 + #6], R0
        ST    [R1 + #7], R0
        ADD   R1, R1, #8
        SUB   R3, R3, #1
        BRP   BB_SCR2
        POP   R3
        POP   R2
        POP   R1
        RET
; BPUTS: print the string at R1
BB_BPUTS:  PUSH  R5
        MOV   R5, R1
BB_BS1:    LD    R1, [R5 + #0]
        BRZ   BB_BS9
        CALL  BB_BPUTC
        ADD   R5, R5, #1
        BR    BB_BS1
BB_BS9:    POP   R5
        RET
; PRNUM: print R1 as a signed number
BB_PRNUM:  PUSH  R5
        ADD   R1, R1, #0
        BRZP  BB_PN1
        PUSH  R1
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #11]
        CALL  BB_BPUTC
        POP   R1
        SUB   R1, R0, R1
        BRZP  BB_PN1
        LD    R7, [R0 + #20]
        LD    R1, [R7 + #5]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        POP   R5
        RET
BB_PN1:    MOV   R5, R1
        LD    R7, [R0 + #18]
        LD    R3, [R7 + #29]
        ADD   R4, R0, #0          ; becomes non-zero after the first digit
BB_PN2:    LD    R2, [R3 + #0]
        BRZ   BB_PN9
        ADD   R1, R0, #0
BB_PN3:    CMP   R5, R2
        BRN   BB_PN4
        SUB   R5, R5, R2
        ADD   R1, R1, #1
        BR    BB_PN3
BB_PN4:    ADD   R4, R4, R1
        BRNP  BB_PN5
        ADD   R7, R2, #-1         ; the ones digit is always printed
        BRNP  BB_PN6
BB_PN5:
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #18]
        ADD   R1, R1, R7
        CALL  BB_BPUTC
BB_PN6:    ADD   R3, R3, #1
        BR    BB_PN2
BB_PN9:    POP   R5
        RET
; B_CLS: clear both layers, draw the title bar, cursor to row 1
BB_B_CLS:  CLS   R0
        ADD   R7, R0, #13
        CALL  R7
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #12]
        ADD   R2, R0, #0
        ADD   R3, R0, #0
        LD    R7, [R0 + #20]
        LD    R4, [R7 + #7]
        ADD   R7, R0, #7
        CALL  R7
        LD    R7, [R0 + #17]
        ST    [R7 + #0], R0
        ADD   R1, R0, #1
        LD    R7, [R0 + #17]
        ST    [R7 + #1], R1
        RET
BB_B_FREE:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #14]
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #5]
        SUB   R1, R1, R2
        CALL  BB_PRNUM
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #15]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        RET
; BRKCHK: look at the keyboard: Esc = stop, any other key is kept for KEY
BB_BRKCHK: ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R1, [R7 + #2]
        BRZP  BB_BK9
        LD    R7, [R0 + #19]
        LD    R2, [R7 + #29]
        AND   R1, R1, R2
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #26]
        CMP   R1, R7
        BRZ   BB_BKESC
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #8]
        ADD   R2, R2, #0
        BRNP  BB_BK9
        LD    R7, [R0 + #17]
        ST    [R7 + #8], R1
BB_BK9:    RET
BB_BKESC:
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #8]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        RET
; REPORT: print the error (in light red), with its line number if a program ran
BB_REPORT:
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #3]
        ADD   R1, R1, #0
        BRZ   BB_RP9
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #0]
        ADD   R2, R2, #0
        BRZ   BB_RP1
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
BB_RP1:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #2]
        PUSH  R2
        ADD   R2, R0, #12
        LD    R7, [R0 + #17]
        ST    [R7 + #2], R2
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #3]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #4]
        ADD   R1, R1, #0
        BRZ   BB_RP2
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #11]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #2]
        CALL  R7
        LD    R7, [R0 + #17]
        LD    R1, [R7 + #4]
        LD    R1, [R1 + #0]
        CALL  BB_PRNUM
BB_RP2:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        POP   R2
        LD    R7, [R0 + #17]
        ST    [R7 + #2], R2
        LD    R7, [R0 + #17]
        ST    [R7 + #3], R0
BB_RP9:    RET
; GETLINE: type a line into the buffer R1 (Enter ends, Backspace works).
; Letters become capitals, except inside "quotes". R1 = length. Keeps R6.
BB_GETLINE: PUSH R5
        PUSH  R6
        MOV   R6, R1
        ADD   R5, R0, #0
BB_GL1:
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #22]
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #0]
        LD    R7, [R0 + #17]
        LD    R3, [R7 + #1]
        ADD   R4, R0, #14
        ADD   R7, R0, #6
        CALL  R7
        ADD   R7, R0, #10
        CALL  R7
        PUSH  R1
        LD    R7, [R0 + #19]
        LD    R1, [R7 + #0]
        ADD   R4, R0, #0
        ADD   R7, R0, #6
        CALL  R7
        POP   R1
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #27]
        CMP   R1, R7
        BRZ   BB_GLEND
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #28]
        CMP   R1, R7
        BRZ   BB_GLBS
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #26]
        CMP   R1, R7
        BRZ   BB_GLESC
        LD    R7, [R0 + #19]
        LD    R2, [R7 + #0]
        CMP   R1, R2
        BRN   BB_GL1                 ; other control keys: ignored
        LD    R7, [R0 + #19]
        LD    R2, [R7 + #25]
        CMP   R1, R2
        BRP   BB_GL1
        LD    R7, [R0 + #20]
        LD    R2, [R7 + #3]
        CMP   R5, R2
        BRZP  BB_GL1                 ; line full
        ADD   R2, R6, R5
        ST    [R2 + #0], R1
        ADD   R5, R5, #1
        CALL  BB_BPUTC
        BR    BB_GL1
BB_GLBS:   ADD   R5, R5, #0
        BRZ   BB_GL1
        ADD   R5, R5, #-1
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #0]
        ADD   R2, R2, #-1
        BRN   BB_GL1
        LD    R7, [R0 + #17]
        ST    [R7 + #0], R2
        BR    BB_GL1
BB_GLESC:
        LD    R7, [R0 + #17]
        LD    R2, [R7 + #9]
        ADD   R2, R2, #0
        BRZ   BB_GL1                 ; Esc at the Ready prompt: nothing
        PUSH  R6
        LD    R7, [R0 + #18]
        LD    R1, [R7 + #8]
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #1]
        CALL  R7
        POP   R6
BB_GLEND:  ADD   R2, R6, R5
        ST    [R2 + #0], R0
        MOV   R2, R6
        ADD   R3, R0, #0          ; 1 = inside quotes
BB_GU1:    LD    R1, [R2 + #0]
        BRZ   BB_GU9
        LD    R7, [R0 + #19]
        LD    R7, [R7 + #4]
        CMP   R1, R7
        BRZ   BB_GUQ
        ADD   R3, R3, #0
        BRNP  BB_GU2
        LD    R7, [R0 + #19]
        LD    R4, [R7 + #23]
        CMP   R1, R4
        BRN   BB_GU2
        LD    R7, [R0 + #19]
        LD    R4, [R7 + #24]
        CMP   R1, R4
        BRP   BB_GU2
        ADD   R1, R1, #-16
        ADD   R1, R1, #-16
        ST    [R2 + #0], R1
        BR    BB_GU2
BB_GUQ:    XOR   R3, R3, #1
BB_GU2:    ADD   R2, R2, #1
        BR    BB_GU1
BB_GU9:
        LD    R7, [R0 + #21]
        LD    R7, [R7 + #0]
        CALL  R7
        MOV   R1, R5
        POP   R6
        POP   R5
        RET


; ---- SAGA BASIC data ----
BV:     .word 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 14848, 24576, 14592, 24576, 14624, 14656, 14336, 40960, 80, 14464, 0, 0, 0, 0, 0, 0   ; variables (see os_basic.py)
BV_DUMMY: .word 0
BV_SPARE: .word 0
BV_EOL0: .word 0          ; always 0: an empty line
BK:     .word KWTAB, M_SYNTAX, M_NOLINE, M_DIV0, M_RETURN, M_NEXT, M_MEM, M_STACK, M_BREAK, M_INDEX, S_READY, S_IN, S_TITLE, S_HELLO1, S_HELLO2, S_FREE, KW_AND, KW_OR, KW_TO, KW_STEP, KW_THEN, KW_RND, KW_ABS, KW_KEY, KW_POINT, DEMOS, DEMOLIST, HELPLIST, S_Q, POW10, BV_EOL0, BV_DUMMY
BVEC:   .word BB_BNL, BB_BERROR, BB_BPUTS, BB_REPORT, BB_SKIPSP, BB_NUMBER, BB_B_NEW, BB_B_CLS, BB_B_FREE, BB_GETLINE, BB_ENTERLINE, BB_BRKCHK, BB_ISDIGIT, BB_EXPECT   ; far calls
BX:     .word 1023, 128, 230, 78, 6, S_32768, S_DEMOLD, 0x1F
BC:     .word 32, 58, 59, 44, 34, 61, 60, 62, 40, 41, 43, 45, 42, 47, 37, 64, 65, 90, 48, 57, 39, 63, 95, 97, 122, 126, 27, 13, 8, 255, 10, 32768   ; characters
KWS0:     .string "PRINT"
KWS1:     .string "?"
KWS2:     .string "IF"
KWS3:     .string "GOTO"
KWS4:     .string "GOSUB"
KWS5:     .string "LET"
KWS6:     .string "FOR"
KWS7:     .string "NEXT"
KWS8:     .string "RETURN"
KWS9:     .string "PLOT"
KWS10:    .string "LINE"
KWS11:    .string "TILE"
KWS12:    .string "WAIT"
KWS13:    .string "COLOR"
KWS14:    .string "LOCATE"
KWS15:    .string "CLS"
KWS16:    .string "INPUT"
KWS17:    .string "REM"
KWS18:    .string "'"
KWS19:    .string "END"
KWS20:    .string "RUN"
KWS21:    .string "LIST"
KWS22:    .string "NEW"
KWS23:    .string "DEMO"
KWS24:    .string "HELP"
KWS25:    .string "BYE"
KWTAB:  .word KWS0, BB_DO_PRINT, KWS1, BB_DO_PRINT, KWS2, BB_DO_IF, KWS3, BB_DO_GOTO, KWS4, BB_DO_GOSUB, KWS5, BB_DO_LET, KWS6, BB_DO_FOR, KWS7, BB_DO_NEXT, KWS8, BB_DO_RETURN, KWS9, BB_DO_PLOT, KWS10, BB_DO_LINE, KWS11, BB_DO_TILE, KWS12, BB_DO_WAIT, KWS13, BB_DO_COLOR, KWS14, BB_DO_LOCATE, KWS15, BB_B_CLS, KWS16, BB_DO_INPUT, KWS17, BB_DO_REM, KWS18, BB_DO_REM, KWS19, BB_DO_END, KWS20, BB_DO_RUN, KWS21, BB_DO_LIST, KWS22, BB_DO_NEW, KWS23, BB_DO_DEMO, KWS24, BB_DO_HELP, KWS25, BB_DO_BYE, 0
KW_AND:   .string "AND"
KW_OR:    .string "OR"
KW_TO:    .string "TO"
KW_STEP:  .string "STEP"
KW_THEN:  .string "THEN"
KW_RND:   .string "RND"
KW_ABS:   .string "ABS"
KW_KEY:   .string "KEY"
KW_POINT: .string "POINT"
M_SYNTAX: .string "?SYNTAX ERROR"
M_NOLINE: .string "?NO SUCH LINE"
M_DIV0:   .string "?DIVISION BY ZERO"
M_RETURN: .string "?RETURN WITHOUT GOSUB"
M_NEXT:   .string "?NEXT WITHOUT FOR"
M_MEM:    .string "?OUT OF MEMORY"
M_STACK:  .string "?TOO MANY GOSUB/FOR"
M_BREAK:  .string "BREAK"
M_INDEX:  .string "?BAD INDEX FOR @()"
S_READY:  .string "Ready"
S_IN:     .string " IN "
S_Q:      .string "? "
S_32768:  .string "32768"
S_FREE:   .string " words free for your program"
S_DEMOLD: .string "Demo loaded.  Type LIST to see it, RUN to start it (Esc stops it)."
S_HELLO1: .string "SAGA BASIC 1.0 for the SAGA-16 computer.  Whole numbers, A-Z, @(0..1023)."
S_HELLO2: .string "Type HELP for the commands, DEMO for example programs, BYE to go back."
S_TITLE:  .string " SAGA BASIC                                   Esc stops a program    BYE = menu "
HLP0:     .string "Lines:  10 PRINT \"HI\"  stores a line;  10 alone deletes it"
HLP1:     .string "Commands:   RUN   LIST [line]   NEW   DEMO [n]   HELP   BYE        Esc = stop"
HLP2:     .string "Statements: PRINT (or ?)  LET  INPUT  IF..THEN  GOTO  GOSUB  RETURN  END  REM"
HLP3:     .string "            FOR v=a TO b STEP s .. NEXT v   CLS   COLOR f,b   LOCATE row,col"
HLP4:     .string "            WAIT frames (60 = 1 second)   Several statements on a line:  A=1:B=2"
HLP5:     .string "Graphics:   PLOT x,y,c   LINE x1,y1,x2,y2,c   TILE x,y,c    (160 x 120, c 0-15)"
HLP6:     .string "Functions:  RND(n)  ABS(n)  KEY  POINT(x,y)     Arrow keys: KEY = 30 31 29 28"
HLP7:     .string "Operators:  + - * / %   = <> < > <= >=   AND OR"
HELPLIST: .word HLP0, HLP1, HLP2, HLP3, HLP4, HLP5, HLP6, HLP7, 0
D0L0:     .string "10 REM HELLO FROM SAGA BASIC"
D0L1:     .string "20 CLS"
D0L2:     .string "30 FOR I=1 TO 15"
D0L3:     .string "40 COLOR I"
D0L4:     .string "50 PRINT \"Hello from the SAGA-16 computer!   This is line \";I"
D0L5:     .string "60 NEXT I"
D0L6:     .string "70 COLOR 7"
D0T:   .word D0L0, D0L1, D0L2, D0L3, D0L4, D0L5, D0L6, 0
D1L0:     .string "10 REM STRING ART: STRAIGHT LINES MAKE A CURVE"
D1L1:     .string "20 CLS"
D1L2:     .string "30 FOR I=0 TO 120 STEP 5"
D1L3:     .string "40 C=I/10%7+9"
D1L4:     .string "50 LINE 0,I,I*159/120,119,C"
D1L5:     .string "60 LINE 159,119-I,159-I*159/120,0,C"
D1L6:     .string "70 NEXT I"
D1L7:     .string "80 LOCATE 23,2:COLOR 15,1:PRINT \" Drawn by our CPU, line by line \";:COLOR 7"
D1T:   .word D1L0, D1L1, D1L2, D1L3, D1L4, D1L5, D1L6, D1L7, 0
D2L0:     .string "10 REM A BOUNCING BALL - PRESS ESC TO STOP"
D2L1:     .string "20 CLS:X=20:Y=30:A=2:B=1"
D2L2:     .string "30 LINE 0,0,159,0,8:LINE 0,119,159,119,8:LINE 0,0,0,119,8:LINE 159,0,159,119,8"
D2L3:     .string "40 TILE X/4,Y/4,0"
D2L4:     .string "50 X=X+A:Y=Y+B"
D2L5:     .string "60 IF X<2 OR X>156 THEN A=-A"
D2L6:     .string "70 IF Y<2 OR Y>116 THEN B=-B"
D2L7:     .string "80 TILE X/4,Y/4,14"
D2L8:     .string "90 WAIT 2"
D2L9:     .string "100 GOTO 40"
D2T:   .word D2L0, D2L1, D2L2, D2L3, D2L4, D2L5, D2L6, D2L7, D2L8, D2L9, 0
D3L0:     .string "10 REM PRIME NUMBERS BELOW 1000"
D3L1:     .string "20 CLS:C=0"
D3L2:     .string "30 FOR N=2 TO 999"
D3L3:     .string "40 FOR D=2 TO N"
D3L4:     .string "50 IF D*D>N THEN PRINT N;\" \";:C=C+1:GOTO 80"
D3L5:     .string "60 IF N%D=0 THEN GOTO 80"
D3L6:     .string "70 NEXT D"
D3L7:     .string "80 NEXT N"
D3L8:     .string "90 PRINT:PRINT C;\" primes found\""
D3T:   .word D3L0, D3L1, D3L2, D3L3, D3L4, D3L5, D3L6, D3L7, D3L8, 0
D4L0:     .string "10 REM GUESS THE NUMBER"
D4L1:     .string "20 N=RND(100)+1:T=0"
D4L2:     .string "30 PRINT \"I am thinking of a number from 1 to 100.\""
D4L3:     .string "40 INPUT \"Your guess\";G"
D4L4:     .string "50 T=T+1"
D4L5:     .string "60 IF G<N THEN PRINT \"Higher!\":GOTO 40"
D4L6:     .string "70 IF G>N THEN PRINT \"Lower!\":GOTO 40"
D4L7:     .string "80 PRINT \"Yes! You found it in \";T;\" guesses.\""
D4T:   .word D4L0, D4L1, D4L2, D4L3, D4L4, D4L5, D4L6, D4L7, 0
D5L0:     .string "10 REM SKETCH: ARROWS MOVE, 1-9 COLOUR, C CLEARS"
D5L1:     .string "20 CLS:X=80:Y=60:C=14"
D5L2:     .string "30 PRINT \"Arrow keys move, 1-9 change colour, C clears, Esc stops\""
D5L3:     .string "40 PLOT X,Y,C"
D5L4:     .string "50 K=KEY"
D5L5:     .string "60 IF K=30 AND Y>0 THEN Y=Y-1"
D5L6:     .string "70 IF K=31 AND Y<119 THEN Y=Y+1"
D5L7:     .string "80 IF K=29 AND X>0 THEN X=X-1"
D5L8:     .string "90 IF K=28 AND X<159 THEN X=X+1"
D5L9:     .string "100 IF K>48 AND K<58 THEN C=K-48"
D5L10:    .string "110 IF K=67 OR K=99 THEN GOTO 20"
D5L11:    .string "120 GOTO 40"
D5T:   .word D5L0, D5L1, D5L2, D5L3, D5L4, D5L5, D5L6, D5L7, D5L8, D5L9, D5L10, D5L11, 0
DN0:      .string "  DEMO 1   Hello    colours and a FOR loop"
DN1:      .string "  DEMO 2   Lines    string art with LINE"
DN2:      .string "  DEMO 3   Bounce   a ball that bounces (Esc stops)"
DN3:      .string "  DEMO 4   Primes   number crunching"
DN4:      .string "  DEMO 5   Guess    guess the number (INPUT, RND)"
DN5:      .string "  DEMO 6   Sketch   draw with the arrow keys"
DEMOS:  .word D0T, D1T, D2T, D3T, D4T, D5T
DEMOLIST: .word DN0, DN1, DN2, DN3, DN4, DN5, 0

; ---- 9 XGFX RACE: plain code (left) and XGFX (right) draw the same pictures ----
; R6 points at RV the whole time. Each side: scene (0 squares, 1 pattern, 2 stars,
; 3 = done), row, time used (units of 256 cycles + the rest), done.
XR_RV:     .word 0, 0, 0, 0, 0       ;  0-4  plain:  scene, row, time/256, time%256, done
        .word 0, 0, 0, 0, 0       ;  5-9  XGFX:   scene, row, time/256, time%256, done
        .word 0                   ; 10    the plain side's copy of the RAND circuit
        .word 0x8000, 40, 0xB400, 0x1111, 0, 160, 0    ; 11 screen, 12 words/row, 13 taps, 14, 15 t0, 16, 17 row address
        .word 30, 120, 80, XR_RACE_L, 0x00FF, 63, 31, 0x5E, XR_RSTAB   ; 18-26
APP_RACE: LEA R6, XR_RV
        ADD   R1, R0, #0
XR_RA0:    ADD   R2, R6, R1          ; both sides back to the start
        ST    [R2 + #0], R0
        ADD   R1, R1, #1
        ADD   R7, R1, #-10
        BRN   XR_RA0
        RAND  R1                  ; where the RAND circuit is now:
        ST    [R6 + #10], R1      ; the plain side starts its copy from the same number
        CLS   R0
        PUSH  R6
        LD    R6, [R6 + #21]      ; the headings
        LD    R7, [R0 + #15]      ; DRAWLIST
        CALL  R7
        POP   R6
        CALL  XR_RC_SHOW
XR_RC_LOOP: LD   R1, [R6 + #4]       ; plain done?
        LD    R2, [R6 + #9]       ; XGFX done?
        AND   R3, R1, R2
        BRZ   XR_RC_GO
        CALL  XR_RC_END              ; both finished: results (it waits for a key)
        RET
XR_RC_GO:
        ADD   R1, R1, #0
        BRNP  XR_RC_X                ; only XGFX still drawing
        ADD   R2, R2, #0
        BRNP  XR_RC_P                ; only plain still drawing
        LD    R1, [R6 + #2]
        LD    R2, [R6 + #7]
        CMP   R1, R2
        BRP   XR_RC_X                ; plain has used more time: XGFX's turn
XR_RC_P:   CALL  XR_RC_T0
        CALL  XR_PL_UNIT
        ADD   R5, R0, #2
        CALL  XR_RC_T1               ; add the time to the plain side
        ADD   R5, R0, #0
        CALL  XR_RC_ADV
        BR    XR_RC_NEXT
XR_RC_X:   CALL  XR_RC_T0
        CALL  XR_XG_UNIT
        ADD   R5, R0, #7
        CALL  XR_RC_T1               ; add the time to the XGFX side
        ADD   R5, R0, #5
        CALL  XR_RC_ADV
XR_RC_NEXT: CALL XR_RC_SHOW
        VSYNC                     ; slow motion: one piece of work per screen frame
        BR    XR_RC_LOOP             ; (the waiting is not counted in either side's time)

; RC_T0: remember the cycle counter.  RC_T1: add the time since then to side R5 (2 or 7)
XR_RC_T0:  ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R7, [R7 + #4]       ; CYC_LO
        ST    [R6 + #15], R7
        RET
XR_RC_T1:  ADD   R7, R0, #-1
        SHL   R7, R7, #8
        LD    R1, [R7 + #4]
        LD    R2, [R6 + #15]
        SUB   R1, R1, R2          ; cycles used (fewer than 65536)
        ADD   R4, R6, R5
        SHR   R2, R1, #8
        LD    R3, [R4 + #0]
        ADD   R3, R3, R2
        ST    [R4 + #0], R3
        LD    R2, [R6 + #22]      ; 255
        AND   R1, R1, R2
        LD    R3, [R4 + #1]
        ADD   R3, R3, R1
        ADD   R2, R2, #1          ; 256
        CMP   R3, R2
        BRN   XR_T1A
        SUB   R3, R3, R2
        LD    R1, [R4 + #0]
        ADD   R1, R1, #1
        ST    [R4 + #0], R1
XR_T1A:    ST    [R4 + #1], R3
        RET
; RC_ADV: side R5 (0 or 5) moves to its next row / next scene
XR_RC_ADV: ADD   R4, R6, R5
        LD    R1, [R4 + #1]
        ADD   R1, R1, #1
        ST    [R4 + #1], R1
        LD    R2, [R4 + #0]
        LD    R3, [R6 + #18]      ; 30 rows of squares, 30 groups of stars
        ADD   R7, R2, #-1
        BRNP  XR_AD1
        LD    R3, [R6 + #19]      ; 120 pixel rows
XR_AD1:    CMP   R1, R3
        BRN   XR_AD9
        ST    [R4 + #1], R0
        ADD   R2, R2, #1
        ST    [R4 + #0], R2
        ADD   R7, R2, #-3
        BRNP  XR_AD9
        ADD   R7, R0, #1
        ST    [R4 + #4], R7       ; all three pictures drawn
XR_AD9:    RET

; ---------------- the plain side: ordinary instructions only ----------------
XR_PL_UNIT: LD   R1, [R6 + #0]
        BRZ   XR_PL_TILES
        ADD   R2, R1, #-1
        BRZ   XR_PL_PAT
        BR    XR_PL_STARS
; one row of 20 squares (4 x 4): each square is 4 words, the colour in all 4 pixels
XR_PL_TILES: LD  R2, [R6 + #1]       ; square row
        LD    R7, [R6 + #16]
        MUL   R5, R2, R7          ; row * 160 words
        LD    R7, [R6 + #11]
        ADD   R5, R5, R7
        ADD   R1, R0, #0
XR_PT1:    ADD   R3, R1, R2
        AND   R3, R3, #1
        SHL   R3, R3, #3
        ADD   R3, R3, #1          ; colour 1 or 9
        LD    R7, [R6 + #14]
        MUL   R3, R3, R7          ; c c c c (4 pixels)
        ADD   R4, R5, R1
        LD    R7, [R6 + #12]      ; 40 words to the next pixel row
        ST    [R4 + #0], R3
        ADD   R4, R4, R7
        ST    [R4 + #0], R3
        ADD   R4, R4, R7
        ST    [R4 + #0], R3
        ADD   R4, R4, R7
        ST    [R4 + #0], R3
        ADD   R1, R1, #1
        ADD   R7, R0, #10
        ADD   R7, R7, #10
        CMP   R1, R7
        BRN   XR_PT1
        RET
; one row of 80 pixels, colour = ((x XOR y) / 4) % 8, each pixel read-change-write
XR_PL_PAT: LD    R2, [R6 + #1]       ; y
        LD    R7, [R6 + #12]
        MUL   R5, R2, R7
        LD    R7, [R6 + #11]
        ADD   R5, R5, R7
        ST    [R6 + #17], R5      ; address of the row
        ADD   R1, R0, #0          ; x
XR_PP1:    XOR   R3, R1, R2
        SHR   R3, R3, #2
        AND   R3, R3, #7          ; the 8 dark colours (the stars are bright)
        SHR   R4, R1, #2          ; --- plain PLOT (x R1, colour R3) ---
        LD    R7, [R6 + #17]
        ADD   R4, R4, R7          ; the word with this pixel
        AND   R7, R1, #3
        SHL   R7, R7, #2
        SUB   R7, R0, R7
        ADD   R7, R7, #12         ; shift = 12 - (x % 4) * 4
        SHL   R3, R3, R7
        ADD   R5, R0, #15
        SHL   R5, R5, R7
        NOT   R5, R5              ; mask: every pixel but this one
        LD    R7, [R4 + #0]
        AND   R7, R7, R5
        OR    R7, R7, R3
        ST    [R4 + #0], R7       ; --- end of plain PLOT ---
        ADD   R1, R1, #1
        LD    R7, [R6 + #20]      ; 80
        CMP   R1, R7
        BRN   XR_PP1
        RET
; 20 stars: the random-number circuit done in software, then a plain PLOT
XR_PL_STARS: ADD R5, R0, #15
        ADD   R5, R5, #5
XR_PS1:    LD    R1, [R6 + #10]      ; LFSR step 1
        AND   R7, R1, #1
        SHR   R1, R1, #1
        ADD   R7, R7, #0
        BRZ   XR_PS2
        LD    R7, [R6 + #13]
        XOR   R1, R1, R7
XR_PS2:    MOV   R2, R1              ; LFSR step 2
        AND   R7, R2, #1
        SHR   R2, R2, #1
        ADD   R7, R7, #0
        BRZ   XR_PS3
        LD    R7, [R6 + #13]
        XOR   R2, R2, R7
XR_PS3:    ST    [R6 + #10], R2
        LD    R7, [R6 + #23]      ; 63
        AND   R3, R1, R7
        ADD   R3, R3, #8          ; x = 8 .. 71
        AND   R4, R2, R7
        SHR   R7, R2, #8
        LD    R2, [R6 + #24]      ; 31
        AND   R7, R7, R2
        ADD   R4, R4, R7
        ADD   R4, R4, #8          ; y = 8 .. 102
        SHR   R1, R1, #8
        AND   R1, R1, #7
        ADD   R1, R1, #8          ; colour 8 .. 15
        LD    R7, [R6 + #12]      ; --- plain PLOT (x R3, y R4, colour R1) ---
        MUL   R2, R4, R7
        SHR   R7, R3, #2
        ADD   R2, R2, R7
        LD    R7, [R6 + #11]
        ADD   R2, R2, R7
        AND   R7, R3, #3
        SHL   R7, R7, #2
        SUB   R7, R0, R7
        ADD   R7, R7, #12
        SHL   R1, R1, R7
        ADD   R3, R0, #15
        SHL   R3, R3, R7
        NOT   R3, R3
        LD    R7, [R2 + #0]
        AND   R7, R7, R3
        OR    R7, R7, R1
        ST    [R2 + #0], R7       ; --- end of plain PLOT ---
        SUB   R5, R5, #1
        BRP   XR_PS1
        RET

; ---------------- the XGFX side: the same work with TILE, PLOT and RAND ----------------
XR_XG_UNIT: LD   R1, [R6 + #5]
        BRZ   XR_XG_TILES
        ADD   R2, R1, #-1
        BRZ   XR_XG_PAT
        BR    XR_XG_STARS
; (TILE and PLOT leave registers free, so the loop limits can stay in a register:
;  the plain side has no register to spare for that)
XR_XG_TILES: LD  R2, [R6 + #6]
        ADD   R5, R0, #10
        ADD   R5, R5, #10         ; 20 squares, and the right half starts at square 20
        ADD   R1, R0, #0
XR_XT1:    ADD   R3, R1, R2
        AND   R3, R3, #1
        SHL   R3, R3, #3
        ADD   R3, R3, #1
        ADD   R4, R1, R5
        TILE  R4, R2, R3
        ADD   R1, R1, #1
        CMP   R1, R5
        BRN   XR_XT1
        RET
XR_XG_PAT: LD    R2, [R6 + #6]
        LD    R5, [R6 + #20]      ; 80
        ADD   R1, R0, #0
XR_XP1:    XOR   R3, R1, R2
        SHR   R3, R3, #2
        AND   R3, R3, #7          ; the 8 dark colours (the stars are bright)
        ADD   R4, R1, R5          ; x + 80
        PLOT  R4, R2, R3
        ADD   R1, R1, #1
        CMP   R1, R5
        BRN   XR_XP1
        RET
XR_XG_STARS: ADD R5, R0, #15
        ADD   R5, R5, #5
XR_XS1:    RAND  R1
        RAND  R2
        LD    R7, [R6 + #23]
        AND   R3, R1, R7
        ADD   R3, R3, #8
        AND   R4, R2, R7
        SHR   R7, R2, #8
        LD    R2, [R6 + #24]
        AND   R7, R7, R2
        ADD   R4, R4, R7
        ADD   R4, R4, #8
        SHR   R1, R1, #8
        AND   R1, R1, #7
        ADD   R1, R1, #8
        LD    R7, [R6 + #20]
        ADD   R3, R3, R7          ; right half
        PLOT  R3, R4, R1
        SUB   R5, R5, #1
        BRP   XR_XS1
        RET

; RC_SHOW: time used and step, for both sides (not counted in either side's time)
XR_RC_SHOW: LD   R1, [R6 + #2]
        SHR   R1, R1, #2          ; units of 1024 cycles
        ADD   R2, R0, #1
        ADD   R3, R0, #1
        ADD   R4, R0, #15
        ADD   R4, R4, #15         ; 0x1E yellow on blue
        ADD   R7, R0, #8
        CALL  R7                  ; NUM
        LD    R1, [R6 + #0]
        CALL  XR_RC_STEP
        ADD   R2, R0, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #6          ; column 36
        ADD   R7, R0, #8
        CALL  R7
        LD    R1, [R6 + #7]
        SHR   R1, R1, #2
        ADD   R2, R0, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #11         ; column 41
        LD    R4, [R6 + #25]      ; 0x5E yellow on purple
        ADD   R7, R0, #8
        CALL  R7
        LD    R1, [R6 + #5]
        CALL  XR_RC_STEP
        ADD   R2, R0, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #15
        ADD   R2, R2, #1          ; column 76
        ADD   R7, R0, #8
        CALL  R7
        RET
XR_RC_STEP: ADD  R1, R1, #1          ; scene 0-2 -> step 1-3 (3 when done)
        ADD   R7, R1, #-3
        BRNZ  XR_RS9
        ADD   R1, R0, #3
XR_RS9:    RET

; ---- the end: compare the halves, work out the speed-up, show it ----
XR_RC_END: ADD   R5, R0, #0          ; pixels that differ
        ADD   R2, R0, #0          ; y
XR_RE1:    ADD   R1, R0, #0          ; x
XR_RE2:    PEEK  R3, R1, R2
        LD    R7, [R6 + #20]
        ADD   R4, R1, R7
        PEEK  R4, R4, R2
        CMP   R3, R4
        BRZ   XR_RE3
        ADD   R5, R5, #1
XR_RE3:    ADD   R1, R1, #1
        CMP   R1, R7
        BRN   XR_RE2
        ADD   R2, R2, #1
        LD    R7, [R6 + #19]
        CMP   R2, R7
        BRN   XR_RE1
        PUSH  R5
        LD    R1, [R6 + #2]       ; speed-up = plain time / XGFX time
        LD    R2, [R6 + #7]
        ADD   R3, R0, #0
        ADD   R2, R2, #0
        BRZ   XR_RQ2
XR_RQ1:    CMP   R1, R2
        BRN   XR_RQ2
        SUB   R1, R1, R2
        ADD   R3, R3, #1
        BR    XR_RQ1
XR_RQ2:    ADD   R4, R0, #0          ; tenths: (rest * 10) / XGFX time, by adding the rest 10 times
        ADD   R5, R0, #0
        PUSH  R3
        ADD   R3, R0, #10
XR_RQ3:    ADD   R5, R5, R1
XR_RQ4:    ADD   R5, R5, #0
        BRN   XR_RQ5                 ; above 32767: certainly more than the XGFX time
        CMP   R5, R2
        BRN   XR_RQ6
XR_RQ5:    SUB   R5, R5, R2
        ADD   R4, R4, #1
        BR    XR_RQ4
XR_RQ6:    SUB   R3, R3, #1
        BRP   XR_RQ3
        POP   R3                  ; R3 = whole part, R4 = tenths
        PUSH  R4
        PUSH  R3
        LD    R7, [R6 + #26]      ; the result texts
        LD    R1, [R7 + #9]       ; tell the laptop too
        SYS   PUTS
        LD    R1, [R6 + #2]
        SYS   PRINT_INT
        LD    R7, [R6 + #26]
        LD    R1, [R7 + #10]
        SYS   PUTS
        LD    R1, [R6 + #7]
        SYS   PRINT_INT
        LD    R7, [R6 + #26]
        LD    R1, [R7 + #11]
        SYS   PUTS
        ADD   R3, R0, #12         ; four blue rows at the bottom
        ADD   R3, R3, #9
XR_REB:    LD    R7, [R6 + #26]
        LD    R1, [R7 + #0]
        ADD   R2, R0, #0
        ADD   R4, R0, #15
        ADD   R4, R4, #15
        ADD   R4, R4, #1          ; 0x1F
        ADD   R7, R0, #7
        CALL  R7
        ADD   R3, R3, #1
        ADD   R7, R3, #-12
        ADD   R7, R7, #-13
        BRN   XR_REB
        LD    R7, [R6 + #26]      ; row 22: the speed-up
        LD    R1, [R7 + #1]
        ADD   R2, R0, #2
        ADD   R3, R0, #11
        ADD   R3, R3, #11
        CALL  XR_RC_TXT
        POP   R1
        CALL  XR_RC_NUM
        ADD   R1, R0, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #15
        ADD   R1, R1, #1          ; '.'
        ADD   R7, R0, #6
        CALL  R7
        ADD   R2, R2, #1
        POP   R1
        CALL  XR_RC_NUM
        LD    R7, [R6 + #26]
        LD    R1, [R7 + #2]
        CALL  XR_RC_TXT
        LD    R7, [R6 + #26]      ; row 23: the times and the check
        LD    R1, [R7 + #3]
        ADD   R2, R0, #2
        ADD   R3, R3, #1
        CALL  XR_RC_TXT
        LD    R1, [R6 + #2]
        SHR   R1, R1, #2
        CALL  XR_RC_NUM
        LD    R7, [R6 + #26]
        LD    R1, [R7 + #4]
        CALL  XR_RC_TXT
        LD    R1, [R6 + #7]
        SHR   R1, R1, #2
        CALL  XR_RC_NUM
        LD    R7, [R6 + #26]
        LD    R1, [R7 + #5]
        CALL  XR_RC_TXT
        POP   R5                  ; pixels that differ
        LD    R7, [R6 + #26]
        LD    R1, [R7 + #6]       ; YES
        ADD   R4, R0, #15
        ADD   R4, R4, #11         ; 0x1A green on blue
        ADD   R5, R5, #0
        BRZ   XR_REY
        LD    R1, [R7 + #7]       ; NO
        ADD   R4, R0, #15
        ADD   R4, R4, #13         ; 0x1C red on blue
XR_REY:    ADD   R7, R0, #7
        CALL  R7
        LD    R7, [R6 + #26]      ; row 24
        LD    R1, [R7 + #8]
        ADD   R2, R0, #2
        ADD   R3, R3, #1
        CALL  XR_RC_TXT
        ADD   R7, R0, #10
        CALL  R7                  ; WAITKEY
        RET
XR_RC_TXT: ADD   R4, R0, #15         ; white on blue, returns R2 = next column
        ADD   R4, R4, #15
        ADD   R4, R4, #1
        ADD   R7, R0, #7
        CALL  R7
        RET
XR_RC_NUM: ADD   R4, R0, #15         ; yellow on blue
        ADD   R4, R4, #15
        ADD   R7, R0, #8
        CALL  R7
        RET

XR_RACE_L: .word XR_TL, 0, 0, 0x1F,  XR_TR, 40, 0, 0x5F,  XR_IL, 0, 1, 0x1F,  XR_IR, 40, 1, 0x5F,  0
XR_TL:  .string " PLAIN SAGA-16 CODE  (no graphics help) "
XR_TR:  .string " XGFX INSTRUCTIONS  (PLOT, TILE, RAND)  "
XR_IL:  .string "       K cycles used           step  /3 "
XR_IR:  .string "       K cycles used           step  /3 "
XR_S0:  .string "                                                                                "
XR_S1:  .string "RESULT:  same pictures, same algorithm - the XGFX side was "
XR_S2:  .string " times faster"
XR_S3:  .string "plain code: "
XR_S4:  .string " K cycles     XGFX: "
XR_S5:  .string " K cycles     same picture: "
XR_S6:  .string "YES"
XR_S7:  .string "NO"
XR_S8:  .string "Shown in slow motion. Only the drawing instructions differ.  Any key = back"
XR_S9:  .string "xgfx race: plain "
XR_S10: .string " xgfx "
XR_S11: .string " (units of 256 cycles)\r\n"
XR_RSTAB: .word XR_S0, XR_S1, XR_S2, XR_S3, XR_S4, XR_S5, XR_S6, XR_S7, XR_S8, XR_S9, XR_S10, XR_S11

