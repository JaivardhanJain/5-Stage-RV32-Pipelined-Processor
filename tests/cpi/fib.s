# Recursive fib(12): calls, returns and stack traffic. Uses jal, not the call
# pseudo-instruction, which would stay an auipc+jalr pair without linker relaxation.
# expect a0=144
    nop
    li   sp, 0x2000
bench_start:
    li   a0, 12
    jal  fib
bench_end:
    j    bench_end

fib:
    li   t0, 2
    blt  a0, t0, base
    addi sp, sp, -12
    sw   ra, 8(sp)
    sw   s0, 4(sp)
    sw   s1, 0(sp)
    mv   s0, a0
    addi a0, s0, -1
    jal  fib
    mv   s1, a0
    addi a0, s0, -2
    jal  fib
    add  a0, a0, s1
    lw   ra, 8(sp)
    lw   s0, 4(sp)
    lw   s1, 0(sp)
    addi sp, sp, 12
base:
    ret
