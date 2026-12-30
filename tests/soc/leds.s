# Run on the whole SoC by testbench/soc_tb.sv, which checks the registers and the LEDs.
# Part 1 touches every device once. Part 2 copies the switches to the LEDs forever.
# If you change a register here, change its check in soc_tb.sv too.

.globl _start
_start:
        li   x20, 0x10002000    # LEDs and switches
        li   x21, 0x10001000    # timer
        li   x22, 0x20000000    # no device here
        li   x1,  0x155
        li   x2,  0xAA
        sw   x1,  0x100(x0)     # RAM
        sw   x2,  0(x20)        # LEDs = 0xAA

# Back to back loads from different devices: each must get its own data
        lw   x3,  0x100(x0)     # 0x155
        lw   x4,  0(x20)        # 0xAA
        lw   x5,  0x100(x0)     # 0x155
        lw   x6,  4(x20)        # the switches

# The timer counts once per cycle, so two loads in a row differ by 1
        lw   x7,  0(x21)
        lw   x8,  0(x21)
        sub  x9,  x8, x7        # 1
        lw   x14, 8(x21)        # MTIMECMP low resets to all 1s
        sw   x2,  0(x21)        # a store wins over counting, so the time is now 0xAA
        lw   x23, 0(x21)        # 0xAA
        sw   x0,  12(x21)       # MTIMECMP = 0x200, a little in the future
        li   x19, 0x200
        sw   x19, 8(x21)

# An empty address reads as 0 and ignores stores
        lw   x10, 0(x22)        # 0
        sw   x1,  0(x22)
        lw   x11, 0(x0)         # RAM word 0 must be unchanged

# Stores a device must ignore
        li   x12, 77
        sw   x12, 4(x20)        # SWITCHES is read only
        sb   x12, 0(x20)        # devices only take SW
        lbu  x13, 0(x20)        # LEDs still 0xAA

# Hazards with a device as the source
        addi x15, x20, 0        # a result equal to the LED address is not a store
        sw   x4,  0x104(x0)
        lw   x16, 0x104(x0)     # 0xAA
        lw   x17, 4(x20)
        addi x17, x17, 1        # load-use: switches + 1

loop:   lw   x18, 4(x20)
        sw   x18, 0(x20)
        j    loop
