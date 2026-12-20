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

  // Static parameters to set memory during compile time
  localparam PARAM_MEM_length = 1024;

  // Declare Byte Addressed DRAM
  logic [7:0] instr_RAM [0:PARAM_MEM_length-1];

  // Little Endian (matches the RISC-V default): the LSB byte (bits 7:0) is stored at the
  // lowest address, so instr_RAM[n] holds bits [7:0] and instr_RAM[n+3] holds bits [31:24].
  // Not Synthesizable but for simulation, create a RAM memory system for access and writes
  initial begin
    for (int i = 0; i < PARAM_MEM_length; i++) 
      instr_RAM[i] = 0; //initialize the RAM with all zeros
  end

  // Unmapped fetches read as zero instead of indexing past the end of the array.
  // A 32-bit fetch spans instr_addr_ip .. instr_addr_ip+3, so the last legal
  // word address is PARAM_MEM_length-4, not PARAM_MEM_length-1.
  //
  // Without this, a program that simply runs out of instructions walks the PC
  // past the array, the out-of-bounds read returns X, and that X reaches decode
  // and every downstream waveform -- which costs nothing architecturally (ID's
  // defaults turn an undecodable instruction into a NOP) but destroys
  // X-propagation as a debugging signal for the rest of the run.
  //
  // Zero is the right filler: opcode 0000000 matches no arm of the decode case,
  // so it lands in those same defaults and retires as a NOP.
  logic addr_in_range;
  assign addr_in_range = (instr_addr_ip <= PARAM_MEM_length - 4);

  always_ff @(posedge clock) begin
    case({mem_en, instr_req_ip})
      2'b11: begin
              instr_valid_op <= 1'b1;
              if (addr_in_range) begin
                instr_data_op <= {
                  instr_RAM[instr_addr_ip+3],
                  instr_RAM[instr_addr_ip+2],
                  instr_RAM[instr_addr_ip+1],
                  instr_RAM[instr_addr_ip]
                };
              end
              else begin
                instr_data_op <= 32'h0;
              end
            end
      default: begin
                instr_valid_op <= 0;
                instr_data_op <= 32'bz;
              end  
    endcase 
  end



endmodule