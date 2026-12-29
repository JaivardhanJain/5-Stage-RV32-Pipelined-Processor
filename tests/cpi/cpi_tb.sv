//***********************************************************
//  Module:     cpi_tb
//  Functionality:
//      Measures cycles per instruction for one program, and says where
//      every lost cycle went. Run it through cpi.py.
//
//      It watches EX, because an instruction that reaches EX always
//      completes: a flush only kills what is in IF and ID. So each cycle EX
//      holds either a real instruction or a bubble, and each bubble carries
//      a tag naming what created it:
//
//          cycles = instructions + load-use + write-back + branch + jump
//
//      Counting starts when the instruction at +start enters EX and stops
//      when the one at +stop does, so reset and pipeline fill are excluded.
//***********************************************************
`timescale 1ns / 1ns

module cpi_tb;
	import CORE_PKG::*;

	localparam MEM_BYTES  = 8192;            // a multiple of 4
	localparam MAX_CYCLES = 200000;

	typedef enum {NONE, LOAD_USE, WRITE_BACK, BRANCH, JUMP} cause_t;

	logic clk = 1;
	logic reset = 1;
	logic mem_enable = 1;
	string hex;
	logic [31:0] start_pc, stop_pc;
	logic [7:0] image [0:MEM_BYTES-1];

	// The core and its two memories, connected the way an SoC would
	logic        imem_req, imem_valid;
	logic [31:0] imem_addr, imem_data;
	logic        dmem_req, dmem_gnt;
	logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
	CORE_PKG::load_store_func_code dmem_operator;

	Core core_proc(
		.clock(clk),
		.reset(reset),

		.imem_req_op(imem_req),
		.imem_addr_op(imem_addr),
		.imem_valid_ip(imem_valid),
		.imem_data_ip(imem_data),

		.dmem_req_op(dmem_req),
		.dmem_operator_op(dmem_operator),
		.dmem_addr_op(dmem_addr),
		.dmem_wdata_op(dmem_wdata),
		.dmem_gnt_ip(dmem_gnt),
		.dmem_rdata_ip(dmem_rdata)
	);

	Instr_Mem #(.PARAM_MEM_length(MEM_BYTES)) InstructionMemory (
		.clock(clk),
		.mem_en(mem_enable),
		.instr_req_ip(imem_req),
		.instr_addr_ip(imem_addr),
		.instr_valid_op(imem_valid),
		.instr_data_op(imem_data)
	);

	DRAM #(.PARAM_MEM_length(MEM_BYTES)) MainMemory (
		.clock(clk),
		.mem_en(mem_enable),
		.data_req_ip(dmem_req),
		.data_addr_ip(dmem_addr),
		.wdata_ip(dmem_wdata),
		.lsu_operator(dmem_operator),
		.mem_gnt_op(dmem_gnt),
		.load_data_op(dmem_rdata)
	);

	always #1 clk <= ~clk;

	initial begin
		if (!$value$plusargs("hex=%s", hex) || !$value$plusargs("start=%h", start_pc)
		    || !$value$plusargs("stop=%h", stop_pc)) begin
			$display("ERROR need +hex, +start and +stop");
			$finish;
		end
		#1;                                    // after the memories zero themselves
		for (int i = 0; i < MEM_BYTES; i++) image[i] = 8'h00;
		$readmemh(hex, image);
		for (int i = 0; i < MEM_BYTES; i += 4) begin   // the memories hold one word per row
			InstructionMemory.instr_RAM[i/4] = {image[i+3], image[i+2], image[i+1], image[i]};
			MainMemory.data_RAM[i/4] = {image[i+3], image[i+2], image[i+1], image[i]};
		end
		repeat (4) @(negedge clk);
		reset = 1'b0;                          // never change reset on a posedge
	end

	// ---- What is in EX and ID this cycle ----
	logic [6:0]  ex_op, id_op;
	logic [31:0] ex_pc;
	logic [4:0]  ex_rd, id_rs1, id_rs2;
	logic        stall, flush, ex_real, rs2_in_ex, load_use;

	assign ex_op   = core_proc.fwd_instr_opcode;             // not usable to spot bubbles: a killed fetch decodes as 0
	assign ex_pc   = core_proc.id_instr_pc_addr_pt;
	assign ex_rd   = core_proc.id_write_addr_reg_op;
	assign id_op   = core_proc.InstructionDecode_Module.valid_instr_to_decode[6:0];
	assign id_rs1  = core_proc.InstructionDecode_Module.regfile_read_addr_a_id;
	assign id_rs2  = core_proc.InstructionDecode_Module.regfile_read_addr_b_id;
	assign stall   = core_proc.stall === 1'b1;
	assign flush   = core_proc.flush_en === 1'b1;

	// Only used to name the stall; the core alone decides whether to stall.
	assign rs2_in_ex = (id_op == OPCODE_OP) || (id_op == OPCODE_BRANCH);
	assign load_use  = (ex_op == OPCODE_LOAD) && (ex_rd != 0)
	                   && ((id_rs1 == ex_rd) || (rs2_in_ex && (id_rs2 == ex_rd)));

	// Follow the fetch's valid bit into EX. Kept separate from the tags below, so
	// a bubble that no tag accounts for shows up as "unexplained".
	always @(posedge clk)
		ex_real <= !reset && !flush && !stall && (core_proc.instr_mem_valid === 1'b1);

	// ---- Tags that travel with the bubbles ----
	cause_t id_tag = NONE, ex_tag = NONE;

	always @(posedge clk) begin
		if (reset) begin
			id_tag <= NONE;
			ex_tag <= NONE;
		end
		else if (flush) begin                  // kills ID and IF: two bubbles
			id_tag <= (ex_op == OPCODE_BRANCH) ? BRANCH : JUMP;
			ex_tag <= (ex_op == OPCODE_BRANCH) ? BRANCH : JUMP;
		end
		else if (stall)                        // ID holds, one bubble enters EX
			ex_tag <= load_use ? LOAD_USE : WRITE_BACK;
		else begin
			ex_tag <= id_tag;
			id_tag <= NONE;
		end
	end

	// ---- Counters ----
	logic running = 0;
	integer total = 0, cycles = 0, instrs = 0, unexplained = 0;
	integer n_load_use = 0, n_write_back = 0, n_branch = 0, n_jump = 0;
	integer branches = 0, taken = 0, jumps = 0;
	integer wrong = 0, jwrong = 0;         // guesses the core had to flush for

	always @(posedge clk) if (!reset) begin
		total = total + 1;
		if (ex_real && ex_pc === start_pc) running = 1;

		if (running && ex_real && ex_pc === stop_pc) begin
			repeat (6) @(negedge clk);          // let the last instructions write back
			$display("RESULT a0=%0d cycles=%0d instrs=%0d loaduse=%0d writeback=%0d branch=%0d jump=%0d unexplained=%0d branches=%0d taken=%0d wrong=%0d jumps=%0d jwrong=%0d",
			         core_proc.InstructionDecode_Module.register_file.RF[10].RF.data_op,
			         cycles, instrs, n_load_use, n_write_back, n_branch, n_jump,
			         unexplained, branches, taken, wrong, jumps, jwrong);
			$finish;
		end
		else if (total >= MAX_CYCLES) begin
			$display("TIMEOUT pc=0x%08h", core_proc.InstructionFetch_Module.pc_addr);
			$finish;
		end
		else if (running) begin
			cycles = cycles + 1;
			if (ex_real) begin
				instrs = instrs + 1;
				if (ex_op == OPCODE_BRANCH) begin
					branches = branches + 1;
					if (core_proc.update_taken === 1'b1) taken = taken + 1;
					if (flush) wrong = wrong + 1;
				end
				if (ex_op == OPCODE_JAL || ex_op == OPCODE_JALR) begin
					jumps = jumps + 1;
					if (flush) jwrong = jwrong + 1;
				end
			end
			else case (ex_tag)
				LOAD_USE:   n_load_use   = n_load_use + 1;
				WRITE_BACK: n_write_back = n_write_back + 1;
				BRANCH:     n_branch     = n_branch + 1;
				JUMP:       n_jump       = n_jump + 1;
				default:    unexplained  = unexplained + 1;
			endcase
		end
	end
endmodule
