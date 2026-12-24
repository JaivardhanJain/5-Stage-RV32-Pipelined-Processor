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

  // The guess made in IF, and the real target worked out in EX
  input logic pred_taken_ip,            // 1 = IF guessed taken
  input logic [31:0] pred_target_ip,    // where IF guessed it goes
  input logic [31:0] target_ip,         // where it really goes

  output logic taken_op,                // did this instruction really jump?
  output logic flush_en                 // was the guess wrong?
);
  wire branch_taken;

  assign branch_taken = comparator_valid && branch_res;
  assign taken_op = (((pc_mux_ip === ALU_RESULT) && alu_valid) || ((pc_mux_ip === BRANCH_RESULT) && branch_taken)) && ~reset;

  // Flush only when IF's guess was wrong. EITHER mistake alone is enough:
  //   - wrong direction: guessed taken but it did not jump, or the reverse
  //   - wrong place:     it jumped, but not to the guessed target. JALR can do
  //                      this, since a function returns to different callers.
  // The target only matters if it jumped (taken_op): an ADD has no target, so
  // comparing targets for it could cause a false flush.
  // A correct guess flushes nothing, which is where the predictor saves cycles.
  assign flush_en = (taken_op && (target_ip != pred_target_ip)) || (taken_op != pred_taken_ip) && ~reset;

endmodule
