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

	// Must cover link.ld's limit. Icarus compile time grows with the square of
	// this (DRAM's always @(*) read is sensitive to every byte): 8 KB takes about
	// 5 s, 16 KB over 20 s, and 64 KB did not finish in 2 min.
	localparam MEM_BYTES  = 8192;
	localparam TOHOST     = 32'h10000;       // must match riscv_test.h
	localparam MAX_CYCLES = 20000;

	logic clk = 1;
	logic reset = 1;
	logic mem_enable = 1;
	string hex;
	integer cycles = 0;
	logic [7:0] image [0:MEM_BYTES-1];

	defparam core_proc.InstructionFetch_Module.InstructionMemory.PARAM_MEM_length = MEM_BYTES;
	defparam core_proc.MainMemory.PARAM_MEM_length = MEM_BYTES;

	Core core_proc(
		.clock(clk),
		.reset(reset),
		.mem_en(mem_enable)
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
		for (int i = 0; i < MEM_BYTES; i++) begin
			core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[i] = image[i];
			core_proc.MainMemory.data_RAM[i] = image[i];
		end
		repeat (4) @(negedge clk);
		reset = 1'b0;                          // never change reset on a posedge
	end

	// Watch the data memory's write port: this is what the core really stores.
	always @(posedge clk) if (!reset) begin
		cycles <= cycles + 1;
		if (core_proc.MainMemory.data_req_ip === 1'b1
		    && core_proc.MainMemory.lsu_operator == SW
		    && core_proc.MainMemory.data_addr_ip === TOHOST) begin
			if (core_proc.MainMemory.wdata_ip === 32'd1)
				$display("PASS cycles=%0d", cycles);
			else
				$display("FAIL case=%0d tohost=0x%08h cycles=%0d",
				         core_proc.MainMemory.wdata_ip >> 1, core_proc.MainMemory.wdata_ip, cycles);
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
