import CORE_PKG::*;

// The UART's registers. It lets a program use uart_tx and uart_rx through loads and stores.
// The registers are described in docs/MEMORY_MAP.md
module uart #(
    parameter RESET_BAUD = 434          // clock cycles per bit after reset: 50 MHz / 115200
) (
    input logic clock,
    input logic reset,

    // from the core
    input logic req_ip,                 // there is a load or store right now
    input load_store_func_code operator_ip, // which one: LW, SW, ...
    input logic [31:0] addr_ip,
    input logic [31:0] wdata_ip,

    // from and to the decoder
    input logic uart_sel_ip,            // it is for this device
    output logic [31:0] rdata_op,

    // the two wires, which leave the chip
    input logic rx_ip,
    output logic tx_op,

    output logic uart_irq_op            // not used until step 5
);

    // ---------------------------------------------------------------------------------------
    // What the program is doing in this cycle
    // ---------------------------------------------------------------------------------------
    logic is_load;              // any load counts, because LB and LBU can read a register too
    assign is_load = !(operator_ip == SW || operator_ip == SH || operator_ip == SB);

    logic write_en;             // an SW to this device, as in the timer
    logic read_data;            // a load of DATA. It takes the byte, so it must be a real load
    logic tx_start;             // a store to DATA

    // Offsets: DATA is 0x000, STATUS 0x004, CTRL 0x008, BAUD 0x00C
    assign write_en  = req_ip && uart_sel_ip && operator_ip == SW;
    assign read_data = req_ip && uart_sel_ip && is_load && addr_ip[11:0] == 12'h000;
    assign tx_start  = write_en && addr_ip[11:0] == 12'h000;

    // ---------------------------------------------------------------------------------------
    // Settings
    // ---------------------------------------------------------------------------------------
    logic [3:0] ctrl;           // 0: RX_IRQ_EN, 1: PARITY_EN, 2: PARITY_ODD, 3: TWO_STOP
    logic [15:0] baud;          // clock cycles per bit

    always_ff @(posedge clock) begin
        if (reset) begin
            ctrl <= 4'b0;
            baud <= RESET_BAUD;
        end
        else if (write_en && addr_ip[11:0] == 12'h008) begin
            ctrl <= wdata_ip[3:0];
        end
        else if (write_en && addr_ip[11:0] == 12'h00C) begin
            baud <= wdata_ip[15:0];
        end
    end

    // ---------------------------------------------------------------------------------------
    // The transmitter. It ignores tx_start while it is busy, so that byte is lost
    // ---------------------------------------------------------------------------------------
    logic tx_busy;

    uart_tx Transmitter (
        .clock(clock),
        .reset(reset),
        .start_ip(tx_start),
        .data_ip(wdata_ip[7:0]),
        .clks_per_bit_ip(baud),
        .parity_en_ip(ctrl[1]),
        .parity_odd_ip(ctrl[2]),
        .two_stop_ip(ctrl[3]),
        .tx_op(tx_op),
        .busy_op(tx_busy)
    );

    // ---------------------------------------------------------------------------------------
    // The receiver
    // ---------------------------------------------------------------------------------------
    logic [7:0] rx_byte;        // only good while rx_done is 1
    logic rx_done;              // 1 for one cycle: a byte has arrived
    logic rx_byte_bad;          // 1 together with rx_done: its parity was wrong

    uart_rx Receiver (
        .clock(clock),
        .reset(reset),
        .rx_ip(rx_ip),
        .clks_per_bit_ip(baud),
        .parity_en_ip(ctrl[1]),
        .parity_odd_ip(ctrl[2]),
        .data_op(rx_byte),
        .valid_op(rx_done),
        .parity_err_op(rx_byte_bad)
    );

    // The received byte waits here until the program reads DATA
    logic [7:0] rx_data;
    logic rx_valid;             // a byte is waiting in rx_data

    // Errors. Each stays 1 until the program clears it
    logic rx_overrun;           // a byte arrived while one was still waiting, and was lost
    logic parity_err;           // a byte arrived with the wrong parity

    always_ff @(posedge clock) begin
        if (reset) begin
            rx_valid   <= 1'b0;
            rx_overrun <= 1'b0;
            parity_err <= 1'b0;
        end
        else begin
            // The program clears an error by storing a 1 to its bit in STATUS. This comes first
            // so that if the same error happens in this cycle, setting it below wins
            if (write_en && addr_ip[11:0] == 12'h004) begin
                if (wdata_ip[2]) rx_overrun <= 1'b0;
                if (wdata_ip[4]) parity_err <= 1'b0;
            end

            if (rx_done) begin
                // There is room if nothing is waiting, or if the program is taking it right now
                if (!rx_valid || read_data) begin
                    rx_data  <= rx_byte;
                    rx_valid <= 1'b1;
                    if (rx_byte_bad) parity_err <= 1'b1;
                end
                else rx_overrun <= 1'b1;        // no room: keep the old byte, lose the new one
            end
            else if (read_data) rx_valid <= 1'b0;   // the program took the byte
        end
    end

    // ---------------------------------------------------------------------------------------
    // Reads. The answer is saved, so it arrives one cycle after the address, as in the timer
    // ---------------------------------------------------------------------------------------
    // STATUS puts one flag in each bit, so the program can test them with a mask. The list runs
    // from the highest bit to the lowest
    logic [31:0] status;
    assign status = {
        27'b0,              // bits 31 to 5 are not used
        parity_err,         // bit 4, PARITY_ERR
        !tx_busy,           // bit 3, TX_IDLE: everything has been sent
        rx_overrun,         // bit 2, RX_OVERRUN
        rx_valid,           // bit 1, RX_VALID: a byte is waiting
        tx_busy             // bit 0, TX_FULL: it can only hold the byte it is sending
    };

    // This does not check that the load is real or for this device, because looking at a register
    // changes nothing, and the decoder ignores data nobody asked for. Taking the byte does change
    // something, so that is done by read_data above
    always_ff @(posedge clock) begin
        case (addr_ip[11:0])
            // The old byte stays in rx_data after it is taken, so return 0 if none is waiting
            12'h000: rdata_op <= rx_valid ? {24'b0, rx_data} : 32'b0;
            12'h004: rdata_op <= status;
            12'h008: rdata_op <= {28'b0, ctrl};
            12'h00C: rdata_op <= {16'b0, baud};
            default: rdata_op <= 32'b0;     // unused offsets read as 0
        endcase
    end

    // Step 5 will use this: interrupt while a byte is waiting, if the program asked for it
    assign uart_irq_op = rx_valid && ctrl[0];

endmodule
