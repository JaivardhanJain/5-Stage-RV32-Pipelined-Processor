// Sends one byte on the TX wire: start bit, 8 data bits (lowest first), an optional
// parity bit, then 1 or 2 stop bits. The wire rests at 1.
module uart_tx (
    input logic clock,
    input logic reset,

    // command: 1 for one cycle means "send data_ip". Ignored while busy_op is 1
    input logic start_ip,

    // data bits
    input logic [7:0] data_ip,

    // settings, from the CTRL and BAUD registers in uart.sv
    input logic [15:0] clks_per_bit_ip, // clock cycles per bit: 50 MHz / 115200 = 434
    input logic parity_en_ip,           // 1: send a parity bit after the data
    input logic parity_odd_ip,          // 1: odd parity, 0: even
    input logic two_stop_ip,            // 1: two stop bits, 0: one

    // tx wire
    output logic tx_op,

    output logic busy_op
);

    typedef enum logic [2:0] {IDLE, START, DATA, PARITY, STOP} state_t;
    state_t state, next_state;

    logic [7:0] shift;          // data bits still to send, the next one in shift[0]
    logic [2:0] bit_idx;        // which data bit (0 to 7), and in STOP which stop bit (0 or 1)
    logic [15:0] clk_cnt;       // how many cycles this bit has been on the wire

    // The settings are saved when a byte starts. If the program changes them while a byte is
    // going out, that byte still finishes the way it began.
    logic [15:0] clks_per_bit;
    logic parity_en, two_stop;
    logic parity_bit;           // worked out at the start, because shift loses the data

    // 1 in the last cycle of every bit. The count starts at 0, so the last one is N - 1
    logic bit_done;
    assign bit_done = (clk_cnt == clks_per_bit - 1);

    // ---------------------------------------------------------------------------------------
    // Part 1, next state: where to go on the next clock edge. Combinational, no memory
    // ---------------------------------------------------------------------------------------
    always_comb begin
        next_state = state;     // the default is to stay. It also means no path can make a latch

        case (state)
            IDLE:  if (start_ip) next_state = START;

            START: if (bit_done) next_state = DATA;

            DATA: begin
                if (bit_done && bit_idx == 3'd7) begin      // the last data bit is finished
                    if (parity_en) next_state = PARITY;
                    else           next_state = STOP;
                end
            end

            PARITY: begin
                if (bit_done) next_state = STOP;
            end

            STOP: begin
                if (bit_done) begin
                    if (two_stop && bit_idx == 0) next_state = STOP;    // one more stop bit
                    else                          next_state = IDLE;
                end
            end
            default: next_state = IDLE;
        endcase
    end

    // ---------------------------------------------------------------------------------------
    // Part 2, registers: everything the transmitter remembers
    // ---------------------------------------------------------------------------------------
    always_ff @(posedge clock) begin
        if (reset) state <= IDLE;
        else       state <= next_state;
    end

    // No reset is needed here, because IDLE sets all of these before they are used.
    // A register that is not assigned keeps its value
    always_ff @(posedge clock) begin
        // the same in every state: start each bit at 0, then count its cycles
        if (state == IDLE || bit_done) clk_cnt <= 16'b0;
        else                           clk_cnt <= clk_cnt + 1;

        case (state)
            IDLE: begin
                tx_op        <= 1'b1; // hold tx line high while in IDLE state
                if (start_ip) begin
                    // the settings for this byte
                    clks_per_bit <= clks_per_bit_ip;
                    parity_en    <= parity_en_ip;
                    two_stop     <= two_stop_ip;
                    // ^data_ip is 1 if data_ip has an odd number of 1s. Sending it makes the
                    // total even. Odd parity is the opposite
                    parity_bit   <= ^data_ip ^ parity_odd_ip;
                    shift        <= data_ip;
                    bit_idx      <= 3'b0;
                end
            end

            START: begin
                tx_op <= 1'b0; // pull line low to indicate start of convo
            end

            DATA: begin
                if (bit_done) begin
                    shift[7:0] <= {1'b0, shift[7:1]};
                    bit_idx    <= bit_idx + 1;
                end
                tx_op <= shift[0];
            end

            PARITY: begin
                tx_op <= parity_bit;
            end

            STOP: begin
                if (bit_done) begin
                    bit_idx <= bit_idx + 1;
                end
                tx_op <= 1'b1; // hold line high to indicate end of convo
            end

            default: ;
        endcase
    end

    // ---------------------------------------------------------------------------------------
    // Part 3, outputs
    // ---------------------------------------------------------------------------------------
    assign busy_op = state == IDLE ? 1'b0 : 1'b1;
endmodule
