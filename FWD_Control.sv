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
//      Forward Controller for a 5 Stage RISCV Processor
//
//***********************************************************

import CORE_PKG::*;

module FWD_Control (
  input logic reset, 

  input [6:0] id_instr_opcode_ip, // ID/EX pipeline buffer opcode

  input write_back_mux_selector EX_MEM_wb_mux_ip,
  input write_back_mux_selector MEM_WB_wb_mux_ip,

  input logic [4:0] EX_MEM_dest_ip, //EX/MEM Dest Register
  input logic [4:0] MEM_WB_dest_ip, //MEM/WB Dest Register
  input logic [4:0] ID_dest_rs1_ip, //Rs from decode stage
  input logic [4:0] ID_dest_rs2_ip, //Rt from decode stage
  input logic [4:0] MEM_src2_addr_ip, //rs2 of the instr in MEM, from the EX/MEM buffer

  input logic MEM_lsu_en_ip, //ex_lsu_en from EX/MEM buffer
  input load_store_func_code MEM_lsu_operator_ip, //ex_lsu_operator from EX/MEM buffer 

  output forward_mux_code fa_mux_op, //select lines for forwarding muxes (Rs)
  output forward_mux_code fb_mux_op,  //select lines for forwarding muxes (Rt)
  output logic  mem_wdata_mux_op //select line for forwarding muxes to mem
);

  logic EX_MEM_RegWrite_en;
  logic MEM_WB_RegWrite_en;
  logic src1_uses_ex;
  logic src1_uses_mem;
  logic src2_uses_ex;
  logic src2_uses_mem;
  logic store_in_mem;

  assign EX_MEM_RegWrite_en = (EX_MEM_wb_mux_ip == NO_WRITEBACK) ? 1'b0 : 1'b1;
  assign MEM_WB_RegWrite_en = (MEM_WB_wb_mux_ip == NO_WRITEBACK) ? 1'b0 : 1'b1;
  assign src1_uses_ex       = (ID_dest_rs1_ip === EX_MEM_dest_ip) && ID_dest_rs1_ip !== 0;
  assign src2_uses_ex       = (ID_dest_rs2_ip === EX_MEM_dest_ip) && ID_dest_rs2_ip !== 0;
  assign src1_uses_mem      = (ID_dest_rs1_ip === MEM_WB_dest_ip) && ID_dest_rs1_ip !== 0;
  assign src2_uses_mem      = (ID_dest_rs2_ip === MEM_WB_dest_ip) && ID_dest_rs2_ip !== 0;
  assign store_in_mem       = MEM_lsu_en_ip && (MEM_lsu_operator_ip == SB || MEM_lsu_operator_ip == SH || MEM_lsu_operator_ip == SW);
  assign mem_wdata_mux_op   = MEM_WB_RegWrite_en && store_in_mem && (MEM_src2_addr_ip === MEM_WB_dest_ip) && MEM_src2_addr_ip !== 0;

  always @(*) begin
    fa_mux_op = ORIGINAL_SELECT;
    fb_mux_op = ORIGINAL_SELECT;

    case (id_instr_opcode_ip)

      OPCODE_OP, OPCODE_BRANCH: begin // Register-Register ALU operation
        if (src1_uses_ex && EX_MEM_RegWrite_en) fa_mux_op = EX_RESULT_SELECT;
        else if (src1_uses_mem && MEM_WB_RegWrite_en) fa_mux_op = WB_RESULT_SELECT;
        else fa_mux_op = ORIGINAL_SELECT;

        if (src2_uses_ex && EX_MEM_RegWrite_en) fb_mux_op = EX_RESULT_SELECT;
        else if (src2_uses_mem && MEM_WB_RegWrite_en) fb_mux_op = WB_RESULT_SELECT;
        else fb_mux_op = ORIGINAL_SELECT;

      end

      OPCODE_OPIMM, OPCODE_JALR: begin // Register Immediate 
        if (src1_uses_ex && EX_MEM_RegWrite_en) fa_mux_op = EX_RESULT_SELECT;
        else if (src1_uses_mem && MEM_WB_RegWrite_en) fa_mux_op = WB_RESULT_SELECT;
        else fa_mux_op = ORIGINAL_SELECT;
      end

      OPCODE_LOAD: begin
        if (src1_uses_ex && EX_MEM_RegWrite_en) fa_mux_op = EX_RESULT_SELECT;
        else if (src1_uses_mem && MEM_WB_RegWrite_en) fa_mux_op = WB_RESULT_SELECT;
        else fa_mux_op = ORIGINAL_SELECT;
      end

      OPCODE_STORE: begin
        if (src1_uses_ex && EX_MEM_RegWrite_en) fa_mux_op = EX_RESULT_SELECT;
        else if (src1_uses_mem && MEM_WB_RegWrite_en) fa_mux_op = WB_RESULT_SELECT;
        else fa_mux_op = ORIGINAL_SELECT;

        if (src2_uses_ex && EX_MEM_RegWrite_en) fb_mux_op = MEM_DATA_EX_SELECT;
        else if (src2_uses_mem && MEM_WB_RegWrite_en) fb_mux_op = MEM_DATA_WB_SELECT;
        else fb_mux_op = ORIGINAL_SELECT;
      end
    endcase

  end

endmodule