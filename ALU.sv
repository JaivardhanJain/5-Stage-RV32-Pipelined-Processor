//***********************************************************
// ECE 3058 Architecture Concurrency and Energy in Computation
//
// RISCV Processor System Verilog Behavioral Model
//
// School of Electrical & Computer Engineering
// Georgia Institute of Technology
// Atlanta, GA 30332
//
//  Functionality:
//      ALU Unit for the 5 Stage RISVC Processor
//
//***********************************************************

import CORE_PKG::*;

module ALU (
  // General Inputs
  input logic reset,

  // Inputs from decode
  input logic alu_enable_ip,                // ALU Enable signal
  input alu_opcode_e alu_operator_ip,       // ALU Operation
  input logic [31:0] alu_operand_a_ip,      // Src register 1 value
  input logic [31:0] alu_operand_b_ip,      // Src register 2 value

  // Outputs to LSU, MEM, and Fetch
  output logic [31:0] alu_result_op,        // ALU execution result
  output logic alu_valid_op                 // ALU execution result validity
);

  // One 33 x 33 signed multiplier does all four multiplies. The extra top bit is a copy
  // of bit 31 if the instruction treats that operand as signed, and 0 if unsigned, so
  // an unsigned operand can never look negative.
  logic signed [32:0] mul_a, mul_b;
  logic signed [65:0] mul_result;

  assign mul_a = {(alu_operator_ip == ALU_MULH || alu_operator_ip == ALU_MULHSU) && alu_operand_a_ip[31], alu_operand_a_ip};
  assign mul_b = {(alu_operator_ip == ALU_MULH) && alu_operand_b_ip[31], alu_operand_b_ip};
  assign mul_result = mul_a * mul_b;

  always_comb begin
    case(alu_operator_ip) 
      ALU_ADD: begin
        alu_result_op = alu_operand_a_ip + alu_operand_b_ip;
        alu_valid_op = 1;
      end
      ALU_SUB: begin
        alu_result_op = alu_operand_a_ip - alu_operand_b_ip;
        alu_valid_op = 1;
      end
      ALU_SLTS: begin
        alu_result_op = ($signed(alu_operand_a_ip) < $signed(alu_operand_b_ip)) ? 1 : 0;
        alu_valid_op = 1;
      end
      ALU_AND: begin
        alu_result_op = alu_operand_a_ip & alu_operand_b_ip;
        alu_valid_op = 1;
      end
      ALU_OR: begin
        alu_result_op = alu_operand_a_ip | alu_operand_b_ip;
        alu_valid_op = 1;
      end
      ALU_XOR: begin
        alu_result_op = alu_operand_a_ip ^ alu_operand_b_ip;
        alu_valid_op = 1;
      end
      ALU_SLTU: begin
        alu_result_op = alu_operand_a_ip < alu_operand_b_ip ? 1 : 0;
        alu_valid_op = 1;
      end
      ALU_SLL: begin
        alu_result_op = alu_operand_a_ip << alu_operand_b_ip[4:0];
        alu_valid_op = 1;
      end
      ALU_SRL: begin
        alu_result_op = alu_operand_a_ip >> alu_operand_b_ip[4:0];
        alu_valid_op = 1;
      end
      ALU_SRA: begin
        alu_result_op = $signed(alu_operand_a_ip) >>> alu_operand_b_ip[4:0];
        alu_valid_op = 1;
      end
      ALU_MUL: begin
        alu_result_op = mul_result[31:0];     // lower half: the same for signed and unsigned
        alu_valid_op = 1;
      end
      ALU_MULH, ALU_MULHSU, ALU_MULHU: begin
        alu_result_op = mul_result[63:32];    // upper half: mul_a and mul_b already handle the signs
        alu_valid_op = 1;
      end

      default: begin
        alu_result_op = 0;
        alu_valid_op = 0;
      end
    endcase
  end


endmodule
