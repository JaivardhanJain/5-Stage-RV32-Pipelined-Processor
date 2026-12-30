// Receives one byte from the RX wire: start bit, 8 data bits (lowest first), an optional
// parity bit, then a stop bit. The sender has its own clock, so each bit is read in its
// middle, as far as possible from the edges where the wire may be changing.
module uart_rx (
    input logic clock,
    input logic reset,

    // rx wire. It rests at 1, and can change at any moment
    input logic rx_ip,

    // settings, from the CTRL and BAUD registers in uart.sv. They must match the sender's.
    // There is no two-stop-bits setting: a second stop bit looks the same as a resting wire
    input logic [15:0] clks_per_bit_ip, // clock cycles per bit: 50 MHz / 115200 = 434
    input logic parity_en_ip,           // 1: expect a parity bit after the data
    input logic parity_odd_ip,          // 1: odd parity, 0: even

    // the received byte
    output logic [7:0] data_op,
    output logic valid_op,              // 1 for one cycle: data_op holds a new byte
    output logic parity_err_op          // 1 together with valid_op: the parity bit was wrong
);

    typedef enum logic [2:0] {IDLE, START, DATA, PARITY, STOP} state_t;
    state_t state, next_state;

    logic [7:0] shift;          // the bits received so far. New ones enter at shift[7]
    logic [2:0] bit_idx;        // which data bit, 0 to 7
    logic [15:0] clk_cnt;       // cycles waited since the last bit was read
    logic parity_bad;           // the parity bit of this byte was wrong

    // The settings are saved when a byte starts, as in uart_tx
    logic [15:0] clks_per_bit;
    logic parity_en, parity_odd;

    // ---------------------------------------------------------------------------------------
    // The wire
    // ---------------------------------------------------------------------------------------
    logic rx_meta, rx_sync;     // the synchronizer. Only rx_sync is safe to use
    logic rx_prev;              // rx_sync one cycle ago
    logic rx_fell;              // 1 for one cycle when the wire goes from 1 to 0

    always_ff @(posedge clock) begin
        if (reset) begin
            // 1 is a resting wire. Starting at 0 could look like a start bit
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
            rx_prev <= 1'b1;
        end
        else begin
            // Pass rx data through 2 flop synchronizer to stabilize and store the result in rx_prev
            rx_meta <= rx_ip;
            rx_sync <= rx_meta;
            rx_prev <= rx_sync;
        end
    end

    assign rx_fell = !rx_sync && rx_prev; // check for rx_falling (convo starting)

    // ---------------------------------------------------------------------------------------
    // Timing: bit_done is 1 when it is time to read the wire
    // ---------------------------------------------------------------------------------------
    logic [15:0] wait_len;      // how many cycles to wait in this state. Done so that you can read the bit at its middle so that it's settled

    assign wait_len = state == START ? clks_per_bit >> 1 : clks_per_bit;

    logic bit_done;
    assign bit_done = (clk_cnt == wait_len - 1);

    // ---------------------------------------------------------------------------------------
    // Part 1, next state
    // ---------------------------------------------------------------------------------------
    always_comb begin
        next_state = state;     // the default is to stay

        case (state)
            IDLE: if (rx_fell) next_state = START;

            START: begin
                if (bit_done) begin
                    if (!rx_sync) next_state = DATA; // was a genuine start
                    else        next_state = IDLE; // just noise
                end
            end

            DATA: begin
                if (bit_done && bit_idx == 3'd7) begin
                    if (parity_en) next_state = PARITY;
                    else           next_state = STOP;
                end
            end

            PARITY: begin
                if (bit_done) next_state = STOP;
            end

            STOP: begin
                if (bit_done) next_state = IDLE; // don't need to check for second stop bit as it's only there to create a buffer 
                                                // and it can be treated as an IDLE
            end

            default: next_state = IDLE;
        endcase
    end

    // ---------------------------------------------------------------------------------------
    // Part 2, registers
    // ---------------------------------------------------------------------------------------
    always_ff @(posedge clock) begin
        if (reset) state <= IDLE;
        else       state <= next_state;
    end

    // No reset is needed here, because IDLE sets these before they are used
    always_ff @(posedge clock) begin
        if (state == IDLE || bit_done) clk_cnt <= 16'b0;
        else                           clk_cnt <= clk_cnt + 1;

        // 0 in every cycle, unless STOP below says otherwise. In an always_ff the last
        // assignment wins, so this is how valid_op is 1 for only one cycle
        valid_op      <= 1'b0;
        parity_err_op <= 1'b0;

        case (state)
            IDLE: begin
                // It does no harm to save these in every idle cycle: the last save is the one
                // made as the byte starts
                clks_per_bit <= clks_per_bit_ip;
                parity_en    <= parity_en_ip;
                parity_odd   <= parity_odd_ip;
                bit_idx      <= 3'b0;
                parity_bad   <= 1'b0;       // stays 0 if there is no parity bit
            end

            DATA: begin
                if (bit_done) begin
                    shift   <= {rx_sync, shift[7:1]};
                    bit_idx <= bit_idx + 1;
                end
                
            end

            PARITY: begin
                if (bit_done) begin
                    parity_bad <= parity_odd != (^shift ^ rx_sync);
                end
            end

            STOP: begin
                if (bit_done) begin
                    if (rx_sync) begin 
                        valid_op      <= 1'b1;
                        parity_err_op <= parity_bad;
                    end
                    else begin
                        // drop byte
                        valid_op      <= 1'b0;
                        parity_err_op <= 1'b0;
                    end
                end
            end

            default: ;          // START only uses clk_cnt
        endcase
    end

    // ---------------------------------------------------------------------------------------
    // Part 3, outputs. valid_op and parity_err_op are the registers in part 2
    // ---------------------------------------------------------------------------------------
    // Valid when valid_op is 1. It changes again when the next byte's bits arrive
    assign data_op = shift;
endmodule
