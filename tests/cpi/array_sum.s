# Sum 64 words: a short counted loop with one load per pass.
# expect a0=2080
    nop
    la   t0, array
    addi t1, t0, 256
    li   t2, 1
    mv   t3, t0
fill:                     # array[i] = i + 1, not measured
    sw   t2, 0(t3)
    addi t2, t2, 1
    addi t3, t3, 4
    bne  t3, t1, fill
bench_start:
    li   a0, 0
loop:
    lw   t2, 0(t0)
    addi t0, t0, 4
    add  a0, a0, t2
    bne  t0, t1, loop
bench_end:
    j    bench_end
    .bss
array: .space 256
