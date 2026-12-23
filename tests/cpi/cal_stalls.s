# Calibration: one load-use stall. The distance-3 read costs nothing, because the
# register file is write-through (it was a 1-cycle stall before that).
# expect a0=14 cycles=8 instrs=7 loaduse=1 writeback=0
    nop
    nop
    la   t0, value
    nop
    nop
    nop
    nop
bench_start:
    lw   t1, 0(t0)
    addi a0, t1, 0        # load-use: 1 bubble
    nop
    li   t2, 7
    nop
    nop
    add  a0, a0, t2       # t2 is being written this cycle: no bubble
bench_end:
    j    bench_end
    .data
value: .word 7
