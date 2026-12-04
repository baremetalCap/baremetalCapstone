SAGA-16 Execution Transparency Dashboard v2 (Sections 5-12)

Open saga16-dashboard.html in Google Chrome or Microsoft Edge (double-click,
or right-click > Open with > Chrome). No internet and no install needed.

Simulator tab : runs SAGA-16 programs inside the browser.
Live board tab: close PuTTY, Connect board, pick a program, then
                Load + trace    : send it to the FPGA and check every instruction
                Load + run      : send it and run at full speed
                Flight recorder : read the board's last 1024 instructions

Serial protocol (115200 baud, 8N1):
  board -> laptop : 0x00-0x7F program text
                    0x90 + 42 bytes (0x80 | nibble): PC IR R1..R7 SP FLAGS ANOMALY
                    0x91 load OK   0x92 load error   0x93 loader ready
                    0x94, count (3 nibble bytes), count x 9 nibble bytes
                         (PC IR ANOMALY), 0x95 : flight recorder, oldest first
  laptop -> board : 0x00-0x7F keys: kept in a 16-key buffer, read by GETC or the KEY register (0xFF02)
                    0x81 trace on   0x82 trace off   0x83 pause
                    0x84 run        0x85 step        0x86 reset CPU
                    0x87 LOAD, then (after 0x93): addr_hi addr_lo cnt_hi cnt_lo,
                         cnt words high byte first, 16-bit sum high byte first
                    0x88 read the flight recorder

Anomaly codes: 1 STACK_OVERFLOW, 2 STACK_UNDERFLOW, 3 INVALID_JUMP,
               4 NULL_ADJACENT_DEREF, 5 INFINITE_LOOP (simulator only),
               6 RETURN_MISMATCH (shadow stack)

New in Section 12:
- Arrow keys work in the Keys box (they send 30 up, 31 down, 29 left, 28 right).
- Enlarge shows the screen big; while it is big, every key goes to the program.
  Click the picture to close it.
- The simulator never runs screen frames faster than 60 per second, so games
  and the clock run at the same speed as on the board.

New: the X-ray panels at the bottom - hot spots (both modes) and time travel (simulator).
