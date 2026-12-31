// The UART: sends and receives characters over the serial wires.
// The registers are described in docs/MEMORY_MAP.md.

#ifndef UART_H                  // if this file was already included, skip it
#define UART_H

// Each register is a fixed address. volatile makes the compiler do every load and store as
// written, because the hardware can change these values on its own.
#define UART_DATA    (*(volatile unsigned int *)0x10000000)  // store: send, load: receive
#define UART_STATUS  (*(volatile unsigned int *)0x10000004)  // the flags below
#define UART_CTRL    (*(volatile unsigned int *)0x10000008)  // parity and stop bits
#define UART_BAUD    (*(volatile unsigned int *)0x1000000C)  // clock cycles per bit

// Flags in UART_STATUS, one bit each
#define UART_TX_FULL   (1 << 0)     // no room to send another character yet
#define UART_RX_VALID  (1 << 1)     // a received character is waiting

void uart_putc(char c);             // send one character
char uart_getc(void);               // wait for a character and return it
void uart_puts(const char *s);      // send a whole string

#endif
