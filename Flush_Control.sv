//***********************************************************
// ECE 3058 Architecture Concurrency and Energy in Computation
//
// RISCV Processor System Verilog Behavioral Model
//
// School of Electrical & Computer Engineering
// Georgia Institute of Technology
// Atlanta, GA 30332
//
//  Module:     Flush_Control
//  Functionality:
//      Flush Controller for a 5 Stage RISCV Processor
//
//***********************************************************
import CORE_PKG::*;

module Flush_Control (
  input logic reset,
  input logic alu_valid,
  input logic comparator_valid,
  input logic branch_res,

  input pc_mux pc_mux_ip,

  output logic flush_en
);
  wire branch_taken;

  assign branch_taken = comparator_valid && branch_res;
  assign flush_en = (((pc_mux_ip === ALU_RESULT) && alu_valid) || ((pc_mux_ip === BRANCH_RESULT) && branch_taken)) && ~reset;

endmodule
