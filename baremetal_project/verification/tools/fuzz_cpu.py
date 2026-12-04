#!/usr/bin/env python3
"""fuzz_cpu.py - make random SAGA-16 programs to compare the C model and the Verilog CPU."""
import random, sys
R = lambda: f"R{random.randint(0,7)}"
def imm(lo=-16, hi=15): return f"#{random.randint(lo,hi)}"
def line(i, n):
    k = random.random()
    alu = ["ADD","SUB","AND","OR","XOR"]
    if k < 0.30: return f"{random.choice(alu)} {R()}, {R()}, {R() if random.random()<.5 else imm()}"
    if k < 0.36: return f"{random.choice(['SHL','SHR'])} {R()}, {R()}, {R() if random.random()<.5 else imm(0,15)}"
    if k < 0.40: return f"NOT {R()}, {R()}"
    if k < 0.46: return f"CMP {R()}, {R()}"
    if k < 0.50: return f"MOV {R()}, {R()}"
    if k < 0.55: return f"MUL {R()}, {R()}, {R()}"
    if k < 0.58: return f"LEA {R()}, L{min(n, i+random.randint(1,5))}"
    if k < 0.64: return f"LD {R()}, [{R()} + #{random.randint(-32,31)}]"
    if k < 0.68: return f"ST [{R()} + #{random.randint(-32,31)}], {R()}"
    if k < 0.74: return f"{random.choice(['BR','BRN','BRZ','BRP','BRNZ','BRNP','BRZP'])} L{min(n, i+random.randint(1,6))}"
    if k < 0.78: return f"PUSH {R()}"
    if k < 0.81: return f"POP {R()}"
    if k < 0.83: return "SYS PRINT_INT"
    if k < 0.84: return "SYS PUTC"
    if k < 0.87: return f"RAND {R()}"
    if k < 0.90: return f"PLOT {R()}, {R()}, {R()}"
    if k < 0.93: return f"PEEK {R()}, {R()}, {R()}"
    if k < 0.96: return f"TILE {R()}, {R()}, {R()}"
    if k < 0.97: return "VSYNC"
    if k < 0.98: return f"CLS {R()}"
    return "NOP"
seed = int(sys.argv[1]); n = int(sys.argv[2]); random.seed(seed)
print(f"; random program, seed {seed}")
for r in range(1, 8):                       # random starting registers
    print(f"        ADD R{r}, R0, #{random.randint(-16,15)}")
    print(f"        SHL R{r}, R{r}, #{random.randint(0,11)}")
for i in range(n):
    print(f"L{i}:     {line(i, n)}")
print(f"L{n}:     HALT")
