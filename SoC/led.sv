import CORE_PKG::*;

module led (
    input logic clock,
    input logic reset,

    input logic [31:0] addr_ip,
    input logic [31:0] wdata_ip,
    input logic req_ip, // 1: mem needed, 0: no mem
    input load_store_func_code operator_ip, // which load or store

    // select line
    input logic led_sel_ip,

    // ports from board
    input logic [7:0] switches_ip,
    output logic [7:0] leds_op,

    // rdata sent back to decoder
    output logic [31:0] rdata_op
);

    logic [7:0] sw_meta, sw_sync;

    // leds write block
    always_ff @ (posedge clock) begin
        if (reset) begin
            leds_op  <= 8'b0;
        end
        else if (req_ip && led_sel_ip && (operator_ip == SW) && addr_ip[11:0] == 12'b0) begin
            leds_op <= wdata_ip[7:0];
        end
    end
    
    // switch value synchronizer
    always_ff @ (posedge clock)  begin
        sw_meta <= switches_ip;
        sw_sync <= sw_meta;
    end

    // led or switch read
    always_ff @ (posedge clock) begin
        if (reset) begin
            rdata_op <= 32'b0;
        end
        else if (req_ip && led_sel_ip && (operator_ip == LW || operator_ip == LH || operator_ip == LB 
        || operator_ip == LHU || operator_ip == LBU)) begin
            if (addr_ip[11:0] == 12'b0) begin
                rdata_op <= {24'b0 , leds_op};
            end
            else if (addr_ip[11:0] == 12'h004) begin
                rdata_op <= {24'b0, sw_sync};
            end
            else begin
                rdata_op <= 32'b0;
            end
        end
    end

endmodule