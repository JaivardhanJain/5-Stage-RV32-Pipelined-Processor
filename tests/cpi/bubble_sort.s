# Bubble sort 32 pseudo-random words: branches that depend on the data.
# a0 = 1 if the array ends up sorted.
# expect a0=1
    nop
    la   s0, array
    li   t0, 32
    mv   t1, s0
    li   t2, 12345
fill:                     # xorshift, not measured
    slli t3, t2, 13
    xor  t2, t2, t3
    srli t3, t2, 17
    xor  t2, t2, t3
    slli t3, t2, 5
    xor  t2, t2, t3
    sw   t2, 0(t1)
    addi t1, t1, 4
    addi t0, t0, -1
    bnez t0, fill
bench_start:
    addi t0, s0, 124      # address of the last element
outer:
    mv   t1, s0
inner:
    lw   t2, 0(t1)
    lw   t3, 4(t1)
    ble  t2, t3, no_swap
    sw   t3, 0(t1)
    sw   t2, 4(t1)
no_swap:
    addi t1, t1, 4
    bne  t1, t0, inner
    addi t0, t0, -4
    bne  t0, s0, outer

    li   a0, 1            # check it
    addi t0, s0, 124
    mv   t1, s0
check:
    lw   t2, 0(t1)
    lw   t3, 4(t1)
    ble  t2, t3, in_order
    li   a0, 0
in_order:
    addi t1, t1, 4
    bne  t1, t0, check
bench_end:
    j    bench_end
    .bss
array: .space 128
