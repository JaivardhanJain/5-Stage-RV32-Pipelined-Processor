# Run on the whole SoC by testbench/hello_tb.sv, which watches the TX wire and sends bytes back.
# It prints "hello", then sends every byte it receives back to the sender, forever.
# If you change a register here, change its check in hello_tb.sv too.

.equ DATA,   0x0
.equ STATUS, 0x4
.equ BAUD,   0xC
.equ TX_FULL,  1
.equ RX_VALID, 2

.globl _start
_start:
        li   x20, 0x10000000    # UART
        lw   x5,  BAUD(x20)     # 434 after reset
        lw   x6,  STATUS(x20)   # only TX_IDLE after reset
        li   x1,  16            # the fastest setting, so that the simulation is short
        sw   x1,  BAUD(x20)

# RAM at an address ending in 000, like DATA. The UART must not send this
        li   x7,  0x1000
        sw   x1,  0(x7)

        la   x2,  message
print:  lbu  x3,  0(x2)         # the next character. 0 marks the end
        beqz x3,  echo
wait1:  lw   x4,  STATUS(x20)   # wait until there is room
        andi x4,  x4, TX_FULL
        bnez x4,  wait1
        sw   x3,  DATA(x20)
        addi x2,  x2, 1
        j    print

echo:   lw   x4,  STATUS(x20)   # wait until a byte arrives
        andi x4,  x4, RX_VALID
        beqz x4,  echo
        lw   x3,  DATA(x20)     # taking it clears RX_VALID
wait2:  lw   x4,  STATUS(x20)
        andi x4,  x4, TX_FULL
        bnez x4,  wait2
        sw   x3,  DATA(x20)
        j    echo

message: .asciz "hello\n"
