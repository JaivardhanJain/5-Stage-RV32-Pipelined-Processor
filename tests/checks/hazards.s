# A short program that makes every hazard, branch and jump case in core_checks.sv happen.
# It runs on the core in riscv_tb.sv and checks its own results: it stores 1 to TOHOST if they
# are all right, or (test number << 1) | 1 if not. x3 (gp) holds the test number.

.equ TOHOST, 0x10000

.macro check reg, value             # stop if the register is wrong
        li   x30, \value
        bne  \reg, x30, fail
.endm

.section .text.init
.globl _start
_start: la   x20, data
        li   x1,  11
        li   x2,  22
        nop
        nop
        nop

# ---- 1. Operands from MEM (one instruction ago), WB (two ago) and the register file ----
        li   x3,  1
        add  x5,  x1, x2            # register file
        add  x6,  x5, x5            # MEM
        add  x7,  x5, x5            # WB
        check x6, 66
        check x7, 66
        addi x5,  x1, 1
        addi x6,  x5, 1
        addi x7,  x5, 2
        check x6, 13
        check x7, 14

        li   x3,  2                 # load address
        addi x5,  x20, 0
        lw   x6,  0(x5)
        lw   x7,  0(x5)
        check x6, 1234
        check x7, 1234

        li   x3,  3                 # store address, then store data
        addi x5,  x20, 0
        sw   x1,  32(x5)
        sw   x2,  36(x5)
        addi x5,  x0, 77
        sw   x5,  40(x20)
        sw   x5,  44(x20)
        lw   x6,  0(x20)
        sw   x6,  48(x20)           # load then store: WB to MEM
        lw   x7,  32(x20)
        lw   x8,  36(x20)
        lw   x9,  40(x20)
        lw   x10, 44(x20)
        lw   x11, 48(x20)
        check x7, 11
        check x8, 22
        check x9, 77
        check x10, 77
        check x11, 1234

        li   x3,  4                 # branch operands
        addi x5,  x1, 0
        bne  x5,  x5, fail
        bne  x5,  x5, fail
        bne  x1,  x1, fail

        li   x3,  5                 # JALR address
        la   x5,  1f
        jalr x0,  0(x5)
        j    fail
1:      la   x5,  2f
        nop
        jalr x0,  0(x5)
        j    fail
2:      la   x5,  3f
        nop
        nop
        nop
        jalr x0,  0(x5)
        j    fail
3:

# ---- 2. Every instruction type that has to wait for a load ----
        li   x3,  6
        lw   x5,  0(x20)
        add  x6,  x5, x1
        check x6, 1245
        lw   x5,  0(x20)
        addi x6,  x5, 1
        check x6, 1235
        lw   x5,  4(x20)            # a pointer to data
        lw   x6,  0(x5)
        check x6, 1234
        lw   x5,  4(x20)
        sw   x2,  52(x5)
        lw   x6,  52(x20)
        check x6, 22
        lw   x5,  8(x20)            # the address of label 4
        jalr x0,  0(x5)
        j    fail
load_target:
        lw   x5,  0(x20)
        bne  x5,  x0, 5f            # waits, and is guessed wrong the first time
        j    fail
5:

# ---- 3. Every branch, right and wrong guesses both ways ----
# Compares random pairs from -2 to 1. The count of taken branches must match the count worked
# out with slt or sltu in x7
.macro pair
        andi x14, x13, 1            # the next random number (an LFSR)
        srli x13, x13, 1
        neg  x14, x14
        and  x14, x14, x15
        xor  x13, x13, x14
        andi x5,  x13, 3
        addi x5,  x5, -2
        srli x6,  x13, 7
        andi x6,  x6, 3
        addi x6,  x6, -2
.endm
.macro try branch, number, calc:vararg
        li   x3,  \number
        li   x10, 100
        li   x11, 0
        li   x12, 0
        li   x13, 0x1234567
        li   x15, 0xEDB88320
6:      pair
        \branch x5, x6, 7f
        j    8f
7:      addi x11, x11, 1
8:      \calc
        add  x12, x12, x7
        addi x10, x10, -1
        bnez x10, 6b
        bne  x11, x12, fail
.endm
.macro equal
        xor  x7,  x5, x6
        sltiu x7, x7, 1
.endm
.macro not_equal
        xor  x7,  x5, x6
        sltu x7,  x0, x7
.endm
.macro less
        slt  x7,  x5, x6
.endm
.macro not_less
        slt  x7,  x5, x6
        xori x7,  x7, 1
.endm
.macro less_u
        sltu x7,  x5, x6
.endm
.macro not_less_u
        sltu x7,  x5, x6
        xori x7,  x7, 1
.endm
        try  beq,  7,  equal
        try  bne,  8,  not_equal
        try  blt,  9,  less
        try  bge,  10, not_less
        try  bltu, 11, less_u
        try  bgeu, 12, not_less_u

# ---- 4. A function called from two places, so its return is sometimes guessed wrong ----
        li   x3,  13
        li   x10, 8
        li   x11, 0
9:      jal  x1,  add_one
        jal  x1,  add_one
        addi x10, x10, -1
        bnez x10, 9b
        check x11, 16
        li   x10, 8                 # one caller: the return is guessed right
10:     jal  x1,  add_one
        addi x10, x10, -1
        bnez x10, 10b
        check x11, 24

# ---- 5. The divider, with its result used at once ----
        li   x3,  14
        li   x5,  1000
        li   x6,  7
        div  x7,  x5, x6
        rem  x8,  x5, x6
        add  x9,  x7, x8
        check x9, 148

        li   x31, 1
        j    done
fail:   slli x31, x3, 1
        ori  x31, x31, 1
done:   li   x30, TOHOST
        sw   x31, 0(x30)
11:     j    11b

add_one:
        addi x11, x11, 1
        ret

.data
.align 4
data:   .word 1234, data, load_target
        .space 64
