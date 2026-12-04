; overflow.s - Demo 3: push forever until the anomaly engine stops the CPU
; Must assemble to exactly the words of PROG_OVERFLOW in saga16_sim.c
LOOP:   PUSH  R0
        BRNZP LOOP
        HALT                    ; never reached
