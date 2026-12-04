#!/usr/bin/env python3
"""flat_hex.py - turn an assembler .hex (with @address lines) into a flat list
starting at address 0, one word per line, no comments. Gowin's $readmemh
reads this format safely.   python tools/flat_hex.py in.hex out.hex"""
import sys
words, addr = {}, 0
for line in open(sys.argv[1]):
    line = line.split("//")[0].strip()
    if not line:
        continue
    if line.startswith("@"):
        addr = int(line[1:], 16)
        continue
    words[addr] = line.upper()
    addr += 1
top = max(words)
with open(sys.argv[2], "w", newline="\n") as f:
    for a in range(top + 1):
        f.write(words.get(a, "0000") + "\n")
print(f"{sys.argv[2]}: {top + 1} words")
