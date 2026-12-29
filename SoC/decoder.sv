module decoder (
    input logic clock,
    input logic reset,

    input logic [31:0] addr_ip,
    input logic req_ip, // 1: mem needed, 0: no mem

    // inputs from devices
    input logic [31:0] uart_rdata_ip,
    input logic [31:0] timer_rdata_ip,
    input logic [31:0] ram_rdata_ip,
    input logic [31:0] led_rdata_ip,

    // select lines
    output logic uart_sel_op,
    output logic timer_sel_op,
    output logic ram_sel_op,
    output logic led_sel_op,

    // rdata sent back to core
    output logic [31:0] rdata_op

);
    

    typedef enum logic [2:0] {NONE, RAM, UART, TIMER, LED} device_t;

    // reg to rmbr what went out
    device_t unit_in_use; // uart, timer, ram, led, none

    // assign select lines 
    assign ram_sel_op   = (addr_ip[31:16] == 16'h0000);
    assign uart_sel_op  = (addr_ip[31:12] == 20'h10000);
    assign timer_sel_op = (addr_ip[31:12] == 20'h10001);
    assign led_sel_op   = (addr_ip[31:12] == 20'h10002);

    // Remember which device this request went to. Its data comes back one cycle later, and by
    // then addr_ip belongs to the next instruction. At most one select is 1, so the order of
    // the checks does not matter.
    always_ff @(posedge clock) begin
        if (reset)             unit_in_use <= NONE;
        else if (!req_ip)      unit_in_use <= NONE;     // not a load or store
        else if (ram_sel_op)   unit_in_use <= RAM;
        else if (uart_sel_op)  unit_in_use <= UART;
        else if (timer_sel_op) unit_in_use <= TIMER;
        else if (led_sel_op)   unit_in_use <= LED;
        else                   unit_in_use <= NONE;     // no device at this address
    end

    // Return the data of the device chosen LAST cycle, not the one addr_ip selects now
    always_comb begin
        case (unit_in_use)
            RAM:     rdata_op = ram_rdata_ip;
            UART:    rdata_op = uart_rdata_ip;
            TIMER:   rdata_op = timer_rdata_ip;
            LED:     rdata_op = led_rdata_ip;
            default: rdata_op = 32'b0;                  // NONE: an empty address reads as 0
        endcase
    end

endmodule