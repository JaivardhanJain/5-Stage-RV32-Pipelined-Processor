# Count the primes below 200 with a sieve: nested loops, byte loads and stores.
# expect a0=46
    nop
bench_start:
    la   s0, flags
    li   s1, 200
    li   a0, 0
    li   t0, 2            # i
next:
    add  t1, s0, t0
    lbu  t2, 0(t1)
    bnez t2, composite
    addi a0, a0, 1
    add  t3, t0, t0       # j = 2i
    bge  t3, s1, composite
    li   t4, 1
mark:
    add  t1, s0, t3
    sb   t4, 0(t1)
    add  t3, t3, t0
    blt  t3, s1, mark
composite:
    addi t0, t0, 1
    blt  t0, s1, next
bench_end:
    j    bench_end
    .bss
flags: .space 200
