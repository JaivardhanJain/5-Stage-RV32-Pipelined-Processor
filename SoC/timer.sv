import CORE_PKG::*;

module timer (
    input logic clock,
    input logic reset,

    input logic [31:0] addr_ip,
    input logic [31:0] wdata_ip,
    input logic req_ip, // 1: mem needed, 0: no mem
    input load_store_func_code operator_ip, // which load or store

    // select line
    input logic timer_sel_ip,

    output logic timer_irq_op, // alarm

    // rdata sent back to decoder
    output logic [31:0] rdata_op
);

    logic [63:0] mtime, mtimecmp; // timer and alarm time
    logic write_en;

    assign write_en = req_ip && timer_sel_ip && operator_ip == SW;

    // mtimecmp write block
    always_ff @ (posedge clock) begin
        if (reset) begin
            mtimecmp  <= 64'hFFFF_FFFF_FFFF_FFFF;
        end
        else if (write_en && addr_ip[11:0] == 12'h008) begin
            mtimecmp[31:0] <= wdata_ip;
        end
        else if (write_en && addr_ip[11:0] == 12'h00C) begin
            mtimecmp[63:32] <= wdata_ip;
        end
        else mtimecmp <= mtimecmp;
    end

    // mtime write block
    always_ff @ (posedge clock) begin
        if (reset) begin
            mtime  <= 64'b0;
        end
        else if (write_en && addr_ip[11:0] == 12'h000) begin
            mtime[31:0] <= wdata_ip;
        end
        else if (write_en && addr_ip[11:0] == 12'h004) begin
            mtime[63:32] <= wdata_ip;
        end
        else mtime <= mtime + 1;
    end
    
    // mtime or mtimecmp read
    always_ff @ (posedge clock) begin
        if (reset) begin
            rdata_op <= 32'b0;
        end
        else if (req_ip && timer_sel_ip && (operator_ip == LW || operator_ip == LH || operator_ip == LB 
        || operator_ip == LHU || operator_ip == LBU)) begin
            if (addr_ip[11:0] == 12'h000) begin
                rdata_op <= mtime[31:0];
            end
            else if (addr_ip[11:0] == 12'h004) begin
                rdata_op <= mtime[63:32];
            end
            else if (addr_ip[11:0] == 12'h008) begin
                rdata_op <= mtimecmp[31:0];
            end
            else if (addr_ip[11:0] == 12'h00C) begin
                rdata_op <= mtimecmp[63:32];
            end
            else begin
                rdata_op <= 32'b0;
            end
        end
    end

    assign timer_irq_op = mtime >= mtimecmp;

endmodule