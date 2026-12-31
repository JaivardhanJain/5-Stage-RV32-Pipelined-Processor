// The first program: print "hello", then send back every character that arrives.

#include "uart.h"

// start.s calls main once the stack and the zeroed variables are ready
int main(void) {
    // Nothing to set up: after reset the UART is at 115200 baud, no parity, one stop bit
    uart_puts("hello\n");

    // main must not return, because there is no operating system to return to
    while (1) {
        char c = uart_getc();       // wait for a character
        uart_putc(c);               // send it back
    }
}
