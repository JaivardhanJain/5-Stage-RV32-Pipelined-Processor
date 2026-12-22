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
//      Stall Controller for a 5 Stage RISCV Processor
//
//***********************************************************
import CORE_PKG::*;

module Stall_Control (
  input logic reset, 

  input logic [6:0] ID_instr_opcode_ip,
  input logic [4:0] ID_src1_addr_ip,
  input logic [4:0] ID_src2_addr_ip,

  //The destination register from the different stages
  input logic [4:0] EX_reg_dest_ip,  // destination register from EX pipe
  input logic [4:0] LSU_reg_dest_ip,
  input logic [4:0] WB_reg_dest_ip,
  input logic WB_write_reg_en_ip,

  // The opcode of the current instr. in ID/EX
  input [6:0] EX_instr_opcode_ip,

  input write_back_mux_selector EX_wb_mux_ip, //whether the instr in EX will have wb
  input write_back_mux_selector LSU_wb_mux_ip, //whether the instr in MEM will have wb

  output logic stall_op
);

  wire src1_used;
  wire src2_used;
  logic EX_write_en;
  logic LSU_write_en; 


  always_comb begin
    stall_op = 1'b0;
    case(ID_instr_opcode_ip) 

      OPCODE_OP: begin
        if (EX_instr_opcode_ip === OPCODE_LOAD && (ID_src1_addr_ip === EX_reg_dest_ip || ID_src2_addr_ip === EX_reg_dest_ip) && EX_reg_dest_ip !== 0) begin
          stall_op = 1'b1;
        end 

        // 2. Stalls when reading and writing from Register File
        // For Register Register instructions, what registers are relevant
        if (WB_write_reg_en_ip && (src1_used || src2_used)) begin
          stall_op  = 1'b1;
        end

      end

      OPCODE_OPIMM, OPCODE_LOAD, OPCODE_JALR: begin
        //load to use stall functionaliity
        if (EX_instr_opcode_ip === OPCODE_LOAD && (ID_src1_addr_ip === EX_reg_dest_ip) && EX_reg_dest_ip !== 0) begin
          stall_op = 1'b1;
        end 

        // 2. Stalls when reading and writing from Register File
        // For Register Register instructions, what registers are relevant
        if (WB_write_reg_en_ip && (src1_used)) begin
          stall_op  = 1'b1;
        end
      end

      OPCODE_STORE: begin
        //load to store stall functionality
        if ((EX_instr_opcode_ip === OPCODE_LOAD) && (ID_src1_addr_ip === EX_reg_dest_ip) && EX_reg_dest_ip !== 0) begin
          stall_op = 1'b1;
        end

        // 2. Stalls when reading and writing from Register File
        // For Register Register instructions, what registers are relevant
        if (WB_write_reg_en_ip && (src1_used || src2_used)) begin
          stall_op  = 1'b1;
        end
      end

      OPCODE_BRANCH: begin
        if (EX_instr_opcode_ip === OPCODE_LOAD && (ID_src1_addr_ip === EX_reg_dest_ip || ID_src2_addr_ip === EX_reg_dest_ip) && EX_reg_dest_ip !== 0) begin
          stall_op = 1'b1;
        end 

        // 2. Stalls when reading and writing from Register File
        // For Register Register instructions, what registers are relevant
        if (WB_write_reg_en_ip && (src1_used || src2_used)) begin
          stall_op  = 1'b1;
        end
      end
      default: begin
        stall_op = 1'b0;
      end
    endcase
  end

  // Will the instruction currently in that stage actually write a register?
  // A destination register is an ADDRESS plus an ENABLE; the address alone says
  // nothing. Stores and branches carry imm[4:0] in the rd field, so their
  // "destination" is garbage that must never be treated as a future writer.
  assign EX_write_en  = (EX_wb_mux_ip == NO_WRITEBACK) ? 1'b0 : 1'b1;
  assign LSU_write_en = (LSU_wb_mux_ip == NO_WRITEBACK) ? 1'b0 : 1'b1;

  // A source is "used" -- i.e. needs a write-back stall -- when WB is writing it
  // this cycle AND no younger instruction is going to forward it instead. The
  // two negated terms are those suppressions, and each needs its stage's enable:
  // matching the address of an instruction that writes nothing suppresses a
  // stall that was genuinely required.
  assign src1_used    = (ID_src1_addr_ip === WB_reg_dest_ip) && ID_src1_addr_ip !== 0
                      && !(ID_src1_addr_ip === EX_reg_dest_ip  && EX_write_en)
                      && !(ID_src1_addr_ip === LSU_reg_dest_ip && LSU_write_en);
  assign src2_used    = (ID_src2_addr_ip === WB_reg_dest_ip) && ID_src2_addr_ip !== 0
                      && !(ID_src2_addr_ip === EX_reg_dest_ip  && EX_write_en)
                      && !(ID_src2_addr_ip === LSU_reg_dest_ip && LSU_write_en);
  
endmodule
