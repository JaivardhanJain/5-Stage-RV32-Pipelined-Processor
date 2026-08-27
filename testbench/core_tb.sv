//***********************************************************
// ECE 3058 Architecture Concurrency and Energy in Computation
//
// RISCV Processor System Verilog Behavioral Model
//
// School of Electrical & Computer Engineering
// Georgia Institute of Technology
// Atlanta, GA 30332
//
//  Engineer:   Zou, Ivan
//  Module:     core_tb
//  Functionality:
//      This is the testbed for the 5 Stage Pipeline RISCV processor
//
//      TEST: R-type ALU coverage (Tier 1 + Tier 2 extension)
//            AND / OR / XOR / SLL / SRL / SRA / SLT / SLTU
//
//***********************************************************
`timescale 1ns / 1ns

module Core_tb;

// Clock and Reset signals to simulate as input into core
	logic clk = 1;
	logic mem_enable;
	logic reset;

	// local variables to display for testbench
	logic[6:0] cycle_count;

	integer errors;

	// Helper: check a register against an expected value
	task check_reg(input [4:0] idx, input [31:0] actual, input [31:0] expected,
	               input string name);
		begin
			if (actual === expected)
				$display("  PASS  x%0d  %-5s = 0x%08h", idx, name, actual);
			else begin
				$display("  FAIL  x%0d  %-5s = 0x%08h  (expected 0x%08h)",
				         idx, name, actual, expected);
				errors = errors + 1;
			end
		end
	endtask

	integer i;
	initial
	begin
		cycle_count = 0;
		errors = 0;

		// do the simulation
		$dumpfile("Core_Simulation.vcd");

		// dump all the signals into the vcd waveforem file
		$dumpvars(0, Core_tb);

		reset = 1'b1;
		mem_enable = 1'b1;

		// Set the Test instructions and preset MEM and Regfile here if desired

		// Start Testbench Test Instructions. First instruction should always be a NOP
		// Instruction words are stored big-endian: byte[n]=instr[31:24] ... byte[n+3]=instr[7:0]

		#1

		// NOP @0
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[0]  = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[1]  = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[2]  = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[3]  = 8'h00;

		// ---- Build operand values with ADDI (already-working instruction) ----

		// addi x1, x0, -16   @4   (0xFF000093)  -> x1 = 0xFFFFFFF0 (negative)
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[4]  = 8'hFF;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[5]  = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[6]  = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[7]  = 8'h93;

		// addi x2, x0, 2     @8   (0x00200113)  -> x2 = 2 (shift amount)
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[8]  = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[9]  = 8'h20;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[10] = 8'h01;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[11] = 8'h13;

		// addi x3, x0, 12    @12  (0x00C00193)  -> x3 = 0xC
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[12] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[13] = 8'hC0;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[14] = 8'h01;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[15] = 8'h93;

		// addi x4, x0, 10    @16  (0x00A00213)  -> x4 = 0xA
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[16] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[17] = 8'hA0;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[18] = 8'h02;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[19] = 8'h13;

		// ---- Tier 1: AND / OR / XOR / SLTU ----

		// and  x5, x3, x4    @20  (0x0041F2B3)  -> 0xC & 0xA = 0x8
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[20] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[21] = 8'h41;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[22] = 8'hF2;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[23] = 8'hB3;

		// or   x6, x3, x4    @24  (0x0041E333)  -> 0xC | 0xA = 0xE
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[24] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[25] = 8'h41;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[26] = 8'hE3;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[27] = 8'h33;

		// xor  x7, x3, x4    @28  (0x0041C3B3)  -> 0xC ^ 0xA = 0x6
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[28] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[29] = 8'h41;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[30] = 8'hC3;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[31] = 8'hB3;

		// ---- Tier 2: SLL / SRL / SRA ----

		// sll  x8, x3, x2    @32  (0x00219433)  -> 0xC << 2 = 0x30
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[32] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[33] = 8'h21;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[34] = 8'h94;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[35] = 8'h33;

		// srl  x9, x1, x2    @36  (0x0020D4B3)  -> 0xFFFFFFF0 >> 2 = 0x3FFFFFFC
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[36] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[37] = 8'h20;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[38] = 8'hD4;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[39] = 8'hB3;

		// sra  x10, x1, x2   @40  (0x4020D533) -> 0xFFFFFFF0 >>> 2 = 0xFFFFFFFC
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[40] = 8'h40;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[41] = 8'h20;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[42] = 8'hD5;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[43] = 8'h33;

		// ---- Signed vs unsigned compare ----

		// slt  x11, x1, x3   @44  (0x0030A5B3) -> (-16 < 12) signed   = 1
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[44] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[45] = 8'h30;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[46] = 8'hA5;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[47] = 8'hB3;

		// sltu x12, x1, x3   @48  (0x0030B633) -> (0xFFFFFFF0 < 0xC) unsigned = 0
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[48] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[49] = 8'h30;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[50] = 8'hB6;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[51] = 8'h33;

		// ================= I-TYPE ALU (Tier 3) =================
		// Reuses x1 = 0xFFFFFFF0 (-16) and x3 = 0xC set up above.

		// slti  x13, x1, 12   @52  (0x00C0A693) -> (-16 < 12) signed = 1
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[52] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[53] = 8'hC0;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[54] = 8'hA6;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[55] = 8'h93;

		// sltiu x14, x1, 12   @56  (0x00C0B713) -> (0xFFFFFFF0 < 0xC) unsigned = 0
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[56] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[57] = 8'hC0;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[58] = 8'hB7;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[59] = 8'h13;

		// xori  x15, x3, 10   @60  (0x00A1C793) -> 0xC ^ 0xA = 0x6
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[60] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[61] = 8'hA1;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[62] = 8'hC7;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[63] = 8'h93;

		// ori   x16, x3, 10   @64  (0x00A1E813) -> 0xC | 0xA = 0xE
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[64] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[65] = 8'hA1;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[66] = 8'hE8;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[67] = 8'h13;

		// andi  x17, x3, 10   @68  (0x00A1F893) -> 0xC & 0xA = 0x8
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[68] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[69] = 8'hA1;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[70] = 8'hF8;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[71] = 8'h93;

		// slli  x18, x3, 2    @72  (0x00219913) -> 0xC << 2 = 0x30
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[72] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[73] = 8'h21;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[74] = 8'h99;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[75] = 8'h13;

		// srli  x19, x1, 2    @76  (0x0020D993) -> 0xFFFFFFF0 >> 2  = 0x3FFFFFFC
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[76] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[77] = 8'h20;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[78] = 8'hD9;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[79] = 8'h93;

		// srai  x20, x1, 2    @80  (0x4020DA13) -> 0xFFFFFFF0 >>> 2 = 0xFFFFFFFC
		//   differs from srli ONLY in instruction bit 30
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[80] = 8'h40;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[81] = 8'h20;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[82] = 8'hDA;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[83] = 8'h13;

		// addi  x21, x0, -16  @84  (0xFF000A93) -> 0xFFFFFFF0
		//   REGRESSION GUARD: this immediate has bit 30 SET. If the OPIMM case key
		//   were widened to include bit 30, this would decode to ALU_NOP and fail.
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[84] = 8'hFF;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[85] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[86] = 8'h0A;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[87] = 8'h93;

		// ================= U-TYPE (Tier 4) =================
		// AUIPC computes rd = PC + (imm << 12), using the PC of the AUIPC itself.

		// auipc x22, 0x2      @88  (0x00002B17) -> 0x58 + 0x2000 = 0x2058
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[88] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[89] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[90] = 8'h2B;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[91] = 8'h17;

		// auipc x23, 0x2      @92  (0x00002B97) -> 0x5C + 0x2000 = 0x205C
		//   SAME immediate as above at a DIFFERENT PC. If the results are equal,
		//   the PC is being ignored and AUIPC is behaving like LUI.
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[92] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[93] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[94] = 8'h2B;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[95] = 8'h97;

		// auipc x24, 0xFFFFF  @96  (0xFFFFFC17) -> 0x60 + 0xFFFFF000 = 0xFFFFF060
		//   Top immediate bit set: checks placement at [31:12] and that the low
		//   12 bits are genuinely zeroed (no stray sign-extension).
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[96] = 8'hFF;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[97] = 8'hFF;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[98] = 8'hFC;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[99] = 8'h17;

		// lui  x25, 0xABCDE  @100 (0xABCDECB7) -> 0xABCDE000
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[100] = 8'hAB;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[101] = 8'hCD;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[102] = 8'hEC;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[103] = 8'hB7;

		// lui  x26, 0xFFFFF  @104 (0xFFFFFD37) -> 0xFFFFF000
		//   Top immediate bit set: no sign-extension weirdness, low 12 bits zeroed.
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[104] = 8'hFF;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[105] = 8'hFF;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[106] = 8'hFD;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[107] = 8'h37;

		// lui  x27, 0x1      @108 (0x00001DB7) -> 0x00001000
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[108] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[109] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[110] = 8'h1D;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[111] = 8'hB7;

		// add  x28, x27, x0  @112 (0x000D8E33) -> 0x00001000
		//   FORWARDING TEST: consumes x27 in the very next instruction, so the
		//   value must arrive by EX/MEM bypass rather than from the register file.
		//   This is the case that fails if LUI's result never enters the ALU path.
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[112] = 8'h00;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[113] = 8'h0D;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[114] = 8'h8E;
		core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[115] = 8'h33;

		// ---- NOPs to drain the pipeline ----
		for (i = 116; i < 160; i = i + 1)
			core_proc.InstructionFetch_Module.InstructionMemory.instr_RAM[i] = 8'h00;

		#6 reset = 1'b0;

		#120;

		// ------------------- RESULT CHECK -------------------
		$display("");
		$display("=========== R-TYPE ALU TEST RESULTS ===========");
		check_reg( 1, core_proc.InstructionDecode_Module.register_file.RF[1].RF.data_op,  32'hFFFFFFF0, "setup");
		check_reg( 2, core_proc.InstructionDecode_Module.register_file.RF[2].RF.data_op,  32'h00000002, "setup");
		check_reg( 3, core_proc.InstructionDecode_Module.register_file.RF[3].RF.data_op,  32'h0000000C, "setup");
		check_reg( 4, core_proc.InstructionDecode_Module.register_file.RF[4].RF.data_op,  32'h0000000A, "setup");
		$display("  ---");
		check_reg( 5, core_proc.InstructionDecode_Module.register_file.RF[5].RF.data_op,  32'h00000008, "AND");
		check_reg( 6, core_proc.InstructionDecode_Module.register_file.RF[6].RF.data_op,  32'h0000000E, "OR");
		check_reg( 7, core_proc.InstructionDecode_Module.register_file.RF[7].RF.data_op,  32'h00000006, "XOR");
		check_reg( 8, core_proc.InstructionDecode_Module.register_file.RF[8].RF.data_op,  32'h00000030, "SLL");
		check_reg( 9, core_proc.InstructionDecode_Module.register_file.RF[9].RF.data_op,  32'h3FFFFFFC, "SRL");
		check_reg(10, core_proc.InstructionDecode_Module.register_file.RF[10].RF.data_op, 32'hFFFFFFFC, "SRA");
		check_reg(11, core_proc.InstructionDecode_Module.register_file.RF[11].RF.data_op, 32'h00000001, "SLT");
		check_reg(12, core_proc.InstructionDecode_Module.register_file.RF[12].RF.data_op, 32'h00000000, "SLTU");
		$display("  --- I-type ---");
		check_reg(13, core_proc.InstructionDecode_Module.register_file.RF[13].RF.data_op, 32'h00000001, "SLTI");
		check_reg(14, core_proc.InstructionDecode_Module.register_file.RF[14].RF.data_op, 32'h00000000, "SLTIU");
		check_reg(15, core_proc.InstructionDecode_Module.register_file.RF[15].RF.data_op, 32'h00000006, "XORI");
		check_reg(16, core_proc.InstructionDecode_Module.register_file.RF[16].RF.data_op, 32'h0000000E, "ORI");
		check_reg(17, core_proc.InstructionDecode_Module.register_file.RF[17].RF.data_op, 32'h00000008, "ANDI");
		check_reg(18, core_proc.InstructionDecode_Module.register_file.RF[18].RF.data_op, 32'h00000030, "SLLI");
		check_reg(19, core_proc.InstructionDecode_Module.register_file.RF[19].RF.data_op, 32'h3FFFFFFC, "SRLI");
		check_reg(20, core_proc.InstructionDecode_Module.register_file.RF[20].RF.data_op, 32'hFFFFFFFC, "SRAI");
		check_reg(21, core_proc.InstructionDecode_Module.register_file.RF[21].RF.data_op, 32'hFFFFFFF0, "ADDI-");
		$display("  --- U-type ---");
		check_reg(22, core_proc.InstructionDecode_Module.register_file.RF[22].RF.data_op, 32'h00002058, "AUIPC");
		check_reg(23, core_proc.InstructionDecode_Module.register_file.RF[23].RF.data_op, 32'h0000205C, "AUIPC");
		check_reg(24, core_proc.InstructionDecode_Module.register_file.RF[24].RF.data_op, 32'hFFFFF060, "AUIPC");
		$display("  --- LUI ---");
		check_reg(25, core_proc.InstructionDecode_Module.register_file.RF[25].RF.data_op, 32'hABCDE000, "LUI");
		check_reg(26, core_proc.InstructionDecode_Module.register_file.RF[26].RF.data_op, 32'hFFFFF000, "LUI");
		check_reg(27, core_proc.InstructionDecode_Module.register_file.RF[27].RF.data_op, 32'h00001000, "LUI");
		check_reg(28, core_proc.InstructionDecode_Module.register_file.RF[28].RF.data_op, 32'h00001000, "LUIfw");
		$display("===============================================");
		if (errors == 0)
			$display("ALL TESTS PASSED");
		else
			$display("%0d TEST(S) FAILED", errors);
		$display("");

		$finish;
	end

	always
		#1 clk <= clk + 1;

	always @(posedge clk) begin
		if (~reset)
			cycle_count <= cycle_count + 1;
	end

	Core core_proc(
		// Inputs
		.clock(clk),
		.reset(reset),
		.mem_en(mem_enable)
	);

endmodule
