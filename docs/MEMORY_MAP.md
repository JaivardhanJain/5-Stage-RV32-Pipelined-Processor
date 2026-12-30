# Memory Map

**Status: planned, not built yet** (roadmap step 3). This is the agreement between the hardware and the
C firmware. If one of them needs to change, change this file first.

## Address map

| Address range | Device | Size |
|---|---|---|
| `0x0000_0000` – `0x0000_FFFF` | Block RAM: code, data and stack | 64 KB |
| `0x1000_0000` – `0x1000_0FFF` | UART | 4 KB |
| `0x1000_1000` – `0x1000_1FFF` | Timer | 4 KB |
| `0x1000_2000` – `0x1000_2FFF` | LEDs and switches | 4 KB |
| everything else | nothing | |

- The core starts at `0x0000_0000` after reset, so the C startup code goes there.
- The stack starts at `0x0001_0000`, the end of RAM, and grows down.
- Code and data share one RAM. Fetch uses one of its ports and loads and stores use the other, so
  they never wait for each other.
- Instructions can only be fetched from RAM.

## Rules for every device

1. **Use 32-bit loads and stores** (`LW`, `SW`) for device registers. `SB` and `SH` to a device are
   ignored. `LB` and `LH` return part of the register, and still have its side effects.
2. **A read takes one cycle**, the same as RAM, so the core never stalls for a device.
3. **Empty addresses and unused offsets** read as 0 and ignore writes. Step 5 can turn the empty
   address ranges into access fault traps.
4. **Unused bits** read as 0. Firmware should write them as 0.

Access: **R** = read only, **W** = write only, **R/W** = both, **W1C** = write 1 to clear.

## UART — `0x1000_0000`

After reset: 115200 baud, 8 data bits, no parity, 1 stop bit. Firmware can change the baud rate, parity
and stop bits. The number of data bits is always 8. The other end must use the same settings.

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| `0x00` | `DATA` | R/W | 0 | write: send a character. Read: take the next received one |
| `0x04` | `STATUS` | R, W1C | `0x8` | see below |
| `0x08` | `CTRL` | R/W | 0 | see below |
| `0x0C` | `BAUD` | R/W | clock / 115200 | clock cycles per bit, bits `[15:0]`: 434 for 115200 baud at 50 MHz |

**`DATA`**
- Only bits `[7:0]` are used.
- **Reading it removes the character.** Each load must remove exactly one.
- Reading while there is nothing to read returns 0 and removes nothing.
- Writing while `TX_FULL` is 1 loses the character.

**`STATUS`**

| Bit | Name | Access | Meaning |
|---|---|---|---|
| 0 | `TX_FULL` | R | cannot accept another character to send |
| 1 | `RX_VALID` | R | a received character is waiting |
| 2 | `RX_OVERRUN` | W1C | a character arrived with no room and was lost. Stays 1 until cleared |
| 3 | `TX_IDLE` | R | everything has been sent |
| 4 | `PARITY_ERR` | W1C | a character arrived with the wrong parity. It can still be read from `DATA`. Stays 1 until cleared |

If the error happens again in the same cycle that firmware clears `RX_OVERRUN` or `PARITY_ERR`, the bit
stays 1.

**`CTRL`**

| Bit | Name | Access | Meaning |
|---|---|---|---|
| 0 | `RX_IRQ_EN` | R/W | interrupt while `RX_VALID` is 1 (used from step 5) |
| 1 | `PARITY_EN` | R/W | send and check a parity bit after the data |
| 2 | `PARITY_ODD` | R/W | 1 = odd parity, 0 = even. Ignored while `PARITY_EN` is 0 |
| 3 | `TWO_STOP` | R/W | send two stop bits instead of one. The receiver only ever needs one |

**Changing the settings** (`CTRL` bits 1 to 3, or `BAUD`): wait for `TX_IDLE` first. A character already
being sent finishes with the old settings, but ones still waiting in a FIFO use the new ones. `BAUD` must
be at least 16.

The first version can hold one character each way, and add 16-entry FIFOs later. The registers mean the
same thing in both, so firmware does not change.

## Timer — `0x1000_1000`

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| `0x00` | `MTIME_LO` | R/W | 0 | low half of a 64-bit counter that goes up every clock cycle |
| `0x04` | `MTIME_HI` | R/W | 0 | high half |
| `0x08` | `MTIMECMP_LO` | R/W | `0xFFFF_FFFF` | low half of the compare value |
| `0x0C` | `MTIMECMP_HI` | R/W | `0xFFFF_FFFF` | high half |

- The timer interrupt is on while `MTIME >= MTIMECMP`, unsigned (used from step 5). Moving `MTIMECMP`
  into the future turns it off.
- `MTIMECMP` resets to its largest value, so there is no interrupt until firmware asks for one.
- A write to half of `MTIME` replaces that half in that cycle, instead of counting.

**Each 64-bit value takes two accesses**, and the counter can carry between them.

Reading `MTIME`: read high, low, high again, and retry if the two high values differ.

```c
uint32_t hi, lo;
do { hi = MTIME_HI; lo = MTIME_LO; } while (hi != MTIME_HI);
```

Writing `MTIMECMP`: put the largest value in the low half first, so no early interrupt can happen.

```c
MTIMECMP_LO = 0xFFFFFFFF;
MTIMECMP_HI = hi;
MTIMECMP_LO = lo;
```

## LEDs and switches — `0x1000_2000`

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| `0x00` | `LEDS` | R/W | 0 | bits `[7:0]` drive the ZedBoard's 8 LEDs, 1 = on |
| `0x04` | `SWITCHES` | R | – | bits `[7:0]` are the 8 slide switches |

The switches are not aligned to the clock, so each goes through a two-flop synchronizer. They are not
debounced.

## C header

```c
#include <stdint.h>

#define REG(addr)       (*(volatile uint32_t *)(addr))

#define UART_DATA       REG(0x10000000)
#define UART_STATUS     REG(0x10000004)
#define UART_CTRL       REG(0x10000008)
#define UART_BAUD       REG(0x1000000C)
#define UART_TX_FULL    (1u << 0)
#define UART_RX_VALID   (1u << 1)
#define UART_RX_OVERRUN (1u << 2)
#define UART_TX_IDLE    (1u << 3)
#define UART_PARITY_ERR (1u << 4)
#define UART_RX_IRQ_EN  (1u << 0)
#define UART_PARITY_EN  (1u << 1)
#define UART_PARITY_ODD (1u << 2)
#define UART_TWO_STOP   (1u << 3)

#define MTIME_LO        REG(0x10001000)
#define MTIME_HI        REG(0x10001004)
#define MTIMECMP_LO     REG(0x10001008)
#define MTIMECMP_HI     REG(0x1000100C)

#define LEDS            REG(0x10002000)
#define SWITCHES        REG(0x10002004)
```

`volatile` makes the compiler do every read and write. Without it, a loop waiting on `UART_STATUS`
could read it once and never look again.

## Notes for the hardware

- **Decoding:** address bits `[31:16]` equal to `0x0000` select RAM. Otherwise bits `[31:12]` select the
  device, and bits `[11:0]` the register.
- **Read data:** it comes back one cycle after the address, when a different address is already in MEM.
  The mux that picks the device must use a saved copy of the select.
- **`DATA` reads:** a load spends exactly one cycle in MEM, and nothing in MEM is ever flushed, so
  "load in MEM with this address" removes one character. Once step 6 adds a memory stall this must be
  checked again.
- **At step 6** the devices get an AXI4-Lite wrapper. The addresses and registers stay the same.
