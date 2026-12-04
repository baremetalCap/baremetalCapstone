#!/usr/bin/env bash
# test_cpu.sh - run every program on the C reference model AND the Verilog CPU,
# then compare trace, printed output and final screen memory. All must match.
# Run from the repository root:  bash tools/test_cpu.sh
set -u
PY=${PY:-python3}
mkdir -p build
gcc -std=c99 -O2 -o build/saga16 sim/saga16_sim.c || exit 1
iverilog -g2005 -DSIM -o build/tb_cpu.vvp tb/tb_cpu.v rtl/saga16_core.v rtl/saga16_cpu.v \
         rtl/ram32k.v rtl/framebuffer.v rtl/alu.v 2>/dev/null || { echo "FAIL  Verilog does not compile"; exit 1; }
pass=0; fail=0
for p in counter fib callret gfx_test nulldrf badjump overflow underflow led_counter uart_demo; do
  $PY tools/saga16asm.py asm/$p.s -o build/$p.hex >/dev/null || { echo "FAIL  assemble $p"; fail=$((fail+1)); continue; }
  MAX=200000
  build/saga16 --load build/$p.hex -q --max-cycles $MAX --trace build/$p.trace_c --fbhex build/$p.fb_c > build/$p.out_c < /dev/null
  vvp -n build/tb_cpu.vvp +HEX=build/$p.hex +TRACE=build/$p.trace_v +OUT=build/$p.out_v +FB=build/$p.fb_v +MAX=$MAX > build/$p.log
  tr 'a-f' 'A-F' < build/$p.trace_v > build/$p.trace_V
  tr 'a-f' 'A-F' < build/$p.fb_v    > build/$p.fb_V
  n=$(wc -l < build/$p.trace_c)
  if   ! cmp -s build/$p.trace_c build/$p.trace_V; then
       echo "FAIL  $p: traces differ. First difference:"; diff build/$p.trace_c build/$p.trace_V | head -4; fail=$((fail+1))
  elif ! cmp -s build/$p.out_c build/$p.out_v;    then echo "FAIL  $p: printed output differs"; fail=$((fail+1))
  elif ! cmp -s build/$p.fb_c  build/$p.fb_V;     then echo "FAIL  $p: screen memory differs"; fail=$((fail+1))
  else echo "PASS  $p: $n instructions identical, output identical, screen identical"; pass=$((pass+1)); fi
done
echo; echo "Result: $pass passed, $fail failed"
[ $fail -eq 0 ]
