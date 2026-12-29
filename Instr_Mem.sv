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
//      Instruction Memory for a 5 Stage RISCV Processor
//
//***********************************************************

import CORE_PKG::*;

module Instr_Mem (
  // General Inputs
  input logic clock,
  input logic mem_en,

  // Inputs from PC
  input logic instr_req_ip,                   // Validity of instr. addr sent from Fetch
  input logic [31:0] instr_addr_ip,           // Addr. in memory holding desired/speculated instruction. Multiples of 4

  // Outputs to Decode
  output logic instr_valid_op,                // Validity of the fetch instr. data output
  output logic [31:0] instr_data_op           // Read instruction sent to decode 
);

  // Size in bytes. Must be a multiple of 4
  parameter PARAM_MEM_length = 1024;
  localparam WORDS    = PARAM_MEM_length / 4;
  localparam IDX_BITS = $clog2(WORDS);

  // One 32-bit word per row, because that is how block RAM is built. The address counts bytes, so
  // dropping its lowest 2 bits gives the row. Little endian (the RISC-V default): the byte at the
  // lowest address is bits [7:0] of its word.
  (* ram_style = "block" *) logic [31:0] instr_RAM [0:WORDS-1];

  // Start as all zeros. Unlike most initial blocks this one is synthesizable: an FPGA loads block
  // RAM contents along with the design.
  initial begin
    for (int i = 0; i < WORDS; i++)
      instr_RAM[i] = 32'b0;
  end

  // Block RAM reads on the clock edge: the address goes in before it, the word comes out after it
  logic [31:0] word_read;
  logic [31:0] addr_read;                     // the address word_read came from

  always_ff @(posedge clock) begin
    instr_valid_op <= mem_en && instr_req_ip;

    if (mem_en && instr_req_ip) begin
      word_read <= instr_RAM[instr_addr_ip[IDX_BITS+1:2]];
      addr_read <= instr_addr_ip;
    end
  end

  // A fetch past the end reads 0, which decodes as a NOP. Without this check the row number would
  // wrap around, and a program that runs off the end would start again from address 0.
  //
  // It checks the saved address, after the read. The incoming one is the next PC, which EX works
  // out last thing in the cycle, so checking it before the read made the core's slowest path longer.
  assign instr_data_op = (instr_valid_op && addr_read < PARAM_MEM_length) ? word_read : 32'b0;

endmodule
