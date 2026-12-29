//***********************************************************
//  Module:     riscv_tb
//  Functionality:
//      Runs one official riscv-tests program on the core.
//      Usage: vvp riscv_tb +hex=<byte image> [+vcd]
//
//      The program reports by storing to TOHOST: 1 = pass,
//      (n << 1) | 1 = test case n failed. A program that never
//      reports is a TIMEOUT, never a pass.
//***********************************************************
`timescale 1ns / 1ns

module riscv_tb;
	import CORE_PKG::*;

	// Must cover link.ld's limit, and be a multiple of 4.
	localparam MEM_BYTES  = 8192;
	localparam TOHOST     = 32'h10000;       // must match riscv_test.h
	localparam MAX_CYCLES = 20000;

	logic clk = 1;
	logic reset = 1;
	logic mem_enable = 1;
	string hex;
	integer cycles = 0;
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
		if (!$value$plusargs("hex=%s", hex)) begin
			$display("ERROR no +hex=<file>");
			$finish;
		end
		if ($test$plusargs("vcd")) begin
			$dumpfile("riscv_tb.vcd");
			$dumpvars(0, riscv_tb);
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

	// Watch the data memory's write port: this is what the core really stores.
	always @(posedge clk) if (!reset) begin
		cycles <= cycles + 1;
		if (dmem_req === 1'b1
		    && dmem_operator == SW
		    && dmem_addr === TOHOST) begin
			if (dmem_wdata === 32'd1)
				$display("PASS cycles=%0d", cycles);
			else
				$display("FAIL case=%0d tohost=0x%08h cycles=%0d",
				         dmem_wdata >> 1, dmem_wdata, cycles);
			$finish;
		end
		else if (cycles >= MAX_CYCLES) begin
			$display("TIMEOUT case=%0d pc=0x%08h",
			         core_proc.InstructionDecode_Module.register_file.RF[3].RF.data_op,
			         core_proc.InstructionFetch_Module.pc_addr);
			$finish;
		end
	end
endmodule
