# Calibration: with the predictor empty, 2 lost cycles per taken branch and per
# jump, 0 if not taken.
# expect a0=3 cycles=11 instrs=5 branch=4 jump=2 branches=3 taken=2 wrong=2 jumps=1 jwrong=1
    nop
    nop
    li   a0, 3
    nop
    nop
    nop
bench_start:
    beq  x0, x0, 1f       # taken
    li   a0, 99
1:  bne  x0, x0, 2f       # not taken
    bge  x0, x0, 2f       # taken
    li   a0, 99
2:  j    3f               # jump
    li   a0, 99
3:  nop
bench_end:
    j    bench_end
