//***********************************************************
// ECE 3058 Architecture Concurrency and Energy in Computation
//
// RISCV Processor System Verilog Behavioral Model
//
// School of Electrical & Computer Engineering
// Georgia Institute of Technology
// Atlanta, GA 30332
//
//  Module:     core_tb
//  Functionality:
//      Data Memory of a 5 Stage RISCV Processor
//
//***********************************************************
import CORE_PKG::*;

module DRAM (
  // General Inputs
  input logic clock,
  input logic mem_en,

  // Inputs from LSU
  input logic data_req_ip,                    // Validity fo data addr sent from LSU 

  // Input from ALU
  input logic [31:0] data_addr_ip,            // Address calcualted from MEM for memory access

  // Inputs from Decode
  input logic [31:0] wdata_ip,                // data to store into memory by a store instruction
  input load_store_func_code lsu_operator,

  // Module Outputs
  output logic mem_gnt_op,                    // DRAM is ready to output instruction data to decode (sent to Fetch Unit)

  // Output to WB. The whole word at that address, one clock edge after the request.
  // WB picks the byte or halfword out of it
  output logic [31:0] load_data_op
);

  // Size in bytes. Must be a multiple of 4
  parameter PARAM_MEM_length = 1024;
  localparam WORDS    = PARAM_MEM_length / 4;
  localparam IDX_BITS = $clog2(WORDS);

  // One 32-bit word per row, because that is how block RAM is built. The address counts bytes, so
  // dropping its lowest 2 bits gives the row. Little endian (the RISC-V default): the byte at the
  // lowest address is bits [7:0] of its word.
  (* ram_style = "block" *) logic [31:0] data_RAM [0:WORDS-1];

  // Start as all zeros. Unlike most initial blocks this one is synthesizable: an FPGA loads block
  // RAM contents along with the design.
  initial begin
    for (int i = 0; i < WORDS; i++)
      data_RAM[i] = 32'b0;
  end

  // Signal to Fetch Unit that memory is ready or not
  assign mem_gnt_op = mem_en;

  // Without the range check the row number would wrap around, so a store past the end would
  // overwrite a word near address 0.
  logic addr_in_range;
  logic [IDX_BITS-1:0] row;
  assign addr_in_range = (data_addr_ip < PARAM_MEM_length);
  assign row = data_addr_ip[IDX_BITS+1:2];

  // Stores. A row is 4 bytes but SB and SH change only 1 or 2 of them, so each byte has its own
  // write enable. The data is copied into every position it could go to, and the enables choose
  // which copy is written. A misaligned store enables nothing.
  logic [3:0]  byte_en;
  logic [31:0] wdata_aligned;

  always_comb begin
    byte_en = 4'b0000;
    wdata_aligned = wdata_ip;
    case (lsu_operator)
      SB: begin
        byte_en = 4'b0001 << data_addr_ip[1:0];
        wdata_aligned = {4{wdata_ip[7:0]}};
      end
      SH: begin
        if (data_addr_ip[0] == 1'b0) byte_en = data_addr_ip[1] ? 4'b1100 : 4'b0011;
        wdata_aligned = {2{wdata_ip[15:0]}};
      end
      SW: begin
        if (data_addr_ip[1:0] == 2'b00) byte_en = 4'b1111;
      end
      default: byte_en = 4'b0000;           // loads write nothing
    endcase
  end

  always_ff @(posedge clock) begin
    if (data_req_ip && addr_in_range) begin
      for (int b = 0; b < 4; b++)
        if (byte_en[b]) data_RAM[row][8*b +: 8] <= wdata_aligned[8*b +: 8];
    end
  end

  // Loads. The word comes out after the clock edge, when the load has moved on to WB. This output
  // is therefore the MEM/WB register for loaded data, so Mem_Stage must not register it again.
  always_ff @(posedge clock) begin
    if (data_req_ip) begin
      if (addr_in_range) load_data_op <= data_RAM[row];
      else               load_data_op <= 32'b0;
    end
  end

endmodule
