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
//      Instruction Fetch Stage for a 5 Stage RISCV Processor
//
//***********************************************************

import CORE_PKG::*;

module IF_Stage (
    // General Inputs
    input logic clock,
    input logic reset,
	input logic mem_en,
    input logic instr_gnt_ip,               // Input signal from DRAM to grant access
    input logic flush_en,                   //Input signal from flush controller in Execute stage

    // Inputs from Decode
    input pc_mux pc_mux_ip,
    input logic stall_ip,										// From stall control in Decode stage

    // Inputs from ALU
    input logic [31:0] alu_result_ip,
	input logic alu_result_valid_ip,

    // Inputs from EX to train the branch predictor: what a branch or jump really did
    input logic update_en_ip,               // a branch or jump is in EX this cycle
    input logic update_is_branch_ip,        // 1 = conditional branch, 0 = JAL/JALR
    input logic update_taken_ip,            // did it really jump?
    input logic [31:0] update_pc_ip,        // its PC
    input logic [31:0] update_target_ip,    // where it really goes
    input logic [7:0] update_bht_idx_ip,    // BHT row its guess came from, so that same row is trained

    // Outputs to DECODE
    output logic instr_valid_op,              // Addr. signal sent is valid
    output logic [31:0] instr_data_op,      // Addr. containing the instruction in memory to fetch
	output logic [31:0] instr_pc_addr_op,

    // The guess made for this instruction. It travels with it to EX, which checks it
    output logic pred_taken_op,             // 1 = guessed that it jumps
    output logic [31:0] pred_target_op,     // where it was guessed to go
    output logic [7:0] pred_bht_idx_op      // BHT row the guess came from. EX can't work it out
                                            // again, because the history will have changed
);

	logic mem_instr_req_valid;
	logic [31:0] instr_mem_addr;
	logic [31:0] pc_addr;

	logic instr_valid;
	logic [31:0] instr_data;

	logic [31:0] Next_PC;

	// The predictor's guess for the instruction being fetched now (at pc_addr)
	logic pred_taken;
	logic [31:0] pred_target;
	logic [7:0] pred_bht_idx;

  always @(*) begin
    if (reset == 1'b1) 
      Next_PC = 0;
	else if (flush_en) Next_PC = alu_result_ip;
	else if (stall_ip) Next_PC = pc_addr;
    else begin
      Next_PC = pred_taken ? pred_target : pc_addr + 4;
    end
  end

	always_ff @(posedge clock) begin
		if ((reset == 1'b1) || (flush_en)) begin
			instr_valid_op <= 0;
			instr_data_op <= 0;
			instr_pc_addr_op <= 0;
			pred_taken_op <= 0;            // an empty slot has no guess, so EX must not check one
			pred_target_op <= 0;
			pred_bht_idx_op <= 0;
		end
		else if (stall_ip == 1'b1) begin 
			instr_pc_addr_op <= instr_pc_addr_op;
			instr_valid_op <= instr_valid_op;
			instr_data_op <= instr_data_op;
			pred_taken_op <= pred_taken_op;      // same instruction is held, so keep its guess
			pred_target_op <= pred_target_op;
			pred_bht_idx_op <= pred_bht_idx_op;
		end
		else begin
			instr_pc_addr_op <= pc_addr;
			instr_valid_op <= instr_valid;
			instr_data_op <= instr_data;
			pred_taken_op <= pred_taken;
			pred_target_op <= pred_target;
			pred_bht_idx_op <= pred_bht_idx;
		end
	end

	Fetch FetchModule (
		// General Inputs
		.clock(clock),
		.reset(reset),
		.instr_gnt_ip(mem_gnt_req),

		.Next_PC_ip(Next_PC),

		// Outputs to Instruction Memory
		.instr_req_op(mem_instr_req_valid),
		.instr_addr_op(instr_mem_addr),

		.pc_addr(pc_addr)
	);

	Instr_Mem InstructionMemory (
		.clock(clock),
		.mem_en(mem_en),

		.instr_req_ip(mem_instr_req_valid),                 
		.instr_addr_ip(instr_mem_addr), 

		.instr_valid_op(instr_valid),         
		.instr_data_op(instr_data)  
	);

	Branch_Predictor BranchPredictor (
		.clock(clock),
		.reset(reset),

		// Lookup: guess for the instruction being fetched now
		.pc_ip(pc_addr),
		.pred_taken_op(pred_taken),
		.pred_target_op(pred_target),
		.pred_bht_idx_op(pred_bht_idx),

		// Update: the real result of an OLDER branch or jump, now in EX
		.update_en_ip(update_en_ip),
		.update_is_branch_ip(update_is_branch_ip),
		.update_taken_ip(update_taken_ip),
		.update_pc_ip(update_pc_ip),
		.update_target_ip(update_target_ip),
		.update_bht_idx_ip(update_bht_idx_ip)
	);

endmodule