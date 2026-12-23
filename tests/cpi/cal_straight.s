# Calibration: no hazards, so CPI must be exactly 1.
# expect a0=8 cycles=8 instrs=8
    nop
    nop
    li   a0, 0
bench_start:
    addi a0, a0, 1
    addi a0, a0, 1
    addi a0, a0, 1
    addi a0, a0, 1
    addi a0, a0, 1
    addi a0, a0, 1
    addi a0, a0, 1
    addi a0, a0, 1
bench_end:
    j    bench_end
