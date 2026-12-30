//***********************************************************
//  Module:     core_checks, regfile_checks
//  Functionality:
//      Assertions: rules the core must obey in every cycle, whatever program it runs.
//      Coverage:   which hazards, branches and stalls the tests really made happen.
//
//      The bind lines at the end of the file attach these modules to the design from outside,
//      so the design files do not know about them.
//      Icarus cannot run this. Use:  python tests/checks/run.py   (Vivado's simulator)
//
//      Reading a rule:   a |-> b    whenever a is true, b must be true in the same cycle
//                        a |=> b    whenever a is true, b must be true in the next cycle
//***********************************************************
import CORE_PKG::*;

// A rule is checked on every clock edge, except during reset
`define RULE(name, rule) \
	name: assert property (@(posedge clock) disable iff (reset !== 1'b0) rule) \
		else $error(`"RULE name`");

module core_checks (
	input logic clock, reset,
	input logic [31:0] pc, redirect_pc,             // the PC being fetched, and where a flush sends it
	input logic stall, div_busy, flush_en,
	input logic if_valid,                           // instruction in ID
	input logic [31:0] if_instr,
	input logic [6:0] ex_opcode,                    // instruction in EX. 0 is an empty slot
	input logic [31:0] ex_pc,
	input logic [4:0] ex_rs1, ex_rs2,
	input write_back_mux_selector ex_wb, mem_wb,    // what the instructions in EX and MEM write back
	input forward_mux_code fa, fb,
	input logic mem_to_mem,                         // a store in MEM takes its data from WB
	input logic resolve, is_branch, taken, guess_taken,     // a branch or jump in EX
	input comparator_func_code func,
	input logic dmem_req,
	input load_store_func_code dmem_operator,
	input logic [31:0] dmem_addr
);
	logic hold;
	assign hold = (stall || div_busy) && !flush_en;

	// ---- Stalls: the front of the pipeline holds, and an empty slot goes into EX ----
	`RULE(stall_holds_pc,         hold |=> $stable(pc))
	`RULE(stall_holds_decode,     hold |=> $stable(if_instr) && $stable(if_valid))
	`RULE(stall_only_after_load,  stall |-> ex_opcode == OPCODE_LOAD)
	`RULE(stall_makes_bubble,     stall |=> ex_opcode == 0 && ex_wb == NO_WRITEBACK)
	`RULE(stall_lasts_one_cycle,  stall |=> !stall)

	// ---- Flushes ----
	`RULE(flush_redirects_pc,     flush_en |=> pc == $past(redirect_pc))
	`RULE(flush_empties_pipeline, flush_en |=> !if_valid && ex_opcode == 0 && ex_wb == NO_WRITEBACK)
	`RULE(flush_needs_a_reason,   flush_en |-> resolve || guess_taken)

	// ---- Forwarding ----
	// A load in MEM has only its address so far. Forwarding that would be wrong data
	`RULE(no_load_from_mem_a,     fa == EX_RESULT_SELECT |-> mem_wb != READ_MEM_RESULT)
	`RULE(no_load_from_mem_b,     fb == EX_RESULT_SELECT |-> mem_wb != READ_MEM_RESULT)
	// x0 is always 0, even if an instruction names it as its destination
	`RULE(no_forward_to_x0_a,     fa != ORIGINAL_SELECT |-> ex_rs1 != 0)
	`RULE(no_forward_to_x0_b,     fb != ORIGINAL_SELECT |-> ex_rs2 != 0)

	// ---- Divider: the divide stays in EX and writes nothing until it is finished ----
	`RULE(divide_stays_in_ex,     div_busy |=> $stable(ex_pc) && $stable(ex_opcode))
	`RULE(divide_not_written,     div_busy |=> mem_wb == NO_WRITEBACK)
	`RULE(divide_ends,            div_busy |-> ##[1:34] !div_busy)

	// ---- Nothing important may be unknown (x) ----
	`RULE(control_is_known,       !$isunknown({pc, stall, div_busy, flush_en, fa, fb, dmem_req}))
	`RULE(memory_access_is_known, dmem_req |-> dmem_operator != NOP && !$isunknown({dmem_operator, dmem_addr}))

	// ---------------------------------------------------------------------------------------
	// Coverage. Each bin is one case that a test should have reached
	// ---------------------------------------------------------------------------------------
	// Where each operand of the instruction in EX came from: the register file, MEM or WB
	covergroup forwarding @(posedge clock iff (!reset && !div_busy));
		option.per_instance = 1;
		rs1: coverpoint {ex_opcode, fa} {
			bins op_reg     = {{OPCODE_OP,     ORIGINAL_SELECT}};
			bins op_mem     = {{OPCODE_OP,     EX_RESULT_SELECT}};
			bins op_wb      = {{OPCODE_OP,     WB_RESULT_SELECT}};
			bins opimm_reg  = {{OPCODE_OPIMM,  ORIGINAL_SELECT}};
			bins opimm_mem  = {{OPCODE_OPIMM,  EX_RESULT_SELECT}};
			bins opimm_wb   = {{OPCODE_OPIMM,  WB_RESULT_SELECT}};
			bins load_reg   = {{OPCODE_LOAD,   ORIGINAL_SELECT}};
			bins load_mem   = {{OPCODE_LOAD,   EX_RESULT_SELECT}};
			bins load_wb    = {{OPCODE_LOAD,   WB_RESULT_SELECT}};
			bins store_reg  = {{OPCODE_STORE,  ORIGINAL_SELECT}};
			bins store_mem  = {{OPCODE_STORE,  EX_RESULT_SELECT}};
			bins store_wb   = {{OPCODE_STORE,  WB_RESULT_SELECT}};
			bins branch_reg = {{OPCODE_BRANCH, ORIGINAL_SELECT}};
			bins branch_mem = {{OPCODE_BRANCH, EX_RESULT_SELECT}};
			bins branch_wb  = {{OPCODE_BRANCH, WB_RESULT_SELECT}};
			bins jalr_reg   = {{OPCODE_JALR,   ORIGINAL_SELECT}};
			bins jalr_mem   = {{OPCODE_JALR,   EX_RESULT_SELECT}};
			bins jalr_wb    = {{OPCODE_JALR,   WB_RESULT_SELECT}};
		}
		rs2: coverpoint {ex_opcode, fb} {
			bins op_reg     = {{OPCODE_OP,     ORIGINAL_SELECT}};
			bins op_mem     = {{OPCODE_OP,     EX_RESULT_SELECT}};
			bins op_wb      = {{OPCODE_OP,     WB_RESULT_SELECT}};
			bins branch_reg = {{OPCODE_BRANCH, ORIGINAL_SELECT}};
			bins branch_mem = {{OPCODE_BRANCH, EX_RESULT_SELECT}};
			bins branch_wb  = {{OPCODE_BRANCH, WB_RESULT_SELECT}};
			bins store_reg  = {{OPCODE_STORE,  ORIGINAL_SELECT}};
			bins store_mem  = {{OPCODE_STORE,  MEM_DATA_EX_SELECT}};
			bins store_wb   = {{OPCODE_STORE,  MEM_DATA_WB_SELECT}};
		}
		store_data: coverpoint mem_to_mem { bins from_wb = {1}; }
	endgroup

	// Which instruction had to wait for a load, and whether a flush followed it
	covergroup stalls @(posedge clock iff !reset);
		option.per_instance = 1;
		waiting: coverpoint {stall, if_instr[6:0]} {
			bins op     = {{1'b1, OPCODE_OP}};
			bins opimm  = {{1'b1, OPCODE_OPIMM}};
			bins load   = {{1'b1, OPCODE_LOAD}};
			bins store  = {{1'b1, OPCODE_STORE}};
			bins branch = {{1'b1, OPCODE_BRANCH}};
			bins jalr   = {{1'b1, OPCODE_JALR}};
		}
		// The branch waits, reaches EX two cycles later, and turns out to be guessed wrong
		then_flush: coverpoint {stall, flush_en} {
			bins two_later = (2'b10 => 2'b00 => 2'b01);
		}
		divide: coverpoint div_busy { bins busy = {1}; }
	endgroup

	// Every comparison, by what the branch did and what was guessed
	covergroup branches @(posedge clock iff (!reset && resolve && is_branch));
		option.per_instance = 1;
		result: coverpoint {func, taken, guess_taken} {
			bins beq_right_not   = {{COMP_BEQ, 2'b00}};
			bins beq_wrong_not   = {{COMP_BEQ, 2'b01}};
			bins beq_wrong_taken = {{COMP_BEQ, 2'b10}};
			bins beq_right_taken = {{COMP_BEQ, 2'b11}};
			bins bne_right_not   = {{COMP_BNE, 2'b00}};
			bins bne_wrong_not   = {{COMP_BNE, 2'b01}};
			bins bne_wrong_taken = {{COMP_BNE, 2'b10}};
			bins bne_right_taken = {{COMP_BNE, 2'b11}};
			bins blt_right_not   = {{COMP_BLT, 2'b00}};
			bins blt_wrong_not   = {{COMP_BLT, 2'b01}};
			bins blt_wrong_taken = {{COMP_BLT, 2'b10}};
			bins blt_right_taken = {{COMP_BLT, 2'b11}};
			bins bge_right_not   = {{COMP_BGE, 2'b00}};
			bins bge_wrong_not   = {{COMP_BGE, 2'b01}};
			bins bge_wrong_taken = {{COMP_BGE, 2'b10}};
			bins bge_right_taken = {{COMP_BGE, 2'b11}};
			bins bltu_right_not   = {{COMP_BLT_U, 2'b00}};
			bins bltu_wrong_not   = {{COMP_BLT_U, 2'b01}};
			bins bltu_wrong_taken = {{COMP_BLT_U, 2'b10}};
			bins bltu_right_taken = {{COMP_BLT_U, 2'b11}};
			bins bgeu_right_not   = {{COMP_BGE_U, 2'b00}};
			bins bgeu_wrong_not   = {{COMP_BGE_U, 2'b01}};
			bins bgeu_wrong_taken = {{COMP_BGE_U, 2'b10}};
			bins bgeu_right_taken = {{COMP_BGE_U, 2'b11}};
		}
	endgroup

	// Jumps always go, so the last case is a JALR guessed taken, but to the wrong place
	covergroup jumps @(posedge clock iff (!reset && resolve && !is_branch));
		option.per_instance = 1;
		result: coverpoint {ex_opcode, guess_taken, flush_en} {
			bins jal_not_guessed   = {{OPCODE_JAL,  2'b01}};
			bins jal_right         = {{OPCODE_JAL,  2'b10}};
			bins jalr_not_guessed  = {{OPCODE_JALR, 2'b01}};
			bins jalr_right        = {{OPCODE_JALR, 2'b10}};
			bins jalr_wrong_target = {{OPCODE_JALR, 2'b11}};
		}
	endgroup

	forwarding cov_forwarding = new;
	stalls     cov_stalls     = new;
	branches   cov_branches   = new;
	jumps      cov_jumps      = new;
endmodule

module regfile_checks (
	input logic clock, reset,
	input logic [4:0] raddr_a, raddr_b,
	input logic [31:0] rdata_a, rdata_b
);
	`RULE(x0_reads_zero_a, raddr_a == 0 |-> rdata_a == 0)
	`RULE(x0_reads_zero_b, raddr_b == 0 |-> rdata_b == 0)
endmodule

bind Core core_checks checks (
	.clock(clock), .reset(reset),
	.pc(InstructionFetch_Module.pc_addr), .redirect_pc(alu_next_pc_addr),
	.stall(stall), .div_busy(div_busy), .flush_en(flush_en),
	.if_valid(instr_mem_valid), .if_instr(instr_mem_data),
	.ex_opcode(fwd_instr_opcode), .ex_pc(id_instr_pc_addr_pt),
	.ex_rs1(fwd_src1_reg_addr), .ex_rs2(fwd_src2_reg_addr),
	.ex_wb(id_wb_mux_op), .mem_wb(ex_wb_mux_pt),
	.fa(FA), .fb(FB), .mem_to_mem(MEM_WDATA_SEL),
	.resolve(update_en), .is_branch(update_is_branch), .taken(update_taken), .guess_taken(ex_pred_taken),
	.func(comparator_func),
	.dmem_req(dmem_req_op), .dmem_operator(dmem_operator_op), .dmem_addr(dmem_addr_op)
);

bind Register_File regfile_checks checks (
	.clock(clock), .reset(reset),
	.raddr_a(raddr_a_ip), .raddr_b(raddr_b_ip), .rdata_a(raddr_a_op), .rdata_b(raddr_b_op)
);
