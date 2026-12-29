//***********************************************************
// Jaivardhan Jain
//
// RISCV Processor System Verilog Behavioral Model
//
//  Functionality:
//      Branch Comparator for the 5 Stage RISCV Processor
//
//      Resolves the six B-type branch conditions. Lives in EX and is fed the
//      POST-FORWARDING register operands, so a branch can depend on an
//      instruction still in flight. Purely combinational: the result must
//      settle within the branch's EX cycle, because Flush_Control consumes it
//      and IF_Stage uses flush_en to pick Next_PC in that same cycle.
//
//      Note: comparator_func_ip's encoding IS B-type funct3, so ID decodes it
//      with a direct cast. funct3 010/011 are RESERVED in B-type but decode to
//      COMP_SLTS/COMP_SLTU here -- see the default arm.
//
//***********************************************************

import CORE_PKG::*;

module Comparator (
  // Inputs from decode (via the ID/EX buffer)
  input logic comparator_en_ip,                   // only a branch enables this
  input comparator_func_code comparator_func_ip,  // which comparison to perform

  // Inputs from the EX-stage forwarding muxes -- NOT straight from decode
  input logic [31:0] comparator_operand_a_ip,     // forwarded rs1
  input logic [31:0] comparator_operand_b_ip,     // forwarded rs2

  // Output to Flush Control
  output logic comparator_result_op,               // 1 = branch taken
  output logic comparator_result_valid_op
);

  /*
   * The enable is applied ONCE, before the case, rather than inside every arm.
   * comparator_func_ip defaults to COMP_BEQ for every non-branch instruction, so
   * an ungated equality test would report a taken branch whenever the operands of
   * some other instruction happened to match. Gating here -- not at the
   * consumer -- means Flush_Control cannot get this wrong, and neither can
   * anything added later.
   *
   * comparator_result_valid_op therefore means "this is a branch AND its funct3
   * is one of the six defined encodings", which is what Flush_Control needs in
   * place of alu_valid (a branch never touches the ALU).
   *
   * The default arm catches COMP_SLTS/COMP_SLTU (funct3 010/011), reserved in
   * B-type and reachable because ID decodes with an unchecked cast. Driving 0
   * makes a reserved branch retire as a NOP, which is the least surprising
   * failure mode in a core with no illegal-instruction trap.
   *
   * BGE/BGEU are >=, not > -- equality counts as taken. BLT/BGE compare signed,
   * and $signed() must wrap BOTH operands: a mixed-signedness expression
   * resolves to unsigned, so $signed(a) < b silently stays an unsigned compare.
   */
  always_comb begin

    // Applied once; each arm below overwrites only the result.
    comparator_result_op       = 1'b0;
    comparator_result_valid_op = comparator_en_ip;

    if (comparator_en_ip) begin
      case (comparator_func_ip)

        COMP_BEQ: begin
          comparator_result_op = comparator_operand_a_ip == comparator_operand_b_ip;
        end

        COMP_BNE: begin
          comparator_result_op = comparator_operand_a_ip != comparator_operand_b_ip;
        end

        COMP_BLT: begin
          comparator_result_op = $signed(comparator_operand_a_ip) < $signed(comparator_operand_b_ip);
        end

        COMP_BGE: begin
          comparator_result_op = $signed(comparator_operand_a_ip) >= $signed(comparator_operand_b_ip);
        end

        COMP_BLT_U: begin
          comparator_result_op = comparator_operand_a_ip < comparator_operand_b_ip;
        end

        COMP_BGE_U: begin
          comparator_result_op = comparator_operand_a_ip >= comparator_operand_b_ip;
        end

        default: begin
          // reserved funct3 010/011 -- do not redirect the PC
          comparator_result_op       = 1'b0;
          comparator_result_valid_op = 1'b0;
        end

      endcase
    end

  end

  // The valid output above replaces alu_valid for branches in Flush_Control
  // (step 7.5). Chosen over having Flush_Control read comparator_en directly so
  // the two execution units stay symmetric and a multi-cycle comparator would
  // not change the interface.

endmodule
