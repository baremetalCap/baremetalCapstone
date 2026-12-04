/*
 * +==================================================================+
 * |                  SAGA-16 CPU SIMULATOR  v1.1                    |
 * |       Simple Architecture for General-purpose Applications      |
 * |                    16-bit Instruction Set                       |
 * |                                                                  |
 * |   Capstone Project - Computer Science & Engineering Dept.       |
 * |   Thapar Institute of Engineering and Technology, Patiala       |
 * +==================================================================+
 * |                                                                  |
 * |  This file is the GOLDEN REFERENCE MODEL. The Verilog CPU is    |
 * |  correct only if it produces the same trace as this program.    |
 * |                                                                  |
 * |  ARCHITECTURE AT A GLANCE (spec v1.1)                           |
 * |  -------------------------------------------------------------  |
 * |  Word size     : 16 bits, word-addressed                        |
 * |  RAM           : 0x0000-0x7FFF  (32 768 words = 64 KB)          |
 * |  Memory-mapped : 0x8000-0xFFFF  (framebuffer + I/O registers)   |
 * |  Registers     : R0-R7  (R0 hardwired to zero, like RISC-V)    |
 * |  Special regs  : PC, SP (full-descending, starts at 0x7FFF)     |
 * |  Flags         : Z (zero)  N (negative)  C (carry)  V (oflow)  |
 * |  Reset         : programs load at 0x0004, PC starts at 0x0004   |
 * |                                                                  |
 * |  NOVELTY FEATURES                                               |
 * |  * Anomaly detection engine (5 anomaly types)                   |
 * |  * Cycle-accurate telemetry in text or JSON                     |
 * |  * MUL extension (MISC sub-op)                                  |
 * |  * XGFX graphics extension: PLOT PEEK TILE CLS VSYNC RAND       |
 * |                                                                  |
 * |  COMPILE                                                         |
 * |    gcc -std=c99 -Wall -Wextra -O2 -o saga16 saga16_sim.c        |
 * |                                                                  |
 * |  USAGE                                                           |
 * |    ./saga16 [--demo counter|fib|overflow] [--load prog.hex]     |
 * |             [--trace trace.txt] [--fb screen.bmp]               |
 * |             [--max-cycles N] [-v] [-j] [-q]                     |
 * |      --demo       built-in demo program (default: counter)      |
 * |      --load       run a .hex file made by saga16asm.py          |
 * |      --trace      write one line per instruction (for Section 4 diff)  |
 * |      --fb         save the 160x120 screen as a BMP at the end   |
 * |      --max-cycles stop after N instructions (default 10 M)      |
 * |      -v  verbose telemetry every cycle   -j  JSON telemetry     |
 * |      -q  quiet: print only the program's own output             |
 * |                                                                  |
 * |  EXIT CODES: 0 = HALT, 2 = fatal anomaly, 3 = max-cycles hit,   |
 * |              1 = usage / file error                             |
 * +==================================================================+
 */

#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#ifdef _WIN32
#include <io.h>      /* _setmode: stop Windows turning \n into \r\n */
#include <fcntl.h>
#endif

/* ================================================================
 *  SECTION 1 - ARCHITECTURE CONSTANTS
 * ================================================================ */

#define RAM_WORDS        32768u   /* 0x0000-0x7FFF : 32K x 16-bit = 64 KB */
#define NUM_REGS         8u       /* R0 - R7                              */
#define STACK_INIT       0x7FFFu  /* SP at power-on (empty stack)          */
#define STACK_LOW        0x4000u  /* Overflow guard: SP must not go below  */
#define LOAD_ADDR        0x0004u  /* Programs are loaded here ...          */
#define PC_INIT          LOAD_ADDR/* ... and execution starts here         */
#define NULL_ZONE        4u       /* Words 0-3 are the null-adjacent zone  */
#define LOOP_THRESHOLD   50000u   /* Visits to same PC before loop warning */
#define DEFAULT_MAX_CYC  10000000ull

/* -- Memory-mapped region (addresses with bit 15 = 1) -- */
#define MMIO_BASE        0x8000u
#define FB_BASE          0x8000u  /* framebuffer: 160x120, 4 bits/pixel    */
#define FB_W             160u
#define FB_H             120u
#define FB_ROW_WORDS     40u      /* 160 pixels / 4 pixels per word        */
#define FB_WORDS         (FB_ROW_WORDS * FB_H)   /* 4800 words             */
#define TILE_COLS        40u      /* 160 / 4 */
#define TILE_ROWS        30u      /* 120 / 4 */

#define IO_LEDS          0xFF00u  /* R/W  bit i = 1 -> LED i on (bits 5:0)  */
#define IO_BUTTONS       0xFF01u  /* R    bit i = 1 -> button Si pressed    */
#define IO_KEY           0xFF02u  /* R    bit15 = new key, bits 7:0 = code */
#define IO_FRAME         0xFF03u  /* R    frame counter (+1 per frame)     */
#define IO_CYC_LO        0xFF04u  /* R    cycle counter bits 15:0 (latches HI) */
#define IO_CYC_HI        0xFF05u  /* R    cycle counter bits 31:16 (latched)   */

/* -- Primary opcodes: bits [15:12] -- */
#define OP_ADD   0x0
#define OP_SUB   0x1
#define OP_AND   0x2
#define OP_OR    0x3
#define OP_XOR   0x4
#define OP_NOT   0x5
#define OP_SHL   0x6
#define OP_SHR   0x7
#define OP_LD    0x8
#define OP_ST    0x9
#define OP_LEA   0xA
#define OP_BR    0xB
#define OP_JMP   0xC
#define OP_CALL  0xD
#define OP_MISC  0xE
#define OP_SYS   0xF   /* SYS traps + XGFX graphics extension */

/* -- MISC sub-opcodes: bits [11:9] -- */
#define MISC_RET   0
#define MISC_PUSH  1
#define MISC_POP   2
#define MISC_HALT  3
#define MISC_NOP   4
#define MISC_CMP   5
#define MISC_MOV   6
#define MISC_MUL   7

/* -- Opcode 0xF sub-groups: bits [11:9] --
 *  000 = classic SYS trap (trap vector in bits 7:0) - unchanged from v1.0
 *  001...110 = XGFX graphics extension (new in v1.1)                      */
#define XG_SYS     0   /* SYS tv              */
#define XG_PLOT    1   /* PLOT  Rx, Ry, Rc    */
#define XG_PEEK    2   /* PEEK  Rd, Rx, Ry    */
#define XG_TILE    3   /* TILE  Rtx, Rty, Rc  */
#define XG_CLS     4   /* CLS   Rc            */
#define XG_VSYNC   5   /* VSYNC               */
#define XG_RAND    6   /* RAND  Rd            */
                       /* 7 = reserved (executes as NOP) */

/* -- SYS trap vectors -- */
#define TRAP_PUTC      0x00
#define TRAP_GETC      0x01
#define TRAP_PUTS      0x02
#define TRAP_HALT      0x03
#define TRAP_PRINT_INT 0x04

/* -- FLAGS register bit masks -- */
#define FLAG_Z  (1u << 3)
#define FLAG_N  (1u << 2)
#define FLAG_C  (1u << 1)
#define FLAG_V  (1u << 0)

/* -- RAND: 16-bit Galois LFSR, polynomial x^16+x^14+x^13+x^11+1 -- */
#define LFSR_SEED  0xACE1u
#define LFSR_TAPS  0xB400u

/* ================================================================
 *  SECTION 2 - ANOMALY TYPES
 * ================================================================ */

typedef enum {
    ANOMALY_NONE = 0,
    ANOMALY_STACK_OVERFLOW,   /* SP reaches STACK_LOW                         */
    ANOMALY_STACK_UNDERFLOW,  /* POP / RET from an empty stack                */
    ANOMALY_INVALID_JUMP,     /* PC lands in null zone or outside RAM         */
    ANOMALY_NULL_DEREF,       /* LD/ST address in null-adjacent zone          */
    ANOMALY_INFINITE_LOOP,    /* Same PC visited > LOOP_THRESHOLD times       */
} Anomaly;

static const char *ANOMALY_NAMES[] = {
    "NONE", "STACK_OVERFLOW", "STACK_UNDERFLOW",
    "INVALID_JUMP", "NULL_ADJACENT_DEREF", "INFINITE_LOOP"
};

/* ================================================================
 *  SECTION 3 - DATA STRUCTURES
 * ================================================================ */

typedef struct {
    uint16_t R[NUM_REGS];
    uint16_t PC;
    uint16_t SP;
    uint8_t  FLAGS;
    bool     running;
} CPU;

typedef struct {
    uint64_t cycle;
    uint64_t instr_count;
    uint16_t PC;
    uint16_t IR;
    char     disasm[64];
    uint16_t regs[NUM_REGS];
    uint16_t SP;
    uint8_t  FLAGS;
    uint16_t stack_depth;
    Anomaly  anomaly;
    char     anomaly_msg[256];
    uint32_t anomaly_count;
} TelemetryFrame;

/* ================================================================
 *  SECTION 4 - GLOBAL STATE
 * ================================================================ */

static CPU            cpu;
static uint16_t       mem[RAM_WORDS];        /* main RAM                  */
static uint16_t       fb[FB_WORDS];          /* framebuffer (MMIO)        */
static TelemetryFrame telem;
static uint32_t       pc_visits[RAM_WORDS];

static uint16_t io_leds;      /* LED register                              */
static uint16_t io_frame;     /* frame counter (advanced by VSYNC in sim)  */
static uint16_t io_cyc_hi;    /* latched upper half of cycle counter       */
static uint16_t lfsr;         /* RAND state                                */
static bool     fatal_stop;   /* set when a fatal anomaly stopped the CPU  */

static bool  opt_verbose = false;
static bool  opt_json    = false;
static bool  opt_quiet   = false;
static FILE *trace_fp    = NULL;

/* ================================================================
 *  SECTION 5 - HELPER FUNCTIONS
 * ================================================================ */

/* sext - sign-extend 'val' from 'bits' wide to int16_t. sext(0x1F8,9) = -8 */
static inline int16_t sext(uint16_t val, int bits) {
    int16_t s = (int16_t)(uint16_t)(val << (16 - bits));
    return (int16_t)(s >> (16 - bits));
}

/* Flags after ADD / SUB / CMP. 'result' is the un-truncated 32-bit result. */
static void update_flags_arith(uint32_t result, uint16_t a, uint16_t b, bool sub) {
    cpu.FLAGS = 0;
    if ((result & 0xFFFF) == 0) cpu.FLAGS |= FLAG_Z;
    if ( result & 0x8000      ) cpu.FLAGS |= FLAG_N;
    if ( result > 0xFFFF      ) cpu.FLAGS |= FLAG_C;   /* for SUB: borrow */
    uint16_t r16 = (uint16_t)result;
    int as = (a >> 15) & 1;
    int bs = sub ? ((~b >> 15) & 1) : ((b >> 15) & 1);
    int rs = (r16 >> 15) & 1;
    if (as == bs && rs != as) cpu.FLAGS |= FLAG_V;
}

/* Flags after logic ops, loads, MOV, PEEK, RAND: only Z and N */
static void update_flags_logical(uint16_t result) {
    cpu.FLAGS = 0;
    if (result == 0)     cpu.FLAGS |= FLAG_Z;
    if (result & 0x8000) cpu.FLAGS |= FLAG_N;
}

/* ================================================================
 *  SECTION 6 - ANOMALY DETECTION ENGINE
 * ================================================================ */

static void raise_anomaly(Anomaly type, const char *msg) {
    if (telem.anomaly == ANOMALY_NONE) {
        telem.anomaly = type;
        strncpy(telem.anomaly_msg, msg, sizeof(telem.anomaly_msg) - 1);
        telem.anomaly_msg[sizeof(telem.anomaly_msg) - 1] = '\0';
    }
    telem.anomaly_count++;
    if (type == ANOMALY_STACK_OVERFLOW || type == ANOMALY_STACK_UNDERFLOW) {
        cpu.running = false;
        fatal_stop  = true;
    }
}

/* ================================================================
 *  SECTION 7 - FRAMEBUFFER AND MEMORY-MAPPED I/O
 *
 *  Framebuffer layout: 40 words per row, 4 pixels per word.
 *  The LEFTMOST pixel is in the TOP nibble, so word 0x1234 shows
 *  colours 1,2,3,4 from left to right.
 *     word address = 0x8000 + y*40 + x/4
 *     nibble shift = (3 - x%4) * 4
 * ================================================================ */

static uint16_t fb_get(unsigned x, unsigned y) {
    if (x >= FB_W || y >= FB_H) return 0;
    unsigned sh = (3u - (x & 3u)) * 4u;
    return (uint16_t)((fb[y * FB_ROW_WORDS + x / 4u] >> sh) & 0xFu);
}

static void fb_set(unsigned x, unsigned y, unsigned colour) {
    if (x >= FB_W || y >= FB_H) return;            /* off-screen: ignored */
    unsigned i  = y * FB_ROW_WORDS + x / 4u;
    unsigned sh = (3u - (x & 3u)) * 4u;
    fb[i] = (uint16_t)((fb[i] & ~(0xFu << sh)) | ((colour & 0xFu) << sh));
}

static uint16_t io_read(uint16_t addr) {
    if (addr >= FB_BASE && addr < FB_BASE + FB_WORDS) return fb[addr - FB_BASE];
    switch (addr) {
    case IO_LEDS:    return io_leds;
    case IO_BUTTONS: return 0;              /* no buttons in the simulator */
    case IO_KEY:     return 0;              /* no keyboard yet (Section 11)       */
    case IO_FRAME:   return io_frame;
    case IO_CYC_LO:                         /* reading LO latches HI       */
        io_cyc_hi = (uint16_t)(telem.cycle >> 16);
        return (uint16_t)telem.cycle;
    case IO_CYC_HI:  return io_cyc_hi;
    default:         return 0;              /* unmapped: reads as 0        */
    }
}

static void io_write(uint16_t addr, uint16_t val) {
    if (addr >= FB_BASE && addr < FB_BASE + FB_WORDS) { fb[addr - FB_BASE] = val; return; }
    if (addr == IO_LEDS) io_leds = val & 0x3F;
    /* all other addresses: write ignored */
}

/* ================================================================
 *  SECTION 8 - MEMORY OPERATIONS (LD / ST go through here)
 * ================================================================ */

static uint16_t mem_read(uint16_t addr) {
    if (addr < NULL_ZONE) {
        char buf[128];
        snprintf(buf, sizeof(buf),
                 "Read at null-zone addr 0x%04X (PC=0x%04X)", addr, telem.PC);
        raise_anomaly(ANOMALY_NULL_DEREF, buf);
        return mem[addr];
    }
    if (addr >= MMIO_BASE) return io_read(addr);
    return mem[addr];
}

static void mem_write(uint16_t addr, uint16_t val) {
    if (addr < NULL_ZONE) {
        char buf[128];
        snprintf(buf, sizeof(buf),
                 "Write to null-zone addr 0x%04X (PC=0x%04X)", addr, telem.PC);
        raise_anomaly(ANOMALY_NULL_DEREF, buf);
        return;                                   /* write is blocked */
    }
    if (addr >= MMIO_BASE) { io_write(addr, val); return; }
    mem[addr] = val;
}

/* ================================================================
 *  SECTION 9 - STACK OPERATIONS (full-descending)
 *   PUSH: SP-- then MEM[SP] = val      POP: val = MEM[SP] then SP++
 * ================================================================ */

static void stack_push(uint16_t val) {
    if (cpu.SP <= STACK_LOW) {
        char buf[200];
        snprintf(buf, sizeof(buf),
                 "SP=0x%04X hit low-water mark 0x%04X - stack collision "
                 "with heap (PC=0x%04X)", cpu.SP, STACK_LOW, telem.PC);
        raise_anomaly(ANOMALY_STACK_OVERFLOW, buf);
        return;
    }
    cpu.SP--;
    mem[cpu.SP] = val;
}

static uint16_t stack_pop(void) {
    if (cpu.SP >= STACK_INIT) {
        char buf[128];
        snprintf(buf, sizeof(buf),
                 "POP from empty stack - SP=0x%04X (PC=0x%04X)", cpu.SP, telem.PC);
        raise_anomaly(ANOMALY_STACK_UNDERFLOW, buf);
        return 0;
    }
    uint16_t val = mem[cpu.SP];
    cpu.SP++;
    return val;
}

/* ================================================================
 *  SECTION 10 - DISASSEMBLER
 * ================================================================ */

static const char *RN[8] = {"R0","R1","R2","R3","R4","R5","R6","R7"};

static void disasm(uint16_t instr, uint16_t pc, char *out, size_t sz) {
    uint8_t op  = (instr >> 12) & 0xF;
    uint8_t dr  = (instr >>  9) & 0x7;
    uint8_t sr1 = (instr >>  6) & 0x7;
    uint8_t sr2 = (instr      ) & 0x7;
    uint8_t imf = (instr >>  5) & 0x1;
    int16_t i5  = sext(instr & 0x01F, 5);
    int16_t i6  = sext(instr & 0x03F, 6);
    int16_t i9  = sext(instr & 0x1FF, 9);
    int16_t i11 = sext(instr & 0x7FF, 11);
    uint8_t m_a = (instr >> 6) & 0x7;   /* bits [8:6] */
    uint8_t m_b = (instr >> 3) & 0x7;   /* bits [5:3] */
    uint8_t m_c = (instr     ) & 0x7;   /* bits [2:0] */
    uint16_t target = (uint16_t)((pc + 1) + i9);
    static const char *ALU_NAMES[8] = {"ADD","SUB","AND","OR ","XOR","NOT","SHL","SHR"};

    switch (op) {
    case OP_ADD: case OP_SUB: case OP_AND: case OP_OR: case OP_XOR:
        if (imf) snprintf(out, sz, "%s %s, %s, #%d", ALU_NAMES[op], RN[dr], RN[sr1], i5);
        else     snprintf(out, sz, "%s %s, %s, %s",  ALU_NAMES[op], RN[dr], RN[sr1], RN[sr2]);
        break;
    case OP_NOT: snprintf(out, sz, "NOT %s, %s", RN[dr], RN[sr1]); break;
    case OP_SHL: case OP_SHR:
        if (imf) snprintf(out, sz, "%s %s, %s, #%d", ALU_NAMES[op], RN[dr], RN[sr1], i5 & 0xF);
        else     snprintf(out, sz, "%s %s, %s, %s",  ALU_NAMES[op], RN[dr], RN[sr1], RN[sr2]);
        break;
    case OP_LD:  snprintf(out, sz, "LD  %s, [%s + #%d]", RN[dr], RN[sr1], i6); break;
    case OP_ST:  snprintf(out, sz, "ST  [%s + #%d], %s", RN[sr1], i6, RN[dr]); break;
    case OP_LEA: snprintf(out, sz, "LEA %s, 0x%04X", RN[dr], (unsigned)target); break;
    case OP_BR: {
        bool n = (instr >> 11) & 1, z = (instr >> 10) & 1, p = (instr >> 9) & 1;
        char cc[8] = "";
        if (n) strcat(cc, "N");
        if (z) strcat(cc, "Z");
        if (p) strcat(cc, "P");
        if (!n && !z && !p) snprintf(out, sz, "BRNEVER 0x%04X", (unsigned)target);
        else                snprintf(out, sz, "BR%s 0x%04X", cc, (unsigned)target);
        break;
    }
    case OP_JMP:  snprintf(out, sz, "JMP %s", RN[sr1]); break;
    case OP_CALL:
        if ((instr >> 11) & 1)
            snprintf(out, sz, "CALL 0x%04X", (unsigned)(uint16_t)((pc + 1) + i11));
        else
            snprintf(out, sz, "CALL %s", RN[sr1]);
        break;
    case OP_MISC:
        switch (dr) {
        case MISC_RET:  snprintf(out, sz, "RET"); break;
        case MISC_PUSH: snprintf(out, sz, "PUSH %s", RN[m_b]); break;
        case MISC_POP:  snprintf(out, sz, "POP  %s", RN[m_a]); break;
        case MISC_HALT: snprintf(out, sz, "HALT"); break;
        case MISC_NOP:  snprintf(out, sz, "NOP");  break;
        case MISC_CMP:  snprintf(out, sz, "CMP  %s, %s", RN[m_a], RN[m_b]); break;
        case MISC_MOV:  snprintf(out, sz, "MOV  %s, %s", RN[m_a], RN[m_b]); break;
        default:        snprintf(out, sz, "MUL  %s, %s, %s", RN[m_a], RN[m_b], RN[m_c]); break;
        }
        break;
    default: /* OP_SYS */
        switch (dr) {
        case XG_SYS: {
            uint8_t tv = instr & 0xFF;
            switch (tv) {
            case TRAP_PUTC:      snprintf(out, sz, "SYS PUTC");      break;
            case TRAP_GETC:      snprintf(out, sz, "SYS GETC");      break;
            case TRAP_PUTS:      snprintf(out, sz, "SYS PUTS");      break;
            case TRAP_HALT:      snprintf(out, sz, "SYS HALT");      break;
            case TRAP_PRINT_INT: snprintf(out, sz, "SYS PRINT_INT"); break;
            default:             snprintf(out, sz, "SYS 0x%02X", tv); break;
            }
            break;
        }
        case XG_PLOT:  snprintf(out, sz, "PLOT %s, %s, %s", RN[m_a], RN[m_b], RN[m_c]); break;
        case XG_PEEK:  snprintf(out, sz, "PEEK %s, %s, %s", RN[m_a], RN[m_b], RN[m_c]); break;
        case XG_TILE:  snprintf(out, sz, "TILE %s, %s, %s", RN[m_a], RN[m_b], RN[m_c]); break;
        case XG_CLS:   snprintf(out, sz, "CLS  %s", RN[m_a]); break;
        case XG_VSYNC: snprintf(out, sz, "VSYNC"); break;
        case XG_RAND:  snprintf(out, sz, "RAND %s", RN[m_a]); break;
        default:       snprintf(out, sz, "XGFX ???"); break;
        }
        break;
    }
}

/* ================================================================
 *  SECTION 11 - TELEMETRY OUTPUT
 * ================================================================ */

static void emit_telemetry_text(void) {
    printf("+- Cycle %-8llu  PC:0x%04X  IR:0x%04X  %-24s\n",
           (unsigned long long)telem.cycle, telem.PC, telem.IR, telem.disasm);
    printf("|  R0=%04X R1=%04X R2=%04X R3=%04X"
           "  R4=%04X R5=%04X R6=%04X R7=%04X\n",
           telem.regs[0], telem.regs[1], telem.regs[2], telem.regs[3],
           telem.regs[4], telem.regs[5], telem.regs[6], telem.regs[7]);
    printf("|  SP:0x%04X (depth=%u)  FLAGS: %c%c%c%c\n",
           telem.SP, telem.stack_depth,
           (telem.FLAGS & FLAG_Z) ? 'Z' : '.', (telem.FLAGS & FLAG_N) ? 'N' : '.',
           (telem.FLAGS & FLAG_C) ? 'C' : '.', (telem.FLAGS & FLAG_V) ? 'V' : '.');
    if (telem.anomaly != ANOMALY_NONE)
        printf("|  *** ANOMALY [%s]: %s ***\n",
               ANOMALY_NAMES[telem.anomaly], telem.anomaly_msg);
    printf("+---------------------------------------------------------\n");
}

/* One JSON object per cycle, newline-delimited (same schema as v1.0). */
static void emit_telemetry_json(void) {
    printf("{\"cycle\":%llu,\"PC\":\"0x%04X\",\"IR\":\"0x%04X\","
           "\"disasm\":\"%s\","
           "\"regs\":[%u,%u,%u,%u,%u,%u,%u,%u],"
           "\"SP\":%u,"
           "\"flags\":{\"Z\":%d,\"N\":%d,\"C\":%d,\"V\":%d},"
           "\"stack_depth\":%u,"
           "\"anomaly\":\"%s\","
           "\"anomaly_msg\":\"%s\"}\n",
           (unsigned long long)telem.cycle, telem.PC, telem.IR, telem.disasm,
           telem.regs[0], telem.regs[1], telem.regs[2], telem.regs[3],
           telem.regs[4], telem.regs[5], telem.regs[6], telem.regs[7],
           (unsigned)telem.SP,
           !!(telem.FLAGS & FLAG_Z), !!(telem.FLAGS & FLAG_N),
           !!(telem.FLAGS & FLAG_C), !!(telem.FLAGS & FLAG_V),
           (unsigned)telem.stack_depth,
           ANOMALY_NAMES[telem.anomaly], telem.anomaly_msg);
}

static void emit_telemetry(void) {
    memcpy(telem.regs, cpu.R, sizeof(cpu.R));
    telem.SP          = cpu.SP;
    telem.FLAGS       = cpu.FLAGS;
    telem.stack_depth = (STACK_INIT > cpu.SP) ? (uint16_t)(STACK_INIT - cpu.SP) : 0;
    if (opt_json) emit_telemetry_json();
    else          emit_telemetry_text();
}

/*
 * write_trace - the "golden trace" used to check the Verilog CPU (Section 4).
 * One line per executed instruction, written AFTER it executes:
 *     PC IR R0 R1 R2 R3 R4 R5 R6 R7 SP F
 * All values are upper-case hex. F is the flags nibble {Z,N,C,V}.
 * Example:  0004 0421 0000 0000 0001 0000 0000 0000 0000 0000 7FFF 0
 */
static void write_trace(void) {
    if (!trace_fp) return;
    fprintf(trace_fp, "%04X %04X", telem.PC, telem.IR);
    for (unsigned i = 0; i < NUM_REGS; i++) fprintf(trace_fp, " %04X", cpu.R[i]);
    fprintf(trace_fp, " %04X %X\n", cpu.SP, cpu.FLAGS & 0xF);
}

/* ================================================================
 *  SECTION 12 - EXECUTE ONE INSTRUCTION (fetch -> decode -> execute)
 * ================================================================ */

static void step(void) {

    /* ---- Reset per-cycle telemetry fields ---- */
    telem.anomaly        = ANOMALY_NONE;
    telem.anomaly_msg[0] = '\0';
    telem.cycle++;
    telem.instr_count++;
    telem.PC = cpu.PC;

    /* ---- FETCH (with control-flow check) ----
     * Code may only run from RAM above the null zone. Any jump, branch,
     * CALL or RET that lands at 0x0000-0x0003 or at 0x8000+ is flagged. */
    if (cpu.PC < NULL_ZONE || cpu.PC >= MMIO_BASE) {
        char buf[128];
        snprintf(buf, sizeof(buf),
                 "Execution reached 0x%04X - outside program RAM", cpu.PC);
        raise_anomaly(ANOMALY_INVALID_JUMP, buf);
    }
    uint16_t ram_pc = cpu.PC & (RAM_WORDS - 1);
    uint16_t instr  = mem[ram_pc];
    telem.IR = instr;

    /* ---- Infinite-loop detection ---- */
    pc_visits[ram_pc]++;
    if (pc_visits[ram_pc] > LOOP_THRESHOLD) {
        char buf[128];
        snprintf(buf, sizeof(buf), "PC 0x%04X visited %u times - likely infinite loop",
                 cpu.PC, pc_visits[ram_pc]);
        raise_anomaly(ANOMALY_INFINITE_LOOP, buf);
    }

    /* ---- DECODE ---- */
    uint8_t op  = (instr >> 12) & 0xF;
    uint8_t dr  = (instr >>  9) & 0x7;    /* DR, or sub-opcode for MISC/SYS */
    uint8_t sr1 = (instr >>  6) & 0x7;
    uint8_t sr2 = (instr      ) & 0x7;
    uint8_t imf = (instr >>  5) & 0x1;
    int16_t i5  = sext(instr & 0x01F,  5);
    int16_t i6  = sext(instr & 0x03F,  6);
    int16_t i9  = sext(instr & 0x1FF,  9);
    int16_t i11 = sext(instr & 0x7FF, 11);
    uint8_t m_a = (instr >> 6) & 0x7;     /* MISC/XGFX operand A, bits [8:6] */
    uint8_t m_b = (instr >> 3) & 0x7;     /* MISC/XGFX operand B, bits [5:3] */
    uint8_t m_c = (instr     ) & 0x7;     /* MISC/XGFX operand C, bits [2:0] */

    disasm(instr, telem.PC, telem.disasm, sizeof(telem.disasm));

    cpu.R[0] = 0;
    cpu.PC++;                              /* PC now = PC+1 */

    /* ---- EXECUTE ---- */
    switch (op) {

    case OP_ADD: {
        uint16_t b = imf ? (uint16_t)i5 : cpu.R[sr2];
        uint32_t r = (uint32_t)cpu.R[sr1] + b;
        update_flags_arith(r, cpu.R[sr1], b, false);
        cpu.R[dr] = (uint16_t)r;
        break;
    }
    case OP_SUB: {
        uint16_t b = imf ? (uint16_t)i5 : cpu.R[sr2];
        uint32_t r = (uint32_t)cpu.R[sr1] - b;
        update_flags_arith(r, cpu.R[sr1], b, true);
        cpu.R[dr] = (uint16_t)r;
        break;
    }
    case OP_AND: { uint16_t b = imf ? (uint16_t)i5 : cpu.R[sr2];
                   cpu.R[dr] = cpu.R[sr1] & b; update_flags_logical(cpu.R[dr]); break; }
    case OP_OR:  { uint16_t b = imf ? (uint16_t)i5 : cpu.R[sr2];
                   cpu.R[dr] = cpu.R[sr1] | b; update_flags_logical(cpu.R[dr]); break; }
    case OP_XOR: { uint16_t b = imf ? (uint16_t)i5 : cpu.R[sr2];
                   cpu.R[dr] = cpu.R[sr1] ^ b; update_flags_logical(cpu.R[dr]); break; }
    case OP_NOT:   cpu.R[dr] = (uint16_t)~cpu.R[sr1]; update_flags_logical(cpu.R[dr]); break;
    case OP_SHL: {
        uint16_t sh = imf ? ((uint16_t)i5 & 0xF) : (cpu.R[sr2] & 0xF);
        uint32_t r  = (uint32_t)cpu.R[sr1] << sh;
        cpu.FLAGS = 0;
        if ((r & 0xFFFF) == 0) cpu.FLAGS |= FLAG_Z;
        if (r & 0x8000)        cpu.FLAGS |= FLAG_N;
        if (r > 0xFFFF)        cpu.FLAGS |= FLAG_C;
        cpu.R[dr] = (uint16_t)r;
        break;
    }
    case OP_SHR: {
        uint16_t sh = imf ? ((uint16_t)i5 & 0xF) : (cpu.R[sr2] & 0xF);
        cpu.R[dr] = cpu.R[sr1] >> sh;
        update_flags_logical(cpu.R[dr]);
        break;
    }

    case OP_LD: {
        uint16_t addr = (uint16_t)(cpu.R[sr1] + (uint16_t)i6);
        cpu.R[dr] = mem_read(addr);
        update_flags_logical(cpu.R[dr]);
        break;
    }
    case OP_ST: {
        uint16_t addr = (uint16_t)(cpu.R[sr1] + (uint16_t)i6);
        mem_write(addr, cpu.R[dr]);
        break;
    }
    case OP_LEA:
        cpu.R[dr] = (uint16_t)(cpu.PC + (uint16_t)i9);
        update_flags_logical(cpu.R[dr]);
        break;

    case OP_BR: {
        bool n = (instr >> 11) & 1, z = (instr >> 10) & 1, p = (instr >> 9) & 1;
        bool take = (n && (cpu.FLAGS & FLAG_N)) ||
                    (z && (cpu.FLAGS & FLAG_Z)) ||
                    (p && !(cpu.FLAGS & (FLAG_N | FLAG_Z)));
        if (take) cpu.PC = (uint16_t)(cpu.PC + (uint16_t)i9);
        break;
    }
    case OP_JMP:
        cpu.PC = cpu.R[sr1];          /* bad targets are caught at next fetch */
        break;
    case OP_CALL: {
        uint16_t target = ((instr >> 11) & 1)
                        ? (uint16_t)(cpu.PC + (uint16_t)i11)
                        : cpu.R[sr1];
        stack_push(cpu.PC);           /* return address = PC+1 */
        if (cpu.running) cpu.PC = target;
        break;
    }

    case OP_MISC:
        switch (dr) {
        case MISC_RET:  { uint16_t ra = stack_pop(); if (cpu.running) cpu.PC = ra; break; }
        case MISC_PUSH: stack_push(cpu.R[m_b]); break;
        case MISC_POP:  { uint16_t v = stack_pop(); if (cpu.running) cpu.R[m_a] = v; break; }
        case MISC_HALT: cpu.running = false; break;
        case MISC_NOP:  break;
        case MISC_CMP: {
            uint32_t r = (uint32_t)cpu.R[m_a] - cpu.R[m_b];
            update_flags_arith(r, cpu.R[m_a], cpu.R[m_b], true);
            break;
        }
        case MISC_MOV:
            cpu.R[m_a] = cpu.R[m_b];
            update_flags_logical(cpu.R[m_a]);
            break;
        default: { /* MISC_MUL */
            uint32_t r = (uint32_t)cpu.R[m_b] * cpu.R[m_c];
            cpu.R[m_a] = (uint16_t)r;
            cpu.FLAGS = 0;
            if ((r & 0xFFFF) == 0) cpu.FLAGS |= FLAG_Z;
            if (r & 0x8000)        cpu.FLAGS |= FLAG_N;
            if (r > 0xFFFF)        cpu.FLAGS |= FLAG_C;
            break;
        }
        }
        break;

    default: /* OP_SYS: classic traps (sub 000) + XGFX graphics (sub 001-110) */
        switch (dr) {
        case XG_SYS:
            switch (instr & 0xFF) {
            case TRAP_PUTC:  putchar(cpu.R[1] & 0xFF); fflush(stdout); break;
            case TRAP_GETC: {
                int ch = getchar();
                cpu.R[1] = (ch == EOF) ? 0 : (uint16_t)ch;
                break;
            }
            case TRAP_PUTS: {
                uint16_t a = cpu.R[1];
                while (a < RAM_WORDS && mem[a]) putchar((char)(mem[a++] & 0xFF));
                fflush(stdout);
                break;
            }
            case TRAP_HALT:      cpu.running = false; break;
            case TRAP_PRINT_INT: printf("%d", (int16_t)cpu.R[1]); fflush(stdout); break;
            default: break;
            }
            break;
        case XG_PLOT:   /* pixel (Rx,Ry) <- colour Rc[3:0]; off-screen ignored */
            fb_set(cpu.R[m_a], cpu.R[m_b], cpu.R[m_c]);
            break;
        case XG_PEEK: { /* Rd <- colour of pixel (Rx,Ry); off-screen reads 0 */
            uint16_t v = fb_get(cpu.R[m_b], cpu.R[m_c]);
            cpu.R[m_a] = v;
            update_flags_logical(v);
            break;
        }
        case XG_TILE: { /* fill 4x4 tile (tx,ty) - tx 0..39, ty 0..29 */
            uint16_t tx = cpu.R[m_a], ty = cpu.R[m_b];
            if (tx < TILE_COLS && ty < TILE_ROWS) {
                uint16_t word = (uint16_t)((cpu.R[m_c] & 0xF) * 0x1111u);
                for (unsigned row = 0; row < 4; row++)
                    fb[(ty * 4u + row) * FB_ROW_WORDS + tx] = word;
            }
            break;
        }
        case XG_CLS: {  /* whole screen <- colour Rc[3:0] */
            uint16_t word = (uint16_t)((cpu.R[m_a] & 0xF) * 0x1111u);
            for (unsigned i = 0; i < FB_WORDS; i++) fb[i] = word;
            break;
        }
        case XG_VSYNC:  /* wait for next frame. In the simulator: frame++ */
            io_frame++;
            break;
        case XG_RAND: { /* Rd <- next value of the 16-bit LFSR */
            uint16_t lsb = lfsr & 1u;
            lfsr >>= 1;
            if (lsb) lfsr ^= LFSR_TAPS;
            cpu.R[m_a] = lfsr;
            update_flags_logical(lfsr);
            break;
        }
        default: break; /* 111 reserved: behaves as NOP */
        }
        break;
    } /* end switch(op) */

    cpu.R[0] = 0;
    write_trace();

    if (opt_verbose || (telem.anomaly != ANOMALY_NONE && !opt_quiet))
        emit_telemetry();
}

/* ================================================================
 *  SECTION 13 - RESET, PROGRAM LOADING, RUN LOOP
 * ================================================================ */

static void cpu_reset(void) {
    memset(&cpu,      0, sizeof(cpu));
    memset(&telem,    0, sizeof(telem));
    memset(pc_visits, 0, sizeof(pc_visits));
    memset(fb,        0, sizeof(fb));
    cpu.PC      = PC_INIT;
    cpu.SP      = STACK_INIT;
    cpu.running = true;
    io_leds = 0; io_frame = 0; io_cyc_hi = 0;
    lfsr = LFSR_SEED;
    fatal_stop = false;
}

static void load_program(const uint16_t *prog, size_t n_words) {
    for (size_t i = 0; i < n_words && LOAD_ADDR + i < RAM_WORDS; i++)
        mem[LOAD_ADDR + i] = prog[i];
}

/*
 * load_hex - read a .hex file in Verilog $readmemh format:
 *   "@0004"  sets the address, each other token is one hex word,
 *   "//" starts a comment. The same file is used by the Verilog
 *   test bench (Section 4) and the FPGA loader (Section 8).
 * Returns number of words loaded, or -1 on error.
 */
static long load_hex(const char *path) {
    FILE *f = fopen(path, "r");
    if (!f) { fprintf(stderr, "Cannot open '%s'\n", path); return -1; }
    char line[512];
    unsigned long addr = LOAD_ADDR;
    long count = 0, ln = 0;
    while (fgets(line, sizeof(line), f)) {
        ln++;
        char *c = strstr(line, "//");
        if (c) *c = '\0';
        char *tok = strtok(line, " \t\r\n");
        while (tok) {
            char *end;
            if (tok[0] == '@') {
                addr = strtoul(tok + 1, &end, 16);
            } else {
                unsigned long v = strtoul(tok, &end, 16);
                if (*end != '\0' || v > 0xFFFF) {
                    fprintf(stderr, "%s:%ld: bad hex word '%s'\n", path, ln, tok);
                    fclose(f); return -1;
                }
                if (addr >= RAM_WORDS) {
                    fprintf(stderr, "%s:%ld: address 0x%lX is outside RAM\n", path, ln, addr);
                    fclose(f); return -1;
                }
                mem[addr++] = (uint16_t)v;
                count++;
            }
            tok = strtok(NULL, " \t\r\n");
        }
    }
    fclose(f);
    return count;
}

/*
 * save_fb_bmp - write the framebuffer as a 640x480 24-bit BMP
 * (each SAGA-16 pixel becomes a 4x4 block, exactly like the HDMI output).
 * The 16-colour palette is part of the spec (v1.1, Section 10).
 */
static const uint8_t PALETTE[16][3] = {   /* R, G, B */
    {0x00,0x00,0x00},{0x00,0x00,0xAA},{0x00,0xAA,0x00},{0x00,0xAA,0xAA},
    {0xAA,0x00,0x00},{0xAA,0x00,0xAA},{0xAA,0x55,0x00},{0xAA,0xAA,0xAA},
    {0x55,0x55,0x55},{0x55,0x55,0xFF},{0x55,0xFF,0x55},{0x55,0xFF,0xFF},
    {0xFF,0x55,0x55},{0xFF,0x55,0xFF},{0xFF,0xFF,0x55},{0xFF,0xFF,0xFF}
};

static void put_le32(uint8_t *p, uint32_t v) { p[0]=v; p[1]=v>>8; p[2]=v>>16; p[3]=v>>24; }

static int save_fb_bmp(const char *path) {
    const uint32_t W = FB_W * 4, H = FB_H * 4, row = W * 3, size = row * H;
    uint8_t hdr[54] = {'B','M'};
    put_le32(hdr + 2, 54 + size);
    put_le32(hdr + 10, 54);
    put_le32(hdr + 14, 40);
    put_le32(hdr + 18, W);
    put_le32(hdr + 22, H);
    hdr[26] = 1; hdr[28] = 24;
    put_le32(hdr + 34, size);
    FILE *f = fopen(path, "wb");
    if (!f) { fprintf(stderr, "Cannot write '%s'\n", path); return -1; }
    fwrite(hdr, 1, sizeof(hdr), f);
    static uint8_t line[FB_W * 4 * 3];
    for (int y = (int)H - 1; y >= 0; y--) {          /* BMP rows go bottom-up */
        for (uint32_t x = 0; x < W; x++) {
            const uint8_t *c = PALETTE[fb_get(x / 4, (unsigned)y / 4)];
            line[x*3+0] = c[2]; line[x*3+1] = c[1]; line[x*3+2] = c[0];  /* B,G,R */
        }
        fwrite(line, 1, row, f);
    }
    fclose(f);
    return 0;
}

/* ================================================================
 *  SECTION 14 - EXECUTION SUMMARY
 * ================================================================ */

static void print_summary(void) {
    unsigned depth = (STACK_INIT > cpu.SP) ? (unsigned)(STACK_INIT - cpu.SP) : 0;
    printf("\n===================================================\n");
    printf("  SAGA-16  Execution Summary\n");
    printf("===================================================\n");
    printf("  Instructions executed    : %llu\n", (unsigned long long)telem.instr_count);
    printf("  Last PC executed         : 0x%04X\n", telem.PC);
    printf("  Final SP                 : 0x%04X\n", cpu.SP);
    printf("  Stack depth at exit      : %u word(s)\n", depth);
    printf("  Anomalies detected total : %u\n", telem.anomaly_count);
    printf("  Last anomaly type        : %s\n", ANOMALY_NAMES[telem.anomaly]);
    printf("  Frames (VSYNC count)     : %u\n", io_frame);
    printf("  Final FLAGS              : %c%c%c%c\n",
           (cpu.FLAGS & FLAG_Z) ? 'Z' : '.', (cpu.FLAGS & FLAG_N) ? 'N' : '.',
           (cpu.FLAGS & FLAG_C) ? 'C' : '.', (cpu.FLAGS & FLAG_V) ? 'V' : '.');
    printf("  Final register file:\n");
    for (unsigned i = 0; i < NUM_REGS; i++)
        printf("    %s = 0x%04X  (%d)\n", RN[i], cpu.R[i], (int16_t)cpu.R[i]);
    printf("===================================================\n\n");
}

/* ================================================================
 *  SECTION 15 - DEMO PROGRAMS (hand-assembled, loaded at 0x0004)
 *  Branches are PC-relative, so the code is identical to v1.0;
 *  only the addresses in the comments moved up by 4.
 * ================================================================ */

static const uint16_t PROG_COUNTER[] = {
    0x0421,  /* [0x04] ADD  R2, R0, #1     counter = 1           */
    0x062A,  /* [0x05] ADD  R3, R0, #10    limit   = 10          */
    0x0821,  /* [0x06] ADD  R4, R0, #1     step    = 1           */
    0xEA98,  /* [0x07] CMP  R2, R3         LOOP:                 */
    0xB206,  /* [0x08] BRp  +6 (->0x0F)     counter > limit -> EXIT */
    0xEC50,  /* [0x09] MOV  R1, R2                               */
    0xF004,  /* [0x0A] SYS  PRINT_INT                            */
    0x022A,  /* [0x0B] ADD  R1, R0, #10    '\n'                  */
    0xF000,  /* [0x0C] SYS  PUTC                                 */
    0x0484,  /* [0x0D] ADD  R2, R2, R4                           */
    0xBFF8,  /* [0x0E] BRnzp -8 (->0x07)                          */
    0xE600,  /* [0x0F] HALT                EXIT:                 */
};

static const uint16_t PROG_FIBONACCI[] = {
    0x0421,  /* [0x04] ADD  R2, R0, #1     a = 1                 */
    0x0621,  /* [0x05] ADD  R3, R0, #1     b = 1                 */
    0x0828,  /* [0x06] ADD  R4, R0, #8     counter = 8           */
    0xEC50,  /* [0x07] MOV  R1, R2         LOOP:                 */
    0xF004,  /* [0x08] SYS  PRINT_INT                            */
    0x022A,  /* [0x09] ADD  R1, R0, #10                          */
    0xF000,  /* [0x0A] SYS  PUTC                                 */
    0x0C83,  /* [0x0B] ADD  R6, R2, R3     next = a + b          */
    0xEC98,  /* [0x0C] MOV  R2, R3                               */
    0xECF0,  /* [0x0D] MOV  R3, R6                               */
    0x1921,  /* [0x0E] SUB  R4, R4, #1                           */
    0xB3F7,  /* [0x0F] BRp  -9 (->0x07)                           */
    0xE600,  /* [0x10] HALT                                      */
};

static const uint16_t PROG_OVERFLOW[] = {
    0xE200,  /* [0x04] PUSH R0    push zero forever, never pop    */
    0xBFFE,  /* [0x05] BRnzp -2  (->0x04)                          */
    0xE600,  /* [0x06] HALT       unreachable                     */
};

/* ================================================================
 *  SECTION 16 - MAIN
 * ================================================================ */

#ifndef SAGA16_NO_MAIN   /* tools that #include this file (e.g. gen_alu_vectors.c) skip main */

static void print_banner(void) {
    printf("+==============================================================+\n");
    printf("|                 SAGA-16 CPU SIMULATOR  v1.1                 |\n");
    printf("|     Simple Architecture for General-purpose Apps (16-bit)   |\n");
    printf("|     Capstone Project - CSE Dept, TIET Patiala               |\n");
    printf("+==============================================================+\n\n");
}

static void usage(void) {
    fprintf(stderr,
        "Usage: saga16 [--demo counter|fib|overflow] [--load prog.hex]\n"
        "              [--trace trace.txt] [--fb screen.bmp]\n"
        "              [--max-cycles N] [-v] [-j] [-q]\n");
}

int main(int argc, char *argv[]) {
    const char *demo = "counter", *hexfile = NULL, *tracefile = NULL, *fbfile = NULL, *fbhexfile = NULL;
    unsigned long long max_cycles = DEFAULT_MAX_CYC;

    for (int i = 1; i < argc; i++) {
        if      (!strcmp(argv[i], "-v")) opt_verbose = true;
        else if (!strcmp(argv[i], "-j")) opt_json    = true;
        else if (!strcmp(argv[i], "-q")) opt_quiet   = true;
        else if (!strcmp(argv[i], "--demo")       && i + 1 < argc) demo      = argv[++i];
        else if (!strcmp(argv[i], "--load")       && i + 1 < argc) hexfile   = argv[++i];
        else if (!strcmp(argv[i], "--trace")      && i + 1 < argc) tracefile = argv[++i];
        else if (!strcmp(argv[i], "--fb")         && i + 1 < argc) fbfile    = argv[++i];
        else if (!strcmp(argv[i], "--fbhex")      && i + 1 < argc) fbhexfile = argv[++i];
        else if (!strcmp(argv[i], "--max-cycles") && i + 1 < argc) max_cycles = strtoull(argv[++i], NULL, 10);
        else { usage(); return 1; }
    }

#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);   /* identical output on Windows and Linux */
#endif
    memset(mem, 0, sizeof(mem));
    cpu_reset();
    if (!opt_quiet) print_banner();

    if (hexfile) {
        long n = load_hex(hexfile);
        if (n < 0) return 1;
        if (!opt_quiet) printf("[ Loaded %ld words from %s ]\n", n, hexfile);
    } else if (!strcmp(demo, "counter")) {
        if (!opt_quiet) printf("[ Demo 1: Counter - prints integers 1 through 10 ]\n");
        load_program(PROG_COUNTER, sizeof(PROG_COUNTER) / sizeof(PROG_COUNTER[0]));
    } else if (!strcmp(demo, "fib")) {
        if (!opt_quiet) printf("[ Demo 2: Fibonacci - first 8 terms ]\n");
        load_program(PROG_FIBONACCI, sizeof(PROG_FIBONACCI) / sizeof(PROG_FIBONACCI[0]));
    } else if (!strcmp(demo, "overflow")) {
        if (!opt_quiet) printf("[ Demo 3: Stack Overflow - anomaly detection in action ]\n");
        opt_verbose = false;
        load_program(PROG_OVERFLOW, sizeof(PROG_OVERFLOW) / sizeof(PROG_OVERFLOW[0]));
    } else {
        fprintf(stderr, "Unknown demo '%s'.\n", demo);
        usage();
        return 1;
    }

    if (tracefile) {
        trace_fp = fopen(tracefile, "wb");
        if (!trace_fp) { fprintf(stderr, "Cannot write '%s'\n", tracefile); return 1; }
    }

    if (!opt_quiet) printf("\nProgram output:\n--------------------------------------------------\n");

    bool hit_cap = false;
    while (cpu.running) {
        if (telem.instr_count >= max_cycles) { hit_cap = true; break; }
        step();
    }

    if (trace_fp) fclose(trace_fp);
    if (fbhexfile) {                       /* framebuffer words, one per line (for the Verilog check) */
        FILE *fh = fopen(fbhexfile, "wb");
        if (fh) { for (unsigned i = 0; i < FB_WORDS; i++) fprintf(fh, "%04X\n", fb[i]); fclose(fh); }
    }
    if (fbfile && save_fb_bmp(fbfile) == 0 && !opt_quiet)
        printf("\n[ Screen saved to %s ]", fbfile);

    if (!opt_quiet) {
        printf("\n--------------------------------------------------\n");
        if (hit_cap) printf("Stopped: --max-cycles limit (%llu) reached.\n", max_cycles);
        print_summary();
    }
    if (fatal_stop) return 2;
    if (hit_cap)    return 3;
    return 0;
}

#endif /* SAGA16_NO_MAIN */
