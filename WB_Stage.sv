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
//      Writeback Stage for a 5 Stage RISCV Processor
//
//***********************************************************
import CORE_PKG::*;

module WB_Stage (
  input logic reset, 

  input write_back_mux_selector WB_wb_mux_ip,

  input logic [31:0] WB_alu_result_ip,
  input logic WB_alu_result_valid_ip,

  input logic [31:0] WB_mem_word_ip,            // the whole word, straight from data memory
  input logic WB_mem_result_valid_ip,
  input load_store_func_code WB_load_operator_ip, // which load it was
  input logic [1:0] WB_load_offset_ip,          // which byte of the word its address pointed at

  input logic [31:0] WB_immediate_ip,
  input logic [31:0] WB_pc_ip,

  output logic WB_regfile_write_valid,
  output logic [31:0] WB_regfile_write_data
);

  // Data memory always returns a whole word. Shift the wanted byte or halfword down to bit 0, then
  // fill the bits above it: with copies of the sign bit for LB and LH, with 0 for LBU and LHU.
  // This is here and not in MEM because block RAM only delivers the word at the end of MEM.
  logic [31:0] load_shifted;
  logic [31:0] load_result;

  assign load_shifted = WB_mem_word_ip >> {WB_load_offset_ip, 3'b000};   // 8 bits per byte

  always_comb begin
    load_result = 32'b0;                       // also what a misaligned load returns
    case (WB_load_operator_ip)
      LB:  load_result = {{24{load_shifted[7]}}, load_shifted[7:0]};
      LBU: load_result = {24'b0, load_shifted[7:0]};
      LH:  if (WB_load_offset_ip[0] == 1'b0) load_result = {{16{load_shifted[15]}}, load_shifted[15:0]};
      LHU: if (WB_load_offset_ip[0] == 1'b0) load_result = {16'b0, load_shifted[15:0]};
      LW:  if (WB_load_offset_ip == 2'b00)   load_result = WB_mem_word_ip;
      default: load_result = 32'b0;
    endcase
  end

  // Mux which data result to write back to memory if appropriate
  always_comb begin
    case (WB_wb_mux_ip)
      READ_ALU_RESULT: begin
        WB_regfile_write_valid = WB_alu_result_valid_ip;
        WB_regfile_write_data = WB_alu_result_ip;
      end
      READ_MEM_RESULT: begin
        WB_regfile_write_valid = WB_mem_result_valid_ip;
        WB_regfile_write_data = load_result;
      end
      READ_REGFILE: begin
        WB_regfile_write_valid = 1'b1;
        WB_regfile_write_data = WB_immediate_ip;
      end
      READ_PC4: begin
        WB_regfile_write_valid = 1'b1;
        WB_regfile_write_data = WB_pc_ip + 4;
      end
      default: begin
        WB_regfile_write_valid = 1'b0;
        WB_regfile_write_data = 32'b0;
      end
    endcase
  end

endmodule