// The UART functions. uart.h describes the registers.

#include "uart.h"

// Send one character
void uart_putc(char c) {
    while (UART_STATUS & UART_TX_FULL)
        ;                           // still sending the last one, so wait
    UART_DATA = (unsigned char)c;   // storing to DATA starts sending
}

// Wait for a character to arrive, then return it
char uart_getc(void) {
    while (!(UART_STATUS & UART_RX_VALID))
        ;                           // nothing has arrived yet, so wait
    return (char)UART_DATA;         // loading DATA also removes it from the UART
}

// Send a string. In C, a string ends with a character whose value is 0
void uart_puts(const char *s) {
    while (*s != 0) {
        uart_putc(*s);
        s++;                        // move on to the next character
    }
}
