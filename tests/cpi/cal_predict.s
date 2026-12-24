# Calibration: a 10-pass loop. The branch is guessed wrong on pass 1 (never seen)
# and pass 10 (the exit), so only 2 guesses cost cycles: 30 instructions + 2*2.
# expect a0=10 cycles=34 instrs=30 branch=4 jump=0 branches=10 taken=9 wrong=2 jumps=0
    nop
    nop
    li   a0, 0
    li   a1, 10
    nop
    nop
    nop
bench_start:
    addi a0, a0, 1
    addi a1, a1, -1
    bnez a1, bench_start
bench_end:
    j    bench_end
