#!/usr/bin/env python3
"""
saga16asm.py - two-pass assembler for the SAGA-16 ISA (spec v1.1)

    python saga16asm.py program.s                 -> program.hex + program.lst
    python saga16asm.py program.s -o out.hex      -> out.hex + out.lst

Output (.hex) is in Verilog $readmemh format, so the SAME file is used by:
    * the C simulator          ./saga16 --load program.hex
    * the Verilog test bench   $readmemh("program.hex", ram)      (Section 4)
    * the USB program loader                                      (Section 8)

Source syntax (one instruction per line, ';' starts a comment):
    LABEL:  ADD  R1, R2, #-3        ; immediate: decimal, 0x.., 0b.., or 'c'
            LD   R1, [R2 + #4]
            BRNZ LABEL
            .org  0x0100            ; move the location counter forward
            .word 1, 0xBEEF, LABEL  ; raw 16-bit words
            .string "Hi\\n"         ; one character per word, then a 0 word
            .fill 10                ; 10 zero words (.fill 10, 7 -> ten 7s)
Programs start at 0x0004 (the reset address) unless .org says otherwise.
"""
import argparse
import re
import sys

LOAD_ADDR = 0x0004
RAM_WORDS = 0x8000

OP = dict(ADD=0x0, SUB=0x1, AND=0x2, OR=0x3, XOR=0x4, NOT=0x5, SHL=0x6, SHR=0x7,
          LD=0x8, ST=0x9, LEA=0xA, BR=0xB, JMP=0xC, CALL=0xD, MISC=0xE, SYS=0xF)
ALU = {k: OP[k] for k in ("ADD", "SUB", "AND", "OR", "XOR", "SHL", "SHR")}
BRC = {"BR": (1, 1, 1), "BRN": (1, 0, 0), "BRZ": (0, 1, 0), "BRP": (0, 0, 1),
       "BRNZ": (1, 1, 0), "BRNP": (1, 0, 1), "BRZP": (0, 1, 1), "BRNZP": (1, 1, 1)}
MISC = dict(RET=0, PUSH=1, POP=2, HALT=3, NOP=4, CMP=5, MOV=6, MUL=7)
TRAPS = dict(PUTC=0x00, GETC=0x01, PUTS=0x02, HALT=0x03, PRINT_INT=0x04)
XGFX = dict(PLOT=1, PEEK=2, TILE=3, CLS=4, VSYNC=5, RAND=6)

REG_RE = re.compile(r"[Rr]([0-7])")


class AsmError(Exception):
    pass


# ------------------------- small parsing helpers -------------------------

def strip_comment(line):
    """Remove a ';' comment, but not a ';' inside a "quoted string"."""
    in_str = False
    for i, ch in enumerate(line):
        if ch == '"' and (i == 0 or line[i - 1] != "\\"):
            in_str = not in_str
        elif ch == ";" and not in_str:
            return line[:i]
    return line


def split_args(s):
    """Split on commas that are not inside [ ] or quotes."""
    out, cur, depth, in_str = [], "", 0, False
    for ch in s:
        if ch == '"':
            in_str = not in_str
        if not in_str:
            if ch == "[":
                depth += 1
            elif ch == "]":
                depth -= 1
            elif ch == "," and depth == 0:
                out.append(cur.strip())
                cur = ""
                continue
        cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def is_reg(tok):
    return REG_RE.fullmatch(tok.strip()) is not None


def reg(tok, ln):
    m = REG_RE.fullmatch(tok.strip())
    if not m:
        raise AsmError(f"line {ln}: expected a register R0-R7, found '{tok.strip()}'")
    return int(m.group(1))


def num(tok, ln):
    t = tok.strip()
    if t.startswith("#"):
        t = t[1:].strip()
    m = re.fullmatch(r"'(\\?.)'", t)
    if m:
        c = m.group(1)
        return {"\\n": 10, "\\r": 13, "\\t": 9, "\\0": 0, "\\\\": 92, "\\'": 39}.get(c, ord(c[-1]))
    try:
        if re.fullmatch(r"[+-]?0[xX][0-9a-fA-F]+", t):
            return int(t, 16)
        if re.fullmatch(r"[+-]?0[bB][01]+", t):
            return int(t, 2)
        if re.fullmatch(r"[+-]?\d+", t):
            return int(t, 10)
    except ValueError:
        pass
    raise AsmError(f"line {ln}: expected a number, found '{tok.strip()}'")


def fit(v, bits, ln, what):
    lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    if not lo <= v <= hi:
        raise AsmError(f"line {ln}: {what} {v} out of range [{lo}, {hi}]")
    return v & ((1 << bits) - 1)


def need(args, n, mn, ln):
    if len(args) != n:
        raise AsmError(f"line {ln}: {mn} needs {n} operand(s), got {len(args)}")


def mem_operand(tok, ln):
    m = re.fullmatch(r"\[\s*[Rr]([0-7])\s*(?:[+,]\s*(#?\s*[-+]?\w+))?\s*\]", tok.strip())
    if not m:
        raise AsmError(f"line {ln}: expected [Rn + #offset], found '{tok.strip()}'")
    off = 0 if m.group(2) is None else num(m.group(2), ln)
    return int(m.group(1)), off


def unescape(body):
    return (body.replace("\\n", "\n").replace("\\r", "\r").replace("\\t", "\t")
                .replace("\\0", "\0").replace('\\"', '"').replace("\\\\", "\\"))


# --------------------------------- assembler ---------------------------------

def assemble(text):
    """Returns (words: dict addr->word, labels: dict, listing: list of str)."""
    labels, items = {}, []
    pc = LOAD_ADDR

    # ---------- pass 1: find every label's address ----------
    for idx, raw in enumerate(text.splitlines()):
        ln = idx + 1
        s = strip_comment(raw).strip()
        while True:
            m = re.match(r"([A-Za-z_.][\w.]*)\s*:\s*", s)
            if not m:
                break
            name = m.group(1).upper()
            if name in labels:
                raise AsmError(f"line {ln}: label '{m.group(1)}' defined twice")
            labels[name] = pc
            s = s[m.end():].strip()
        if not s:
            continue
        parts = s.split(None, 1)
        mn = parts[0].upper()
        rest = parts[1].strip() if len(parts) > 1 else ""

        if mn == ".ORG":
            new_pc = num(rest, ln)
            if new_pc < pc:
                raise AsmError(f"line {ln}: .org 0x{new_pc:04X} would move backwards (now at 0x{pc:04X})")
            pc = new_pc
            continue
        if mn == ".WORD":
            size = len(split_args(rest))
        elif mn == ".STRING":
            q = re.fullmatch(r'"(.*)"', rest)
            if not q:
                raise AsmError(f'line {ln}: .string needs a "quoted" value')
            rest = unescape(q.group(1))
            size = len(rest) + 1
        elif mn == ".FILL":
            a = split_args(rest)
            if len(a) not in (1, 2):
                raise AsmError(f"line {ln}: .fill needs 'count' or 'count, value'")
            size = num(a[0], ln)
        else:
            size = 1
        items.append((ln, mn, rest, pc, size, raw.rstrip()))
        pc += size
        if pc > RAM_WORDS:
            raise AsmError(f"line {ln}: program runs past the end of RAM (0x7FFF)")

    # ---------- pass 2: encode ----------
    def resolve(tok, ln):
        k = tok.strip().upper()
        return labels[k] if k in labels else num(tok, ln)

    words, listing = {}, []
    for ln, mn, rest, at, size, src in items:
        a = split_args(rest)

        def rel(tok, bits):
            return fit(resolve(tok, ln) - (at + 1), bits, ln, "branch/label offset")

        if mn == ".WORD":
            for k, v in enumerate(a):
                val = resolve(v, ln)
                if not -32768 <= val <= 0xFFFF:
                    raise AsmError(f"line {ln}: .word value {val} does not fit in 16 bits")
                words[at + k] = val & 0xFFFF
        elif mn == ".STRING":
            for k, ch in enumerate(rest):
                words[at + k] = ord(ch) & 0xFF
            words[at + len(rest)] = 0
        elif mn == ".FILL":
            val = num(a[1], ln) & 0xFFFF if len(a) == 2 else 0
            for k in range(size):
                words[at + k] = val
        else:
            words[at] = encode(mn, a, ln, at, rel) & 0xFFFF
        listing.append((at, size, words.get(at, 0), src))
    return words, labels, listing


def encode(mn, a, ln, at, rel):
    if mn in ALU:                                   # ADD SUB AND OR XOR SHL SHR
        need(a, 3, mn, ln)
        d, s1 = reg(a[0], ln), reg(a[1], ln)
        base = (ALU[mn] << 12) | (d << 9) | (s1 << 6)
        if is_reg(a[2]):
            return base | reg(a[2], ln)
        v = num(a[2], ln)
        if mn in ("SHL", "SHR") and not 0 <= v <= 15:
            raise AsmError(f"line {ln}: shift amount {v} must be 0..15")
        return base | (1 << 5) | fit(v, 5, ln, "immediate")
    if mn == "NOT":
        need(a, 2, mn, ln)
        return (OP["NOT"] << 12) | (reg(a[0], ln) << 9) | (reg(a[1], ln) << 6)
    if mn == "LD":
        need(a, 2, mn, ln)
        r, off = mem_operand(a[1], ln)
        return (OP["LD"] << 12) | (reg(a[0], ln) << 9) | (r << 6) | fit(off, 6, ln, "offset")
    if mn == "ST":
        need(a, 2, mn, ln)
        r, off = mem_operand(a[0], ln)
        return (OP["ST"] << 12) | (reg(a[1], ln) << 9) | (r << 6) | fit(off, 6, ln, "offset")
    if mn == "LEA":
        need(a, 2, mn, ln)
        return (OP["LEA"] << 12) | (reg(a[0], ln) << 9) | rel(a[1], 9)
    if mn in BRC:
        need(a, 1, mn, ln)
        n, z, p = BRC[mn]
        return (OP["BR"] << 12) | (n << 11) | (z << 10) | (p << 9) | rel(a[0], 9)
    if mn == "JMP":
        need(a, 1, mn, ln)
        return (OP["JMP"] << 12) | (reg(a[0], ln) << 6)
    if mn == "CALL":
        need(a, 1, mn, ln)
        if is_reg(a[0]):
            return (OP["CALL"] << 12) | (reg(a[0], ln) << 6)
        return (OP["CALL"] << 12) | (1 << 11) | rel(a[0], 11)
    if mn in ("RET", "HALT", "NOP"):
        need(a, 0, mn, ln)
        return (OP["MISC"] << 12) | (MISC[mn] << 9)
    if mn == "PUSH":
        need(a, 1, mn, ln)
        return (OP["MISC"] << 12) | (MISC["PUSH"] << 9) | (reg(a[0], ln) << 3)
    if mn == "POP":
        need(a, 1, mn, ln)
        return (OP["MISC"] << 12) | (MISC["POP"] << 9) | (reg(a[0], ln) << 6)
    if mn in ("CMP", "MOV"):
        need(a, 2, mn, ln)
        return (OP["MISC"] << 12) | (MISC[mn] << 9) | (reg(a[0], ln) << 6) | (reg(a[1], ln) << 3)
    if mn == "MUL":
        need(a, 3, mn, ln)
        return ((OP["MISC"] << 12) | (MISC["MUL"] << 9) |
                (reg(a[0], ln) << 6) | (reg(a[1], ln) << 3) | reg(a[2], ln))
    if mn == "SYS":
        need(a, 1, mn, ln)
        t = a[0].strip().upper()
        tv = TRAPS[t] if t in TRAPS else num(a[0], ln)
        if not 0 <= tv <= 0xFF:
            raise AsmError(f"line {ln}: trap vector {tv} must be 0..255")
        return (OP["SYS"] << 12) | tv
    if mn in ("PLOT", "PEEK", "TILE"):
        need(a, 3, mn, ln)
        return ((OP["SYS"] << 12) | (XGFX[mn] << 9) |
                (reg(a[0], ln) << 6) | (reg(a[1], ln) << 3) | reg(a[2], ln))
    if mn in ("CLS", "RAND"):
        need(a, 1, mn, ln)
        return (OP["SYS"] << 12) | (XGFX[mn] << 9) | (reg(a[0], ln) << 6)
    if mn == "VSYNC":
        need(a, 0, mn, ln)
        return (OP["SYS"] << 12) | (XGFX["VSYNC"] << 9)
    raise AsmError(f"line {ln}: unknown instruction '{mn}'")


# -------------------------------- output files --------------------------------

def write_hex(path, words, src_name):
    with open(path, "w", newline="\n") as f:
        f.write(f"// SAGA-16 program assembled from {src_name}\n")
        expect = None
        for addr in sorted(words):
            if addr != expect:
                f.write(f"@{addr:04X}\n")
            f.write(f"{words[addr]:04X}\n")
            expect = addr + 1


def write_listing(path, listing, labels):
    with open(path, "w", newline="\n") as f:
        f.write("ADDR  WORD  SOURCE\n")
        for at, size, word, src in listing:
            more = f" (+{size - 1} more)" if size > 1 else ""
            f.write(f"{at:04X}  {word:04X}  {src}{more}\n")
        f.write("\nLABELS\n")
        for name, addr in sorted(labels.items(), key=lambda kv: kv[1]):
            f.write(f"  {name:<16} 0x{addr:04X}\n")


def main():
    ap = argparse.ArgumentParser(description="SAGA-16 assembler")
    ap.add_argument("source", help="assembly file (.s)")
    ap.add_argument("-o", "--output", help="output .hex file (default: <source>.hex)")
    args = ap.parse_args()

    out = args.output or re.sub(r"\.[^.\\/]*$", "", args.source) + ".hex"
    lst = re.sub(r"\.hex$", "", out) + ".lst"
    try:
        with open(args.source, encoding="utf-8") as f:
            words, labels, listing = assemble(f.read())
    except AsmError as e:
        print(f"{args.source}: error: {e}", file=sys.stderr)
        sys.exit(1)
    write_hex(out, words, args.source)
    write_listing(lst, listing, labels)
    print(f"Assembled {len(words)} words, {len(labels)} labels -> {out}, {lst}")


if __name__ == "__main__":
    main()
