// ECE 3058 Architecture Concurrency and Energy in Computation
//
// RISCV Processor System Verilog Behavioral Model
//
// School of Electrical & Computer Engineering
// Georgia Institute of Technology
// Atlanta, GA 30332
//
//	Engineer: Zou, Ivan
//  Functionality:
//      Core Unit for the 5 Stage RISVC Processor
//
//***********************************************************

import CORE_PKG::*;

module Core (
	// Input signals
	input logic clock,
	input logic reset,

	// Both memories are OUTSIDE the core, so an SoC can put an address decoder between
	// the core and its RAM and devices. Both ports answer one clock edge after the request.

	// Instruction memory
	output logic imem_req_op,                                               // fetch this cycle
	output logic [31:0] imem_addr_op,                                       // byte address of the instruction
	input logic imem_valid_ip,                                              // the instruction below is valid
	input logic [31:0] imem_data_ip,                                        // the instruction, one edge after its address

	// Data memory
	output logic dmem_req_op,                                               // a load or store is in MEM
	output load_store_func_code dmem_operator_op,                           // which one: LB, LH, LW, LBU, LHU, SB, SH or SW
	output logic [31:0] dmem_addr_op,                                       // byte address
	output logic [31:0] dmem_wdata_op,                                      // store data, in the lowest bits for SB and SH
	input logic dmem_gnt_ip,                                                // memory is on. NOT a wait signal: MEM cannot stall yet
	input logic [31:0] dmem_rdata_ip                                        // the whole word at the address, one edge later
);

	localparam INSTR_START_PC = 0;
	localparam DATA_START_PC = 127; 										// address that separates instruction from data

	//~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
	// Signals and outputs
	//~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

	// Fetch Instruction Signals
	logic [31:0] next_instr_addr; 											// PC + 4
	logic [31:0] instr_mem_data;												// instruction that memory loads out
	logic instr_mem_valid;															// validity of instruction loaded out

	// Decode signals 
	pc_mux pc_mux_select;                                                  //selects the next PC
	logic [31:0] pc_branch_offset;                                         //adds the imm to the PC in case it's a branch or jal instruction

	// Load/Store Mem Signals
	logic [31:0] DRAM_wdata;
	load_store_func_code lsu_load_operator;                                 // which load is in WB, so it can size and extend that word
	logic [1:0] lsu_load_offset;                                            // which byte of the word its address pointed at
	logic mem_data_req_valid;														// Validity of request sent to mem for store/load

	// ALU Signals 
	alu_opcode_e alu_operator;													// operation that ALU should perform
	logic [31:0] alu_operand_a;													// alu src register 1
	logic [31:0] alu_operand_b;													// alu src register 2
	logic [31:0] alu_result;														// result of the ALU operation
	logic [31:0] alu_next_pc_addr;											// result of the ALU but forwarded immediately to Fetch so skip CLK (combinationally send it to Fetch to save a cycle). This is the jump-resolution feedback path.
	logic alu_next_pc_addr_valid;
	logic alu_valid;																		// if the result of the ALU operation is valid
	logic alu_en;																				// enable the ALU
	logic [31:0] wb_alu_result;													// Pass through signal of ALU result through the Mem Stage

	// Comparator Signals
	comparator_func_code comparator_func;								// which comparison a branch performs; == B-type funct3
	logic comparator_en;																// only a branch enables the comparator; the func alone means nothing

	// Forwarded Signal from ID to EX
	load_store_func_code id_lsu_operator_pt;                                   // Pass thorugh signal of lsu control from (wht is the op)
	logic id_lsu_en_pt;                                                        // Pass through enable signal (is this a mme op?)

	logic ex_lsu_en;                                                           // sanme pass through signals as above now once passed to the ex stage.
	load_store_func_code ex_lsu_operator;        
	logic [31:0] ex_DRAM_wdata;                                                //res of alu to dram
	logic [31:0] lsu_DRAM_wdata;                                               //store data after the MEM->MEM forward mux, straight to the DRAM write port

	// Writeback Mux Pass Through Signals
	write_back_mux_selector id_wb_mux_op;                                      //wb mux sel passed through by stages fom decode to wb
	write_back_mux_selector ex_wb_mux_pt;
	write_back_mux_selector lsu_wb_mux_pt;

	// ALU Result pass through
	logic [31:0] ex_alu_result_pt;                                            // alu res passing through grom ex stage (skipping mem stage)
	logic ex_alu_result_valid_pt;
	logic [31:0] lsu_alu_result_pt;                                           // alu res passing through the lsu stae 
	logic lsu_alu_result_valid_pt;

	// Valid Data Addr to fetch from Memory from LSU to DRAM
	logic valid_mem_data_addr;                                               // lets mem know that there is a valud data access

	// Write Reg Address Passthrough Signals
	logic [4:0] id_write_addr_reg_op;                                                      
	logic [4:0] ex_write_addr_reg_op;
	logic [4:0] lsu_write_addr_reg_op;

	//inpsa for forwardingf unit
	logic [6:0] fwd_instr_opcode;                                            //instr currently in ex's opcode so fwding unit can check if it's reading fromj a rg at all.             
	logic [4:0] fwd_src1_reg_addr;                                           //src regs for instr currently in ex so the fwding unit can check if it is currently present in Mem / WB
	logic [4:0] fwd_src2_reg_addr;
	logic [4:0] mem_src2_reg_addr;                                            //rs2 of the instr currently in MEM, for store-data MEM->MEM forwarding

	logic [31:0] if_instr_pc_addr;                                           //pc from fetch to mem
	logic [31:0] id_instr_pc_addr_pt;
	logic [31:0] ex_instr_pc_addr_pt;
	logic [31:0] lsu_instr_pc_addr_pt;                                       //pc val sent passed through from here to wb so that it can wb pc + 4 tpo the dest reg.

	logic [31:0] id_uimmd_pt;
	logic [31:0] ex_uimmd_pt;
	logic [31:0] lsu_uimmd_pt;

	logic [31:0] writeback_data;
	logic writeback_data_valid;

	// Foward Mux Signals
	forward_mux_code FA;
	forward_mux_code FB;
	logic MEM_WDATA_SEL;                                                     //1 = take the WB value as store data (MEM->MEM forward)

	// Stall signal propogated to relevant modules
	logic stall;
	// Checks for if a divide is going on
	logic div_busy;
	
	//Flush signal propogated to relevant modules
	logic flush_en;

	// Branch predictor: the guess, carried from IF to EX alongside its instruction
	logic id_pred_taken;                                                     //guess for the instr now in ID
	logic [31:0] id_pred_target;
	logic [7:0] id_pred_bht_idx;                                             //BHT row that guess came from
	logic ex_pred_taken;                                                     //guess for the instr now in EX, which checks it
	logic [31:0] ex_pred_target;
	logic [7:0] ex_pred_bht_idx;

	// Branch predictor: the real result, sent from EX back to the predictor in IF
	logic update_en;                                                         //a branch or jump is in EX
	logic update_is_branch;
	logic update_taken;
	logic [31:0] update_pc;
	logic [31:0] update_target;
	logic [7:0] update_bht_idx;                                              //the row to train: the same one that made the guess

	IF_Stage InstructionFetch_Module (
		// General Inputs
		.clock(clock),
		.reset(reset),
		.instr_gnt_ip(dmem_gnt_ip),
		.flush_en(flush_en),

		// Instruction memory, outside the core
		.imem_req_op(imem_req_op),
		.imem_addr_op(imem_addr_op),
		.imem_valid_ip(imem_valid_ip),
		.imem_data_ip(imem_data_ip),

		// Inputs from Decode
		.pc_mux_ip(pc_mux_select),
		.stall_ip(stall | div_busy),

		// Inputs from EX of possible new PC 
		.alu_result_ip(alu_next_pc_addr),
		.alu_result_valid_ip(alu_next_pc_addr_valid),

		// Inputs from EX to train the branch predictor
		.update_en_ip(update_en),
		.update_is_branch_ip(update_is_branch),
		.update_taken_ip(update_taken),
		.update_pc_ip(update_pc),
		.update_target_ip(update_target),
		.update_bht_idx_ip(update_bht_idx),

		// Outputs to Decode
		.instr_valid_op(instr_mem_valid),
		.instr_data_op(instr_mem_data),
		.instr_pc_addr_op(if_instr_pc_addr),
		.pred_taken_op(id_pred_taken),
		.pred_target_op(id_pred_target),
		.pred_bht_idx_op(id_pred_bht_idx)
	);

	ID_Stage InstructionDecode_Module (
		// General Inputs
		.clock(clock),
		.reset(reset),
		.pc(if_instr_pc_addr),
		.pc4(next_instr_addr),
		
		.flush_en(flush_en),
		.div_busy_ip(div_busy),                                              //hold ID/EX, so the divide stays in EX

		// Inputs from MEM
		.instr_data_valid_ip(instr_mem_valid),
		.instr_data_ip(instr_mem_data),
		.mem_dest_reg_ip(ex_write_addr_reg_op),
		.mem_wb_mux_ip(ex_wb_mux_pt),

		.write_reg_addr_ip(lsu_write_addr_reg_op),
		.wb_data_ip(writeback_data),
        .wb_data_valid_ip(writeback_data_valid),

		// Outputs to ALU and Comparator
		.alu_operator_op(alu_operator),
		.alu_en_op(alu_en),
		.alu_operand_a_ex_op(alu_operand_a),
		.alu_operand_b_ex_op(alu_operand_b),
		.comparator_en_op(comparator_en),
		.comparator_func_op(comparator_func),

		// Branch guess, passed through from IF to EX
		.pred_taken_ip(id_pred_taken),
		.pred_target_ip(id_pred_target),
		.pred_bht_idx_ip(id_pred_bht_idx),
		.pred_taken_op(ex_pred_taken),
		.pred_target_op(ex_pred_target),
		.pred_bht_idx_op(ex_pred_bht_idx),

		// Pass through writeback signal
		.write_reg_addr_op(id_write_addr_reg_op),
		.wb_mux_op(id_wb_mux_op),
		.id_pc_addr_pt_op(id_instr_pc_addr_pt),
		.id_uimmd_pt_op(id_uimmd_pt),

		// Outputs to LSU
		.en_lsu_op(id_lsu_en_pt),
		.lsu_operator_op(id_lsu_operator_pt),

		// Outputs to MEM	
		.mem_wdata_op(DRAM_wdata),

		.EX_instruction_opcode(fwd_instr_opcode),
		.ID_src1_reg_addr(fwd_src1_reg_addr),
		.ID_src2_reg_addr(fwd_src2_reg_addr),

		// Outputs to Fetch
		.pc_branch_offset_op(pc_branch_offset),
		.pc_mux_op(pc_mux_select),

		.stall_op(stall)
	);

	FWD_Control ForwardController_Module (
		.reset(reset), 

		// Input from decode stage
		.id_instr_opcode_ip(fwd_instr_opcode),

		.EX_MEM_wb_mux_ip(ex_wb_mux_pt),
		.MEM_WB_wb_mux_ip(lsu_wb_mux_pt),

		.EX_MEM_dest_ip(ex_write_addr_reg_op), // EX/MEM Dest Register
		.MEM_WB_dest_ip(lsu_write_addr_reg_op), // MEM/WB Dest Register
		.ID_dest_rs1_ip(fwd_src1_reg_addr), // Rs from decode stage
		.ID_dest_rs2_ip(fwd_src2_reg_addr), // Rt from decode stage

		// EX/MEM buffer outputs: identify a store sitting in MEM
		.MEM_lsu_en_ip(ex_lsu_en),
		.MEM_lsu_operator_ip(ex_lsu_operator),
		.MEM_src2_addr_ip(mem_src2_reg_addr),

		// Outputs to Execute Unit
		.fa_mux_op(FA), //select lines for forwarding muxes (Rs)
		.fb_mux_op(FB), //select lines for forwarding muxes (Rt)

		// Output to the Load Store Unit
		.mem_wdata_mux_op(MEM_WDATA_SEL)
	);

	EX_Stage InstructionExecute_Module (
		.clock(clock), 
		.reset(reset), 

		// Inputs from Decode for ALU
		.alu_enable_ip(alu_en),
		.alu_operator_ip(alu_operator),
		.alu_operand_a_ip(alu_operand_a),
		.alu_operand_b_ip(alu_operand_b),

		// Inputs from Decode for Comparator
		.comparator_en_ip(comparator_en),
		.comparator_func_ip(comparator_func),

		// Signals from Forw Controller
		.fa_mux_ip(FA),
		.fb_mux_ip(FB),
		.fw_wb_data(writeback_data),
		//.fw_mem_alu_data(ex_alu_result_pt), //fwded data from mem stage

		// Pass-Through Signals to Memory
		.lsu_enable_pt_ip(id_lsu_en_pt),
		.ex_lsu_operator_pt_ip(id_lsu_operator_pt), 
		.mem_wdata_pt_ip(DRAM_wdata),
		.ex_wb_mux_ip(id_wb_mux_op),
		.ex_write_reg_addr_pt_ip(id_write_addr_reg_op),
		.ex_pc_addr_pt_ip(id_instr_pc_addr_pt),
		.ex_uimmd_pt_ip(id_uimmd_pt),

		// Pass-Through to Forward Controller for store-data hazards
		.ex_src2_addr_pt_ip(fwd_src2_reg_addr),

		// Pass-Through to Fetch based on Flush Controller and Writeback
		.pc_mux_ip(pc_mux_select),
		// pc_branch offset to calculate branch address if 
		.pc_branch_offset_ip(pc_branch_offset),

		// Outputs of Pass-Through Signals to Memory
		.lsu_enable_pt_op(ex_lsu_en),
		.ex_lsu_operator_pt_op(ex_lsu_operator),
		.mem_wdata_pt_op(ex_DRAM_wdata),
		.ex_write_reg_addr_pt_op(ex_write_addr_reg_op),

		// Outputs of Pass-Through Signals to Forward Controller
		.ex_src2_addr_pt_op(mem_src2_reg_addr),

		// Outputs to LSU, MEM, and Fetch
		.alu_result_op(ex_alu_result_pt),
		.alu_valid_op(ex_alu_result_valid_pt),

		// Branch guess to check against the real result
		.pred_taken_ip(ex_pred_taken),
		.pred_target_ip(ex_pred_target),
		.pred_bht_idx_ip(ex_pred_bht_idx),

		// Real result, back to the branch predictor in IF
		.update_en_op(update_en),
		.update_is_branch_op(update_is_branch),
		.update_taken_op(update_taken),
		.update_pc_op(update_pc),
		.update_target_op(update_target),
		.update_bht_idx_op(update_bht_idx),

		// Outputs to forward to Fetch for Flush Control
		.next_PC_addr_op(alu_next_pc_addr),
		.next_PC_addr_valid_op(alu_next_pc_addr_valid),

		.ex_wb_mux_op(ex_wb_mux_pt),
		.ex_pc_addr_pt_op(ex_instr_pc_addr_pt),
		.ex_uimmd_pt_op(ex_uimmd_pt),
		.flush_en_op(flush_en),

		// 1 while a divide is running. Goes to IF and ID so they hold
		.div_busy_op(div_busy)
	);


	Mem_Stage LoadStoreUnit (
		// General Inputs
		.clock(clock),
		.reset(reset),
		.data_gnt_i(dmem_gnt_ip),

		// Inputs from Decode
		.lsu_en_ip(ex_lsu_en),
		.lsu_operator_ip(ex_lsu_operator),

		// Inputs from ALU
		.alu_valid_ip(ex_alu_result_valid_pt),
		.mem_addr_ip(ex_alu_result_pt),

		// Store-data path: the buffered value, the WB value, and the select
		.mem_wdata_pt_ip(ex_DRAM_wdata),
		.fw_wb_data_ip(writeback_data),
		.mem_wdata_mux_ip(MEM_WDATA_SEL),

		// pass through ALU result and valid signal to writeback 
		.wb_alu_result_pt_ip(ex_alu_result_pt),
		.wb_alu_result_valid_pt_ip(ex_alu_result_valid_pt),
		.lsu_wb_mux_pt_ip(ex_wb_mux_pt),
		.lsu_write_reg_addr_pt_ip(ex_write_addr_reg_op),
		.lsu_pc_addr_pt_ip(ex_instr_pc_addr_pt),
		.lsu_uimmd_pt_ip(ex_uimmd_pt),

		.wb_alu_result_pt_op(lsu_alu_result_pt),
		.wb_alu_result_valid_pt_op(lsu_alu_result_valid_pt),
		.lsu_wb_mux_pt_op(lsu_wb_mux_pt),
		.lsu_write_reg_addr_pt_op(lsu_write_addr_reg_op),
		.lsu_pc_addr_pt_op(lsu_instr_pc_addr_pt),
		.lsu_uimmd_pt_op(lsu_uimmd_pt),

		// Outputs to WB, which sizes and extends the loaded word
		.data_req_op(mem_data_req_valid),
		.load_operator_op(lsu_load_operator),
		.load_offset_op(lsu_load_offset),

		// Output to Main Memory
		.data_addr_valid_op(valid_mem_data_addr),

		// Output to Main Memory: store data after MEM->MEM forwarding
		.dram_wdata_op(lsu_DRAM_wdata)
	);

	// Data memory port. Everything here belongs to the instruction in MEM.
	assign dmem_req_op      = valid_mem_data_addr;
	assign dmem_operator_op = ex_lsu_operator;
	assign dmem_addr_op     = ex_alu_result_pt;
	assign dmem_wdata_op    = lsu_DRAM_wdata;

	WB_Stage WriteBack_Module(
		.reset(reset), 

		// Forwarded execution results from ALU and mem stages
  	.WB_wb_mux_ip(lsu_wb_mux_pt),

 		.WB_alu_result_ip(lsu_alu_result_pt),
  	.WB_alu_result_valid_ip(lsu_alu_result_valid_pt),

  	.WB_mem_word_ip(dmem_rdata_ip),
  	.WB_mem_result_valid_ip(mem_data_req_valid),
  	.WB_load_operator_ip(lsu_load_operator),
  	.WB_load_offset_ip(lsu_load_offset),

  	.WB_immediate_ip(lsu_uimmd_pt),
  	.WB_pc_ip(lsu_instr_pc_addr_pt),

		// Outputs to FWD and Decode Module
  	.WB_regfile_write_valid(writeback_data_valid),
  	.WB_regfile_write_data(writeback_data)
	);

endmodule