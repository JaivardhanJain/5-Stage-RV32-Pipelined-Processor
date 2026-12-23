# Walk a 64-node linked list and add up the values.
# expect a0=2080
    nop
    la   t0, nodes
    li   t1, 64
    mv   t2, t0
build:                    # node = {next, value}, not measured
    addi t3, t2, 8
    sw   t3, 0(t2)
    sw   t1, 4(t2)
    mv   t4, t2
    mv   t2, t3
    addi t1, t1, -1
    bnez t1, build
    sw   x0, 0(t4)        # the last next is null
bench_start:
    li   a0, 0
walk:
    lw   t1, 4(t0)
    lw   t0, 0(t0)
    add  a0, a0, t1
    bnez t0, walk
bench_end:
    j    bench_end
    .bss
nodes: .space 512
