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

    // Outputs to DECODE
    output logic instr_valid_op,              // Addr. signal sent is valid
    output logic [31:0] instr_data_op,      // Addr. containing the instruction in memory to fetch
	output logic [31:0] instr_pc_addr_op
);

	logic mem_instr_req_valid;
	logic [31:0] instr_mem_addr;
	logic [31:0] pc_addr;

	logic instr_valid;
	logic [31:0] instr_data;

	logic [31:0] Next_PC;

  always @(*) begin
		/**
		* Task 1
		* How should you check the stall signal and what should you assign the next PC address? 
		*/
		
		/*
		* Task 4
		* What should happen to the next PC address if a flush is enabled?
		* Make sure you address both combinational and blocking logic
		*/

    if (reset == 1'b1) 
      Next_PC = 0;
	else if (flush_en) Next_PC = alu_result_ip;
	else if (stall_ip) Next_PC = pc_addr;
    else begin
      unique case (pc_mux_ip)
        NEXTPC: Next_PC = pc_addr + 4;
        ALU_RESULT: Next_PC = alu_result_valid_ip ? alu_result_ip: pc_addr; // If not valid, then stall until valid
        default: Next_PC = pc_addr + 4;
      endcase
    end
  end

	/*
	* IF/ID Pipeline Buffer
	*
	* Task 4 - What needs to happen to these registers when flush is enabled?
	*/ 
	always_ff @(posedge clock) begin
		if ((reset == 1'b1) || (flush_en)) begin
			instr_valid_op <= 0;
			instr_data_op <= 0;
			instr_pc_addr_op <= 0;
		end
		else if (stall_ip == 1'b1) begin 
			instr_pc_addr_op <= instr_pc_addr_op;
			instr_valid_op <= instr_valid_op;
			instr_data_op <= instr_data_op;
		end
		else begin
			instr_pc_addr_op <= pc_addr;
			instr_valid_op <= instr_valid;
			instr_data_op <= instr_data;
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

endmodule