//***********************************************************
// ECE 3058 Architecture Concurrency and Energy in Computation
//
// RISCV Processor System Verilog Behavioral Model
//
// School of Electrical & Computer Engineering
// Georgia Institute of Technology
// Atlanta, GA 30332
//
//  Module:     EX_Stage
//  Functionality:
//      Execute Stage of a 5 Stage RISCV Processor
//
//***********************************************************

import CORE_PKG::*;

module EX_Stage (
  input logic clock, 
  input logic reset, 

  // Inputs from Decode for ALU
  input logic alu_enable_ip,
  input alu_opcode_e alu_operator_ip,
  input logic [31:0] alu_operand_a_ip,
  input logic [31:0] alu_operand_b_ip, 

  // Inputs from Decode for Comparator (via the ID/EX buffer)
  input logic comparator_en_ip,                     // only a branch enables the comparator
  input comparator_func_code comparator_func_ip,    // which comparison; == B-type funct3

  // Operand Selector from Forward Controller
  input forward_mux_code fa_mux_ip,
  input forward_mux_code fb_mux_ip,
  input logic [31:0] fw_wb_data,
  //input logic [31:0] fw_mem_alu_data,  //forwarded alu data from mem stage 

  // Pass-Through Signals to Memory
  input logic lsu_enable_pt_ip,
  input load_store_func_code ex_lsu_operator_pt_ip, 
  input logic [31:0] mem_wdata_pt_ip,
  input write_back_mux_selector ex_wb_mux_ip,
  input logic [4:0] ex_write_reg_addr_pt_ip,
  input logic [31:0] ex_pc_addr_pt_ip,
  input logic [31:0] ex_uimmd_pt_ip,

  //Pass-Through to Forward Controller for store-data hazards.
  input logic [4:0] ex_src2_addr_pt_ip,

  // Pass-Through to Fetch based on Flush Controller and Writeback
  input pc_mux pc_mux_ip,
  input logic [31:0] pc_branch_offset_ip,

  // The guess IF made for THIS instruction, carried down the pipeline with it.
  // EX is the first stage that knows the real answer, so the check happens here.
  input logic pred_taken_ip,                        // 1 = IF guessed it would jump
  input logic [31:0] pred_target_ip,                // where IF guessed it goes
  input logic [7:0] pred_bht_idx_ip,                // BHT row that guess came from

  // Outputs to Branch Predictor
  output logic update_en_op,
  output logic update_is_branch_op,
  output logic update_taken_op,
  output logic [31:0] update_pc_op,
  output logic [31:0] update_target_op,
  output logic [7:0] update_bht_idx_op,             // the same row, sent back to be trained

  // Outputs of Pass-Through Signals to Memory
  output logic lsu_enable_pt_op,
  output load_store_func_code ex_lsu_operator_pt_op,
  output logic [31:0] mem_wdata_pt_op,
  output logic [4:0] ex_write_reg_addr_pt_op,

  //Outputs of Pass-Through Signals to Forward Controller for store-data hazards.
  output logic [4:0] ex_src2_addr_pt_op,

  // Outputs to LSU, MEM, and Fetch
  output logic [31:0] alu_result_op,
  output logic alu_valid_op,

  // Outputs to forward to Fetch for Flush Control
  output logic [31:0] next_PC_addr_op,
  output logic next_PC_addr_valid_op,

  // Pass Through the WriteBack Mux Signal
  output write_back_mux_selector ex_wb_mux_op,
  output logic [31:0] ex_pc_addr_pt_op,
  output logic [31:0] ex_uimmd_pt_op,
  output logic flush_en_op,

  // Output to IF and ID, telling them to stall becuase divide is still running
  output logic div_busy_op
);

  logic [31:0] alu_result;
  logic alu_valid;

  // Comparator results. Local, not ports: Flush_Control is instantiated in this
  // module, so the branch decision never has to leave the EX stage.
  logic comparator_res;
  logic comparator_res_valid;

  // What this instruction really did, to compare against the guess
  logic taken;                    // did it really jump? From Flush_Control
  logic [31:0] actual_target;     // where it goes if it jumps
  logic [31:0] jump_sum;          // JAL/JALR target, from its own adder (below)

  logic [31:0] mem_wdata;

  // Divider flags
  logic is_div;
  logic div_done;
  logic [31:0] div_result;


  // Where a jump or branch goes IF it is taken. This used to drive next_PC_addr_op
  // directly. It is separate now because, with a predictor, the target and the PC
  // that fetch must be sent to are not always the same (see below).
  always @(*) begin
    next_PC_addr_valid_op = 0;
    actual_target = 0;

    case (pc_mux_ip) 
      ALU_RESULT: begin
        next_PC_addr_valid_op = alu_valid;
        actual_target = {jump_sum[31:1], 1'b0};   // not alu_result, see jump_sum
      end
      BRANCH_RESULT: begin
        next_PC_addr_valid_op = comparator_res_valid;
        actual_target = ex_pc_addr_pt_ip + pc_branch_offset_ip;
      end
      default begin
        next_PC_addr_valid_op = 0;
        actual_target = 0;
      end
    endcase
  end

  // Where fetch must go if the guess was wrong. Only used when flush_en_op is 1.
  //   jumped:       the real target.
  //   did not jump: IF guessed taken and left for the target, so bring it back to
  //                 the instruction right after this one. That is THIS
  //                 instruction's PC + 4, not the PC now in IF, which is already
  //                 on the wrong path.
  assign next_PC_addr_op = taken ? actual_target : ex_pc_addr_pt_ip + 4;


  // EX-MEM Pipeline Buffer
  always @(posedge clock) begin
    lsu_enable_pt_op        <= lsu_enable_pt_ip;
    ex_lsu_operator_pt_op   <= ex_lsu_operator_pt_ip;
    mem_wdata_pt_op         <= mem_wdata;
    alu_result_op           <= is_div ? div_result : alu_result;
    alu_valid_op            <= is_div ? div_done : alu_valid;
    ex_wb_mux_op            <= div_busy_op ? NO_WRITEBACK : ex_wb_mux_ip;
    ex_write_reg_addr_pt_op <= ex_write_reg_addr_pt_ip;
    ex_pc_addr_pt_op        <= ex_pc_addr_pt_ip;
    ex_uimmd_pt_op          <= ex_uimmd_pt_ip;
    ex_src2_addr_pt_op      <= ex_src2_addr_pt_ip;
  end

  // Forwarding Selection
  logic [31:0] alu_operand_a;
  logic [31:0] alu_operand_b;

  // Forward Values for Source Register 1
  always @(*) begin
    case (fa_mux_ip) 
      EX_RESULT_SELECT: alu_operand_a = alu_result_op;
      WB_RESULT_SELECT: alu_operand_a = fw_wb_data;
      ORIGINAL_SELECT: alu_operand_a = alu_operand_a_ip; 
      default:  alu_operand_a = alu_operand_a_ip;
    endcase
  end

  // Forward Values for Source Register 2
  always @(*) begin
    case (fb_mux_ip) 
      EX_RESULT_SELECT: alu_operand_b = alu_result_op;
      WB_RESULT_SELECT: alu_operand_b = fw_wb_data;
      ORIGINAL_SELECT: alu_operand_b = alu_operand_b_ip; 
      default: alu_operand_b = alu_operand_b_ip;
    endcase
  end

  // JAL (PC + offset) and JALR (rs1 + offset) targets. The ALU works out the same sum,
  // but its result mux also carries the multiplier. Taking the target from there made
  // the next PC wait for a multiply, which no jump ever does, and that was the slowest
  // path in the core. A separate adder removes it: 45 -> 60 MHz, same CPI.
  assign jump_sum = alu_operand_a + alu_operand_b;

  //Forward Values stored in Mem from stores to EX/MEM buffer
  always @(*) begin
    case (fb_mux_ip)
      MEM_DATA_EX_SELECT: mem_wdata = alu_result_op;
      MEM_DATA_WB_SELECT: mem_wdata = fw_wb_data;
      default:            mem_wdata = mem_wdata_pt_ip;
    endcase
  end 

  assign update_en_op        = next_PC_addr_valid_op;
  assign update_is_branch_op = pc_mux_ip == BRANCH_RESULT;
  assign update_taken_op     = taken;
  assign update_pc_op        = ex_pc_addr_pt_ip;
  assign update_target_op    = actual_target;

  // gshare picks the row from the PC and the branch history. The history has moved
  // on since IF made the guess, so the row is carried here and returned unchanged.
  // Working it out again could train a different counter from the one that guessed.
  assign update_bht_idx_op   = pred_bht_idx_ip;

  // Divider module flags
  assign is_div = alu_operator_ip == ALU_DIV || alu_operator_ip == ALU_DIVU 
                  || alu_operator_ip == ALU_REM || alu_operator_ip == ALU_REMU;
  
  assign div_busy_op = is_div && !div_done;

  Flush_Control U_FLUSH (
    .reset(reset),
    .alu_valid(alu_valid),
    .comparator_valid(comparator_res_valid),
    .branch_res(comparator_res),
    .pc_mux_ip(pc_mux_ip),

    // The guess and the real target, so it flushes only on a wrong guess
    .pred_taken_ip(pred_taken_ip),
    .pred_target_ip(pred_target_ip),
    .target_ip(actual_target),

    .taken_op(taken),
    .flush_en(flush_en_op)
  );

  ALU ArthimeticLogicUnit (
    .reset(reset),

    // Inputs from decode
    .alu_enable_ip(alu_enable_ip),
    .alu_operator_ip(alu_operator_ip),
    .alu_operand_a_ip(alu_operand_a),
    .alu_operand_b_ip(alu_operand_b), 

    // Outputs to LSU, MEM, and Fetch
    .alu_result_op(alu_result),
    .alu_valid_op(alu_valid)
  );

  Comparator BranchComparator (
    // Inputs from decode
    .comparator_en_ip(comparator_en_ip),
    .comparator_func_ip(comparator_func_ip),

    // The SAME post-forwarding muxes the ALU is fed. A branch's decode arm sets
    // REG_A/REG_B precisely so rs1 and rs2 ride the existing operand ports, so
    // no second pair of forwarding muxes is needed here.
    .comparator_operand_a_ip(alu_operand_a),      // forwarded rs1
    .comparator_operand_b_ip(alu_operand_b),      // forwarded rs2

    // Outputs to Flush Control (step 7.5)
    .comparator_result_op(comparator_res),        // 1 = branch taken
    .comparator_result_valid_op(comparator_res_valid)
  );

  Divider DividerUnit (
    .clock(clock),
    .reset(reset),
    .start_ip(is_div),
    .is_signed_ip(!alu_operator_ip[0]),
    .is_rem_ip(alu_operator_ip[1]),
    .dividend_ip(alu_operand_a),
    .divisor_ip(alu_operand_b),
    .done_op(div_done),
    .result_op(div_result)
  );

endmodule