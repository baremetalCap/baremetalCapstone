; underflow.s - STACK_UNDERFLOW (fatal): RET with nothing on the stack
        ADD   R1, R0, #1
        RET                     ; stack is empty -> CPU stops here
        HALT                    ; never reached
