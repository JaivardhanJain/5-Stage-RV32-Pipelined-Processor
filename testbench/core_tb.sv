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

	// Helper: place one 32-bit instruction word at a byte address.
	// The memories hold one word per row, so the row is addr / 4. LITTLE-ENDIAN: the byte at
	// `addr` is word[7:0], and the one at addr+3 is word[31:24].
	task write_instr(input int unsigned addr, input logic [31:0] word);
		begin
			InstructionMemory.instr_RAM[addr >> 2] = word;
		end
	endtask

	// Helper: place one 32-bit data word in data memory, the same way.
	task write_data(input int unsigned addr, input logic [31:0] word);
		begin
			MainMemory.data_RAM[addr >> 2] = word;
		end
	endtask

	// ================= Phase 6 helpers (branches) =================
	// Phases 1-5 share one long program. Instruction memory is nearly full, and
	// their checks need disjoint registers because the # delays do not gate
	// execution. Phase 6 instead holds the core in reset, loads a small program,
	// runs it and checks it -- once per case -- so every case starts clean.
	localparam NOP = 32'h00000013;             // addi x0, x0, 0
	localparam [2:0] BEQ = 3'b000, BNE  = 3'b001, BLT  = 3'b100,
	                 BGE = 3'b101, BLTU = 3'b110, BGEU = 3'b111;

	// Register file as an array, so checks can index it (x0 is not needed).
	logic [31:0] R [31:0];
	genvar gi;
	generate
		for (gi = 1; gi < 32; gi = gi + 1) begin : reg_probe
			assign R[gi] = core_proc.InstructionDecode_Module.register_file.RF[gi].RF.data_op;
		end
	endgenerate

	function [31:0] enc_addi(input [4:0] rd, input [4:0] rs1, input [11:0] imm);
		enc_addi = {imm, rs1, 3'b000, rd, 7'h13};
	endfunction
	function [31:0] enc_lw(input [4:0] rd, input [4:0] rs1, input [11:0] imm);
		enc_lw = {imm, rs1, 3'b010, rd, 7'h03};
	endfunction
	function [31:0] enc_add(input [4:0] rd, input [4:0] rs1, input [4:0] rs2);
		enc_add = {7'b0, rs2, rs1, 3'b000, rd, 7'h33};
	endfunction
	function [31:0] enc_branch(input [2:0] f3, input [4:0] rs1, input [4:0] rs2, input [12:0] offset);
		enc_branch = {offset[12], offset[10:5], rs2, rs1, f3, offset[4:1], offset[11], 7'h63};
	endfunction

	task check_val(input string name, input [31:0] actual, input [31:0] expected);
		begin
			if (actual === expected)
				$display("  PASS  %s = 0x%08h", name, actual);
			else begin
				$display("  FAIL  %s = 0x%08h  (expected 0x%08h)", name, actual, expected);
				errors = errors + 1;
			end
		end
	endtask

	// Hold reset (which also clears the register file) and blank the program.
	task begin_program;
		integer a;
		begin
			@(negedge clk) reset = 1'b1;       // never change reset on a posedge
			for (a = 0; a < 1024; a = a + 4) write_instr(a, NOP);
		end
	endtask

	task run_program(input int cycles);
		begin
			repeat (4) @(negedge clk);
			reset = 1'b0;
			repeat (cycles) @(negedge clk);
		end
	endtask

	// A branch at `addr` that skips two poison instructions when taken.
	// Each slot writes its own register, giving a signature {x12,x11,x10}:
	//    taken     = 4   (only the target ran; both poisons were flushed)
	//    not taken = 7   (everything ran)
	task place_branch(input int addr, input [2:0] f3, input [4:0] rs1, input [4:0] rs2);
		begin
			write_instr(addr,      enc_branch(f3, rs1, rs2, 13'd12));
			write_instr(addr + 4,  enc_addi(10, 0, 1));   // poison if taken
			write_instr(addr + 8,  enc_addi(11, 0, 2));   // poison if taken
			write_instr(addr + 12, enc_addi(12, 0, 4));   // branch target
		end
	endtask

	task check_branch(input string name, input logic taken);
		check_val({name, taken ? " taken    " : " not-taken"}, R[10] | R[11] | R[12], taken ? 32'd4 : 32'd7);
	endtask

	// Compare a against b with no hazards nearby.
	task branch_case(input [2:0] f3, input [11:0] a, input [11:0] b, input logic taken, input string name);
		begin
			begin_program;
			write_instr(4, enc_addi(1, 0, a));
			write_instr(8, enc_addi(2, 0, b));
			place_branch(32, f3, 1, 2);
			run_program(22);
			check_branch(name, taken);
		end
	endtask

	// x5 is produced `distance` instructions before BEQ uses it. Fresh x5 = 7 and
	// stale x5 = 0, so comparing with x3 (7) or x0 (0) exposes a stale read as
	// a missed branch or a spurious one.
	task branch_hazard(input logic from_load, input int distance, input logic on_rs2, input logic taken);
		logic [4:0] other;
		string name;
		begin
			begin_program;
			write_data(32'h200, 32'd7);
			other = taken ? 5'd3 : 5'd0;
			write_instr(4,  enc_addi(3, 0, 7));
			write_instr(32, from_load ? enc_lw(5, 0, 12'h200) : enc_addi(5, 0, 7));
			if (on_rs2) place_branch(32 + 4*distance, BEQ, other, 5);
			else        place_branch(32 + 4*distance, BEQ, 5, other);
			run_program(28);
			$sformat(name, "%s d%0d %s", from_load ? "lw  " : "addi", distance, on_rs2 ? "rs2" : "rs1");
			check_branch(name, taken);
		end
	endtask

	// x5 (a load's base address) is produced `distance` instructions earlier.
	// A stale base reads 0x000; using the first load's address reads 0x204.
	task load_base_hazard(input logic from_load, input int distance);
		string name;
		begin
			begin_program;
			write_data(32'h000, 32'h0000DEAD);
			write_data(32'h204, 32'h00000208);
			write_data(32'h208, 32'h0000600D);
			write_instr(32, from_load ? enc_lw(5, 0, 12'h204) : enc_addi(5, 0, 12'h208));
			write_instr(32 + 4*distance, enc_lw(6, 5, 0));
			run_program(26);
			$sformat(name, "%s d%0d base", from_load ? "lw  " : "addi", distance);
			check_val(name, R[6], 32'h0000600D);
		end
	endtask

	// ================== Phase 7 helpers (JALR) ===================
	function [31:0] enc_jalr(input [4:0] rd, input [4:0] rs1, input [11:0] imm);
		enc_jalr = {imm, rs1, 3'b000, rd, 7'h67};
	endfunction
	function [31:0] enc_jal(input [4:0] rd, input [20:0] offset);
		enc_jal = {offset[20], offset[10:1], offset[11], offset[19:12], rd, 7'h6F};
	endfunction

	// `jalr x1, imm(rs1)` at `addr`, expected to land on 96. Same signature idea
	// as place_branch: 12 means both target instructions ran and no poison did.
	task place_jalr(input int addr, input [4:0] rs1, input [11:0] imm);
		begin
			write_instr(addr,     enc_jalr(1, rs1, imm));
			write_instr(addr + 4, enc_addi(10, 0, 1));    // poison
			write_instr(addr + 8, enc_addi(11, 0, 2));    // poison
			write_instr(96,       enc_addi(12, 0, 4));    // target
			write_instr(100,      enc_addi(13, 0, 8));
		end
	endtask

	task check_jalr(input string name, input int addr);
		begin
			check_val({name, " path"}, R[10] | R[11] | R[12] | R[13], 32'd12);
			check_val({name, " link"}, R[1], addr + 4);
		end
	endtask

	// Target computation with no hazards nearby.
	task jalr_case(input [11:0] base, input [11:0] imm, input string name);
		begin
			begin_program;
			write_instr(4, enc_addi(5, 0, base));
			place_jalr(40, 5, imm);
			run_program(35);
			check_jalr(name, 40);
		end
	endtask

	// rs1 is produced `distance` instructions before the JALR. With same_reg the
	// jump is `jalr x1, 0(x1)`: it must use the old x1 and then overwrite it.
	task jalr_hazard(input logic from_load, input int distance, input logic same_reg);
		logic [4:0] r;
		string name;
		begin
			begin_program;
			write_data(32'h200, 32'd96);
			r = same_reg ? 5'd1 : 5'd5;
			write_instr(40, from_load ? enc_lw(r, 0, 12'h200) : enc_addi(r, 0, 96));
			place_jalr(40 + 4*distance, r, 0);
			run_program(35);
			$sformat(name, "%s d%0d %s", from_load ? "lw  " : "addi", distance, same_reg ? "rd=rs1 " : "rd!=rs1");
			check_jalr(name, 40 + 4*distance);
		end
	endtask

	// ============ Phase 8 helpers (branch prediction) ============
	// A wrong guess is repaired by EX, so a broken predictor can still give right
	// answers and only run slower. Each case therefore checks the results AND how
	// many times the core flushed, which is how many guesses were wrong.
	integer flushes;
	always @(posedge clk) begin
		if (reset) flushes <= 0;
		else if (core_proc.flush_en === 1'b1) flushes <= flushes + 1;
	end

	task check_flushes(input string name, input int expected);
		check_val({name, " flushes"}, flushes, expected);
	endtask

	// A 10-pass loop at `addr`. Guesses: wrong on pass 1 (never seen), right on
	// passes 2-9, wrong on the exit. x3 and x4 are the two instructions after it,
	// so each must run exactly once: that checks the return to PC + 4.
	task place_loop(input int addr);
		begin
			write_instr(4,         enc_addi(1, 0, 10));
			write_instr(addr,      enc_addi(2, 2, 3));
			write_instr(addr + 4,  enc_addi(1, 1, -12'sd1));
			write_instr(addr + 8,  enc_branch(BNE, 1, 0, -13'sd8));
			write_instr(addr + 12, enc_addi(3, 3, 1));
			write_instr(addr + 16, enc_addi(4, 4, 1));
		end
	endtask

	task check_loop(input string name);
		begin
			check_val({name, " sum    "}, R[2], 32'd30);
			check_val({name, " exit   "}, {R[3][15:0], R[4][15:0]}, 32'h00010001);
			check_flushes(name, 2);
		end
	endtask

	// ============ Phase 9 helpers (multiply and divide) ===========
	localparam [2:0] MUL = 3'b000, MULH = 3'b001, MULHSU = 3'b010, MULHU = 3'b011,
	                 DIV = 3'b100, DIVU = 3'b101, REM    = 3'b110, REMU  = 3'b111;

	function [31:0] enc_m(input [2:0] f3, input [4:0] rd, input [4:0] rs1, input [4:0] rs2);
		enc_m = {7'b0000001, rs2, rs1, f3, rd, 7'h33};
	endfunction
	function [31:0] enc_sw(input [4:0] rs2, input [4:0] rs1, input [11:0] imm);
		enc_sw = {imm[11:5], rs2, rs1, 3'b010, imm[4:0], 7'h23};
	endfunction

	// Cycles the pipeline was held for a divide. 33 each: 34 in EX, less the one
	// that every instruction needs.
	integer div_cycles;
	always @(posedge clk) begin
		if (reset) div_cycles <= 0;
		else if (core_proc.div_busy === 1'b1) div_cycles <= div_cycles + 1;
	end

	// Writes to x3. An unfinished divide that wrote its register early would be
	// overwritten by the right answer, so only counting the writes shows it.
	integer x3_writes;
	always @(posedge clk) begin
		if (reset) x3_writes <= 0;
		else if (core_proc.writeback_data_valid === 1'b1 && core_proc.lsu_write_addr_reg_op == 5'd3)
			x3_writes <= x3_writes + 1;
	end

	// All eight instructions on one pair of operands. `expected` lists the results
	// in funct3 order, MUL first.
	task m_values(input [31:0] a, input [31:0] b, input [0:7][31:0] expected, input string name);
		string op [0:7];
		integer k;
		begin
			op[0] = "MUL   "; op[1] = "MULH  "; op[2] = "MULHSU"; op[3] = "MULHU ";
			op[4] = "DIV   "; op[5] = "DIVU  "; op[6] = "REM   "; op[7] = "REMU  ";
			begin_program;
			write_data(32'h200, a);
			write_data(32'h204, b);
			write_instr(4, enc_lw(1, 0, 12'h200));
			write_instr(8, enc_lw(2, 0, 12'h204));
			for (k = 0; k < 8; k = k + 1) write_instr(32 + 4*k, enc_m(k[2:0], 5'd10 + k[4:0], 1, 2));
			run_program(170);
			for (k = 0; k < 8; k = k + 1) check_val({name, op[k]}, R[10 + k], expected[k]);
		end
	endtask

	// 100 / 7, with one operand produced `distance` instructions earlier. The
	// divide outlives its producer, so it must keep the forwarded value.
	task div_operand(input logic from_load, input int distance, input logic on_rs2);
		string name;
		logic [31:0] value;
		begin
			begin_program;
			value = on_rs2 ? 32'd7 : 32'd100;
			write_data(32'h200, value);
			write_instr(4,  enc_addi(5, 0, 3));                         // stale value
			write_instr(8,  enc_addi(6, 0, on_rs2 ? 12'd100 : 12'd7));  // the other operand
			write_instr(32, from_load ? enc_lw(5, 0, 12'h200) : enc_addi(5, 0, value[11:0]));
			write_instr(32 + 4*distance, on_rs2 ? enc_m(DIV, 7, 6, 5) : enc_m(DIV, 7, 5, 6));
			write_instr(36 + 4*distance, enc_addi(8, 8, 1));            // must run exactly once
			run_program(60);
			$sformat(name, "%s d%0d %s", from_load ? "lw  " : "addi", distance, on_rs2 ? "rs2" : "rs1");
			check_val(name, {R[7][15:0], R[8][15:0]}, {16'd14, 16'd1});
		end
	endtask

	// ================= Phase 10 helpers (block RAM) =================
	// One store of 0x11223344 over 0xAABBCCDD, `offset` bytes into the word.
	task store_case(input [2:0] f3, input int offset, input [31:0] expected, input string name);
		begin
			begin_program;
			write_data(32'h200, 32'hAABBCCDD);
			write_data(32'h204, 32'h11223344);
			write_instr(0,  enc_lw(1, 0, 12'h204));
			write_instr(32, enc_sw(1, 0, 12'h200 + offset[11:0]) & ~32'h7000 | {17'b0, f3, 12'b0});
			write_instr(36, enc_lw(2, 0, 12'h200));               // reads the row on the very next cycle
			run_program(20);
			check_val({name, " at +", "0" + offset[7:0], "          "}, R[2], expected);
		end
	endtask

	// One load from 0x83828180, `offset` bytes into the word. x2 starts non-zero, so
	// a load that writes nothing is caught too.
	task load_case(input [2:0] f3, input int offset, input [31:0] expected, input string name);
		begin
			begin_program;
			write_data(32'h200, 32'h83828180);
			write_instr(0,  enc_addi(2, 0, 12'h555));
			write_instr(32, enc_lw(2, 0, 12'h200 + offset[11:0]) & ~32'h7000 | {17'b0, f3, 12'b0});
			run_program(20);
			check_val({name, " at +", "0" + offset[7:0], "         "}, R[2], expected);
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

		// Start Testbench Test Instructions.
		// Instruction words are written LITTLE-ENDIAN by write_instr (see task above).

		#1

		// ---- Data memory preload (Tier 5) ----
		// One word at 0x40. Byte 3 is 0x80 and byte 2 is 0x7F, so the signed and
		// unsigned forms of the same load MUST disagree -- that is the discriminator.
		//   data_RAM[0x40]=0x12  [0x41]=0x34  [0x42]=0x7F  [0x43]=0x80  (little-endian)
		write_data(32'h40, 32'h807F3412);
		// A second known word, used only by the misaligned-store test below.
		write_data(32'h90, 32'hAABBCCDD);
		// Phase-5 sources: two data words and one word holding an ADDRESS (0x124),
		// so that a load can produce a store's base register.
		write_data(32'h130, 32'h0F1E2D3C);
		write_data(32'h134, 32'h5A6B7C8D);
		write_data(32'h138, 32'h00000124);

		write_instr(  0, 32'h00000000); // nop

		// ---- Build operand values with ADDI (already-working instruction) ----
		write_instr(  4, 32'hFF000093); // addi  x1, x0, -16   -> 0xFFFFFFF0 (negative)
		write_instr(  8, 32'h00200113); // addi  x2, x0, 2     -> shift amount
		write_instr( 12, 32'h00C00193); // addi  x3, x0, 12    -> 0xC
		write_instr( 16, 32'h00A00213); // addi  x4, x0, 10    -> 0xA

		// ---- Tier 1: AND / OR / XOR / SLTU ----
		write_instr( 20, 32'h0041F2B3); // and   x5, x3, x4    -> 0xC & 0xA = 0x8
		write_instr( 24, 32'h0041E333); // or    x6, x3, x4    -> 0xC | 0xA = 0xE
		write_instr( 28, 32'h0041C3B3); // xor   x7, x3, x4    -> 0xC ^ 0xA = 0x6

		// ---- Tier 2: SLL / SRL / SRA ----
		write_instr( 32, 32'h00219433); // sll   x8, x3, x2    -> 0xC << 2 = 0x30
		write_instr( 36, 32'h0020D4B3); // srl   x9, x1, x2    -> zero-filled  0x3FFFFFFC
		write_instr( 40, 32'h4020D533); // sra   x10, x1, x2   -> sign-filled  0xFFFFFFFC

		// ---- Signed vs unsigned compare ----
		write_instr( 44, 32'h0030A5B3); // slt   x11, x1, x3   -> (-16 < 12) signed   = 1
		write_instr( 48, 32'h0030B633); // sltu  x12, x1, x3   -> unsigned            = 0

		// ================= I-TYPE ALU (Tier 3) =================
		// Reuses x1 = 0xFFFFFFF0 (-16) and x3 = 0xC set up above.
		write_instr( 52, 32'h00C0A693); // slti  x13, x1, 12   -> signed    = 1
		write_instr( 56, 32'h00C0B713); // sltiu x14, x1, 12   -> unsigned  = 0
		write_instr( 60, 32'h00A1C793); // xori  x15, x3, 10   -> 0x6
		write_instr( 64, 32'h00A1E813); // ori   x16, x3, 10   -> 0xE
		write_instr( 68, 32'h00A1F893); // andi  x17, x3, 10   -> 0x8
		write_instr( 72, 32'h00219913); // slli  x18, x3, 2    -> 0x30
		write_instr( 76, 32'h0020D993); // srli  x19, x1, 2    -> 0x3FFFFFFC
		write_instr( 80, 32'h4020DA13); // srai  x20, x1, 2    -> 0xFFFFFFFC
		//   srai differs from srli ONLY in instruction bit 30.

		// REGRESSION GUARD: this immediate has bit 30 SET. If the OPIMM case key
		// were widened to include bit 30, this would decode to ALU_NOP and fail.
		write_instr( 84, 32'hFF000A93); // addi  x21, x0, -16  -> 0xFFFFFFF0

		// ================= U-TYPE (Tier 4) =================
		// AUIPC computes rd = PC + (imm << 12), using the PC of the AUIPC itself.
		write_instr( 88, 32'h00002B17); // auipc x22, 0x2      -> 0x58 + 0x2000 = 0x2058
		// SAME immediate at a DIFFERENT PC. If the two results are equal, the PC is
		// being ignored and AUIPC is behaving like LUI.
		write_instr( 92, 32'h00002B97); // auipc x23, 0x2      -> 0x5C + 0x2000 = 0x205C
		// Top immediate bit set: checks placement at [31:12] and that the low 12 bits
		// are genuinely zeroed (no stray sign-extension).
		write_instr( 96, 32'hFFFFFC17); // auipc x24, 0xFFFFF  -> 0x60 + 0xFFFFF000

		write_instr(100, 32'hABCDECB7); // lui   x25, 0xABCDE  -> 0xABCDE000
		write_instr(104, 32'hFFFFFD37); // lui   x26, 0xFFFFF  -> 0xFFFFF000
		write_instr(108, 32'h00001DB7); // lui   x27, 0x1      -> 0x00001000

		// FORWARDING TEST: consumes x27 in the very next instruction, so the value
		// must arrive by EX/MEM bypass rather than from the register file. This is
		// the case that fails if LUI's result never enters the ALU path.
		write_instr(112, 32'h000D8E33); // add   x28, x27, x0  -> 0x00001000

		// ---- NOPs to drain the pipeline ----
		for (i = 116; i < 300; i = i + 4)
			write_instr(i, 32'h00000000);

		// ================= LOADS (Tier 5) =================
		// Runs AFTER the phase-1 results are checked, so it may reuse x5..x14.
		// All addressing is x0-relative: the 12-bit signed offset reaches 0x40 directly,
		// so no base register is consumed.
		write_instr(300, 32'h04002283); // lw   x5,  0x40(x0)  -> 0x807F3412 (word assembly)
		write_instr(304, 32'h04000303); // lb   x6,  0x40(x0)  -> 0x00000012 (byte 0)
		write_instr(308, 32'h04300383); // lb   x7,  0x43(x0)  -> 0xFFFFFF80 (SIGN-extend 0x80)
		write_instr(312, 32'h04304403); // lbu  x8,  0x43(x0)  -> 0x00000080 (ZERO-extend 0x80)
		//   x7 vs x8: same byte, same address. If these are EQUAL, extension is broken.
		write_instr(316, 32'h04001483); // lh   x9,  0x40(x0)  -> 0x00003412 (halfword assembly)
		write_instr(320, 32'h04201503); // lh   x10, 0x42(x0)  -> 0xFFFF807F (SIGN-extend bit 15)
		write_instr(324, 32'h04205583); // lhu  x11, 0x42(x0)  -> 0x0000807F (ZERO-extend)
		//   x10 vs x11: same halfword. If these are EQUAL, extension is broken.
		write_instr(328, 32'h04100603); // lb   x12, 0x41(x0)  -> 0x00000034 (byte SELECT)
		//   A wrong byte offset shows up here as 0x12 / 0x7F / 0x80 instead of 0x34.

		// LOAD-USE HAZARD: the addi consumes x13 in the very next instruction, so the
		// 1-cycle stall must fire for the new LSU operators too.
		write_instr(332, 32'h04002683); // lw   x13, 0x40(x0)
		write_instr(336, 32'h00068713); // addi x14, x13, 0    -> 0x807F3412

		for (i = 340; i < 600; i = i + 4)
			write_instr(i, 32'h00000000);

		// ================= STORES (Tier 6) =================
		// Runs AFTER the phase-2 results are checked, so it may reuse x5..x12.
		// Every store's source registers are produced >=4 instructions earlier:
		// store forwarding and store stalls are NOT implemented yet (steps 3-5),
		// so this phase deliberately exercises the memory path in isolation.
		write_instr(600, 32'h112232B7); // lui  x5, 0x11223   -> 0x11223000
		write_instr(604, 32'h34428293); // addi x5, x5, 0x344 -> 0x11223344 (4 distinct bytes)
		write_instr(608, 32'h0B000593); // addi x11, x0, 0xB0 -> base for the negative offset
		write_instr(612, 32'h00000000); // nop   -- spacing, see note above
		write_instr(616, 32'h00000000); // nop
		write_instr(620, 32'h00000000); // nop

		// SW round trip. 0x11223344 has four distinct bytes, so a wrong byte order
		// comes back as 0x44332211 rather than looking plausible.
		write_instr(624, 32'h08502023); // sw   x5,  0x80(x0)
		write_instr(628, 32'h08002303); // lw   x6,  0x80(x0)  -> 0x11223344

		// SB must write ONE byte and leave the other three alone. 0x40 holds the
		// Tier-5 preload 0x807F3412, so a correct SB gives 0x807F3444 -- anything
		// like 0x00000044 means the neighbouring bytes were clobbered.
		write_instr(632, 32'h04500023); // sb   x5,  0x40(x0)  (writes 0x44)
		write_instr(636, 32'h04002383); // lw   x7,  0x40(x0)  -> 0x807F3444

		// SB at a non-zero byte offset: proves byte SELECT, not just byte width.
		write_instr(640, 32'h04500123); // sb   x5,  0x42(x0)  (writes 0x44 at byte 2)
		write_instr(644, 32'h04002483); // lw   x9,  0x40(x0)  -> 0x80443444

		// SH writes two bytes into the UPPER half of the word stored at 0x80.
		write_instr(648, 32'h08501123); // sh   x5,  0x82(x0)  (writes 0x3344)
		write_instr(652, 32'h08002403); // lw   x8,  0x80(x0)  -> 0x33443344

		// MISALIGNED SH: address 0x91 is odd, so the write must be SUPPRESSED.
		// 0x90 holds 0xAABBCCDD; if any byte changes, the alignment guard failed.
		write_instr(656, 32'h085018A3); // sh   x5,  0x91(x0)  (must do nothing)
		write_instr(660, 32'h09002503); // lw   x10, 0x90(x0)  -> 0xAABBCCDD unchanged

		// NEGATIVE OFFSET: the discriminator for S-immediate sign extension.
		// x11 = 0xB0, so -16 must address 0xA0. Without sign extension the offset
		// becomes +4080, the address lands past the 1 KB array, the write vanishes,
		// and the load below returns 0.
		write_instr(664, 32'hFE55A823); // sw   x5,  -16(x11)  -> writes 0xA0
		write_instr(668, 32'h0A002603); // lw   x12, 0xA0(x0)  -> 0x11223344

		for (i = 672; i < 800; i = i + 4)
			write_instr(i, 32'h00000000);

		// ============ STORE HAZARDS (Tier 6b) ============
		// Phase 3 kept every store's sources >=4 instructions old on purpose.
		// This phase does the opposite: each store reads a register produced
		// 1 or 2 instructions earlier, so it FAILS unless fa_mux / fb_mux
		// forward. Targets 0x100..0x113 are untouched by earlier phases and
		// are X at reset, so a store that never lands also fails on ===.
		//
		// Registers: x18..x23 scratch, x24/x26..x29 results. Phases 2 and 3
		// check x5..x12 and x14 at wall-clock times AFTER this code has run,
		// so nothing here may touch those.

		// -- rs2 (store data) at distance 1 -> MEM_DATA_EX_SELECT --
		// Unforwarded x18 still reads 0x00000030 from phase 1 (SLLI).
		write_instr(800, 32'h11100913); // addi x18, x0, 0x111
		write_instr(804, 32'h11202023); // sw   x18, 0x100(x0)
		write_instr(808, 32'h10002C03); // lw   x24, 0x100(x0) -> 0x00000111

		// -- rs2 at distance 2 -> MEM_DATA_WB_SELECT --
		// Unforwarded x19 still reads 0x3FFFFFFC from phase 1 (SRLI).
		write_instr(812, 32'h22200993); // addi x19, x0, 0x222
		write_instr(816, 32'h00000000); // nop   -- widens the gap to 2
		write_instr(820, 32'h11302223); // sw   x19, 0x104(x0)
		write_instr(824, 32'h10402D03); // lw   x26, 0x104(x0) -> 0x00000222

		// -- rs1 (base address) at distance 1 -> fa = EX_RESULT_SELECT --
		// x18 is old here, so ONLY the base is hazardous. Unforwarded x20 reads
		// 0xFFFFFFFC, the write lands outside the 1 KB array, and 0x108 stays X.
		write_instr(828, 32'h10800A13); // addi x20, x0, 0x108
		write_instr(832, 32'h012A2023); // sw   x18, 0(x20)
		write_instr(836, 32'h10802D83); // lw   x27, 0x108(x0) -> 0x00000111

		// -- rs1 at distance 2 -> fa = WB_RESULT_SELECT --
		write_instr(840, 32'h10C00A93); // addi x21, x0, 0x10C
		write_instr(844, 32'h00000000); // nop
		write_instr(848, 32'h012AA023); // sw   x18, 0(x21)
		write_instr(852, 32'h10C02E03); // lw   x28, 0x10C(x0) -> 0x00000111

		// -- both at once: base at distance 2, data at distance 1 --
		// Proves fa and fb resolve independently in the same cycle.
		write_instr(856, 32'h11000B13); // addi x22, x0, 0x110
		write_instr(860, 32'h33300B93); // addi x23, x0, 0x333
		write_instr(864, 32'h017B2023); // sw   x23, 0(x22)
		write_instr(868, 32'h11002E83); // lw   x29, 0x110(x0) -> 0x00000333

		for (i = 872; i < 1000; i = i + 4)
			write_instr(i, 32'h00000000);

		// ========= LOAD-PRODUCER STORE HAZARDS (Tier 6b) =========
		// Phase 4 used ALU producers, which the EX-stage mux handles. These use
		// LOAD producers, where alu_result_op holds the effective ADDRESS, not
		// the loaded data -- so the EX-stage forward is actively wrong and only
		// the MEM->MEM path (or a stall) can save it.
		//
		// Registers: x1..x4, x13, x15..x17, x30, x31. Everything else is read by
		// a later check, and this code runs before those checks fire.
		write_instr(900, 32'h13002083); // lw  x1, 0x130(x0)   -> 0x0F1E2D3C
		write_instr(904, 32'h12102023); // sw  x1, 0x120(x0)   rs2 from a load, distance 1
		write_instr(908, 32'h12002103); // lw  x2, 0x120(x0)   -> 0x0F1E2D3C
		// Unforwarded/EX-forwarded, the stored value is the address 0x130.

		// -- base address from a load, distance 1: needs a STALL (5b) --
		// 0x138 holds 0x124, so x3 becomes an address. The base is consumed in
		// EX, a stage earlier than the data, so MEM->MEM cannot reach it.
		write_instr(912, 32'h13802183); // lw  x3, 0x138(x0)   -> 0x00000124
		write_instr(916, 32'h0011A023); // sw  x1, 0(x3)
		write_instr(920, 32'h12402203); // lw  x4, 0x124(x0)   -> 0x0F1E2D3C

		// -- rs2 from a load at distance 2: MEM_DATA_WB_SELECT already covers it --
		write_instr(924, 32'h13402683); // lw  x13, 0x134(x0)  -> 0x5A6B7C8D
		write_instr(928, 32'h00000000); // nop
		write_instr(932, 32'h12D02423); // sw  x13, 0x128(x0)
		write_instr(936, 32'h12802783); // lw  x15, 0x128(x0)  -> 0x5A6B7C8D

		// -- rs2 at distance 3: the register file is read in ID during the cycle
		// WB writes it, and no forwarding path reaches that. Needs the
		// write-back stall arm (5b).
		write_instr(940, 32'h13002803); // lw  x16, 0x130(x0)  -> 0x0F1E2D3C
		write_instr(944, 32'h00000000); // nop
		write_instr(948, 32'h00000000); // nop
		write_instr(952, 32'h13002623); // sw  x16, 0x12C(x0)
		write_instr(956, 32'h12C02883); // lw  x17, 0x12C(x0)  -> 0x0F1E2D3C

		// -- the impostor rd (5c) --
		// A store's rd field is imm[4:0]. Offset 0x11F has imm[4:0] = 31, so the
		// SB below looks like "an instruction that will write x31" to the
		// suppression terms in Stall_Control, which compare addresses with no
		// write-enable check. That cancels the write-back stall the ADD needs,
		// and the ADD reads the stale x31 (0x0AA) instead of 0x777.
		write_instr(960, 32'h0AA00F93); // addi x31, x0, 0x0AA  (the stale value)
		write_instr(964, 32'h00000000); // nop
		write_instr(968, 32'h00000000); // nop
		write_instr(972, 32'h00000000); // nop
		write_instr(976, 32'h77700F93); // addi x31, x0, 0x777
		write_instr(980, 32'h10100FA3); // sb   x1, 0x11F(x0)   <- rd field = 31
		write_instr(984, 32'h00000000); // nop
		write_instr(988, 32'h000F8F33); // add  x30, x31, x0    -> 0x00000777

		#6 reset = 1'b0;

		#94;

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

		// ---- phase 2: loads (x5..x14 are reused here) ----
		#160;
		$display("");
		$display("=============== LOAD TEST RESULTS =============");
		$display("  mem[0x40..0x43] = 12 34 7F 80  (word 0x807F3412)");
		check_reg( 5, core_proc.InstructionDecode_Module.register_file.RF[5].RF.data_op,  32'h807F3412, "LW");
		check_reg( 6, core_proc.InstructionDecode_Module.register_file.RF[6].RF.data_op,  32'h00000012, "LB");
		$display("  --- sign vs zero extension (byte 0x80) ---");
		check_reg( 7, core_proc.InstructionDecode_Module.register_file.RF[7].RF.data_op,  32'hFFFFFF80, "LB");
		check_reg( 8, core_proc.InstructionDecode_Module.register_file.RF[8].RF.data_op,  32'h00000080, "LBU");
		$display("  --- halfword ---");
		check_reg( 9, core_proc.InstructionDecode_Module.register_file.RF[9].RF.data_op,  32'h00003412, "LH");
		check_reg(10, core_proc.InstructionDecode_Module.register_file.RF[10].RF.data_op, 32'hFFFF807F, "LH");
		check_reg(11, core_proc.InstructionDecode_Module.register_file.RF[11].RF.data_op, 32'h0000807F, "LHU");
		$display("  --- byte select / load-use ---");
		check_reg(12, core_proc.InstructionDecode_Module.register_file.RF[12].RF.data_op, 32'h00000034, "LB");
		check_reg(14, core_proc.InstructionDecode_Module.register_file.RF[14].RF.data_op, 32'h807F3412, "LUse");
		$display("===============================================");

		// ---- phase 3: stores (x5..x12 are reused here) ----
		#260;
		$display("");
		$display("============== STORE TEST RESULTS =============");
		$display("  stored value x5 = 0x11223344");
		check_reg( 6, core_proc.InstructionDecode_Module.register_file.RF[6].RF.data_op,  32'h11223344, "SW");
		$display("  --- SB must not disturb neighbouring bytes ---");
		check_reg( 7, core_proc.InstructionDecode_Module.register_file.RF[7].RF.data_op,  32'h807F3444, "SB");
		check_reg( 9, core_proc.InstructionDecode_Module.register_file.RF[9].RF.data_op,  32'h80443444, "SBsel");
		$display("  --- SH width and placement ---");
		check_reg( 8, core_proc.InstructionDecode_Module.register_file.RF[8].RF.data_op,  32'h33443344, "SH");
		$display("  --- misaligned SH must be suppressed ---");
		check_reg(10, core_proc.InstructionDecode_Module.register_file.RF[10].RF.data_op, 32'hAABBCCDD, "SHmis");
		$display("  --- negative S-immediate ---");
		check_reg(12, core_proc.InstructionDecode_Module.register_file.RF[12].RF.data_op, 32'h11223344, "SWneg");
		$display("===============================================");

		// ---- phase 4: store hazards (forwarding into the store data path) ----
		#160;
		$display("");
		$display("========= STORE HAZARD TEST RESULTS ==========");
		$display("  --- rs2 (store data) forwarded ---");
		check_reg(24, core_proc.InstructionDecode_Module.register_file.RF[24].RF.data_op, 32'h00000111, "D1fb");
		check_reg(26, core_proc.InstructionDecode_Module.register_file.RF[26].RF.data_op, 32'h00000222, "D2fb");
		$display("  --- rs1 (base address) forwarded ---");
		check_reg(27, core_proc.InstructionDecode_Module.register_file.RF[27].RF.data_op, 32'h00000111, "D1fa");
		check_reg(28, core_proc.InstructionDecode_Module.register_file.RF[28].RF.data_op, 32'h00000111, "D2fa");
		$display("  --- both operands forwarded in one cycle ---");
		check_reg(29, core_proc.InstructionDecode_Module.register_file.RF[29].RF.data_op, 32'h00000333, "FAFB");
		$display("===============================================");

		// ---- phase 5: store hazards with LOAD producers ----
		#60;
		$display("");
		$display("====== LOAD-PRODUCER STORE HAZARD RESULTS =====");
		$display("  --- rs2 from a load, distance 1 (MEM->MEM) ---");
		check_reg( 2, core_proc.InstructionDecode_Module.register_file.RF[2].RF.data_op,  32'h0F1E2D3C, "LD1fb");
		$display("  --- base from a load, distance 1 (needs stall) ---");
		check_reg( 4, core_proc.InstructionDecode_Module.register_file.RF[4].RF.data_op,  32'h0F1E2D3C, "LD1fa");
		$display("  --- rs2 from a load, distance 2 ---");
		check_reg(15, core_proc.InstructionDecode_Module.register_file.RF[15].RF.data_op, 32'h5A6B7C8D, "LD2fb");
		$display("  --- rs2 at distance 3 (write-back stall) ---");
		check_reg(17, core_proc.InstructionDecode_Module.register_file.RF[17].RF.data_op, 32'h0F1E2D3C, "LD3fb");
		$display("  --- store's imm[4:0] must not cancel a stall ---");
		check_reg(30, core_proc.InstructionDecode_Module.register_file.RF[30].RF.data_op, 32'h00000777, "IMPST");
		$display("===============================================");

		// ---- phase 6: branches, one freshly reset program per case ----
		$display("");
		$display("============= BRANCH TEST RESULTS =============");
		// Guard the encoder with a hand-assembled word: beq x0, x0, -8
		check_val("encoder", enc_branch(BEQ, 0, 0, -13'sd8), 32'hFE000CE3);

		$display("  --- equal operands: BGE/BGEU are >=, not > ---");
		branch_case(BEQ,  5, 5, 1, "BEQ   5, 5");
		branch_case(BNE,  5, 5, 0, "BNE   5, 5");
		branch_case(BLT,  5, 5, 0, "BLT   5, 5");
		branch_case(BGE,  5, 5, 1, "BGE   5, 5");
		branch_case(BLTU, 5, 5, 0, "BLTU  5, 5");
		branch_case(BGEU, 5, 5, 1, "BGEU  5, 5");
		$display("  --- -1 vs 1: signed and unsigned must disagree ---");
		branch_case(BEQ,  12'hFFF, 1, 0, "BEQ  -1, 1");
		branch_case(BNE,  12'hFFF, 1, 1, "BNE  -1, 1");
		branch_case(BLT,  12'hFFF, 1, 1, "BLT  -1, 1");
		branch_case(BGE,  12'hFFF, 1, 0, "BGE  -1, 1");
		branch_case(BLTU, 12'hFFF, 1, 0, "BLTU -1, 1");
		branch_case(BGEU, 12'hFFF, 1, 1, "BGEU -1, 1");
		$display("  --- 1 vs -1 ---");
		branch_case(BLT,  1, 12'hFFF, 0, "BLT   1,-1");
		branch_case(BGE,  1, 12'hFFF, 1, "BGE   1,-1");
		branch_case(BLTU, 1, 12'hFFF, 1, "BLTU  1,-1");
		branch_case(BGEU, 1, 12'hFFF, 0, "BGEU  1,-1");

		$display("  --- operand produced 1-3 instructions earlier ---");
		for (int ld = 0; ld < 2; ld++)
			for (int d = 1; d <= 3; d++)
				for (int s = 0; s < 2; s++)
					for (int t = 0; t < 2; t++)
						branch_hazard(ld, d, s, t);

		$display("  --- load base produced 1-3 instructions earlier ---");
		for (int ld = 0; ld < 2; ld++)
			for (int d = 1; d <= 3; d++)
				load_base_hazard(ld, d);

		$display("  --- backward branch: sum 5+4+3+2+1 in a loop ---");
		begin_program;
		write_instr(4,  enc_addi(1, 0, 5));
		write_instr(8,  enc_add(2, 2, 1));                    // loop: sum += i
		write_instr(12, enc_addi(1, 1, 12'hFFF));             //       i--
		write_instr(16, enc_branch(BNE, 1, 0, -13'sd8));      //       if (i != 0) goto loop
		write_instr(20, enc_addi(3, 2, 0));                   // copy the final sum
		run_program(60);
		check_val("loop sum", R[3], 32'd15);

		$display("  --- a flushed store / JAL must have no effect ---");
		begin_program;
		write_data(32'h210, 32'h0000600D);
		write_instr(32, enc_branch(BEQ, 0, 0, 13'd12));
		write_instr(36, 32'h20002823);                        // sw x0, 0x210(x0)
		write_instr(40, 32'h0100006F);                        // jal x0, +16
		write_instr(44, enc_lw(7, 0, 12'h210));               // branch target
		write_instr(48, enc_addi(8, 0, 1));                   // skipped if the JAL redirects
		run_program(26);
		check_val("flushed SW ", R[7], 32'h0000600D);
		check_val("flushed JAL", R[8], 32'd1);

		$display("  --- branch's imm bits in rd must not cancel a stall ---");
		// Not-taken BNE whose rd field (imm[4:1|11]) reads as 5. It writes no
		// register, so the ADD still needs its write-back stall for the real x5.
		begin_program;
		write_instr(32, enc_addi(5, 0, 7));
		write_instr(40, enc_branch(BNE, 0, 0, 13'd2052));
		write_instr(44, enc_add(6, 5, 0));
		run_program(26);
		check_val("fake rd in EX ", R[6], 32'd7);
		begin_program;
		write_instr(32, enc_addi(5, 0, 7));
		write_instr(36, enc_branch(BNE, 0, 0, 13'd2052));
		write_instr(44, enc_add(6, 5, 0));
		run_program(26);
		check_val("fake rd in MEM", R[6], 32'd7);
		$display("===============================================");

		// ---- phase 7: JALR, one freshly reset program per case ----
		$display("");
		$display("============== JALR TEST RESULTS ==============");
		// Guard the encoders with hand-assembled words
		check_val("encoder jalr x0, 0(x1)", enc_jalr(0, 1, 0), 32'h00008067);
		check_val("encoder jal  x1, +60  ", enc_jal(1, 21'd60), 32'h03C000EF);

		$display("  --- target = (rs1 + imm) with bit 0 cleared ---");
		jalr_case(96,  0,       "96 + 0  ");
		jalr_case(80,  16,      "80 + 16 ");
		jalr_case(112, -12'sd16, "112 - 16");
		jalr_case(97,  0,       "97 + 0  ");
		jalr_case(96,  1,       "96 + 1  ");
		// The sum is formed first, then bit 0 is cleared: 95 + 1 is 96, not 94.
		jalr_case(95,  1,       "95 + 1  ");

		$display("  --- rs1 produced 1-3 instructions earlier ---");
		for (int ld = 0; ld < 2; ld++)
			for (int d = 1; d <= 3; d++)
				for (int s = 0; s < 2; s++)
					jalr_hazard(ld, d, s);

		$display("  --- one function called from two places ---");
		// The function is a bare return, so it needs x1 while the JAL that
		// called it is still writing it.
		begin_program;
		write_instr(40,  enc_jal(1, 21'd60));                 // call 100
		write_instr(44,  enc_addi(20, 0, 1));                 // first return lands here
		write_instr(48,  enc_jal(1, 21'd52));                 // call 100
		write_instr(52,  enc_addi(21, 0, 1));                 // second return lands here
		write_instr(56,  enc_jal(0, 0));                      // stop: jump to self
		write_instr(100, enc_jalr(0, 1, 0));                  // return
		write_instr(104, enc_addi(22, 0, 1));                 // poison
		run_program(60);
		check_val("first return ", R[20], 32'd1);
		check_val("second return", R[21], 32'd1);
		check_val("past return  ", R[22], 32'd0);
		check_val("link register", R[1],  32'd52);
		$display("===============================================");

		// ---- phase 8: branch prediction, one freshly reset program per case ----
		$display("");
		$display("======= BRANCH PREDICTION TEST RESULTS ========");
		$display("  --- a loop learns its branch, and recovers at the exit ---");
		begin_program;
		place_loop(32);
		run_program(70);
		check_loop("loop      ");
		// Same program again. Entries left over from the last run would hide the
		// first wrong guess, so this fails if reset does not clear the tables.
		begin_program;
		place_loop(32);
		run_program(70);
		check_loop("after rst ");

		$display("  --- 2-bit counter: one exit does not undo the learning ---");
		// Inner loop of 4, entered 3 times. The flush counts here and below depend
		// on the exact predictor (gshare, 8 bits of history, counters starting at 2)
		// and on when it is trained. They come from a separate timed model.
		begin_program;
		write_instr(28, enc_addi(1, 0, 3));
		write_instr(32, enc_addi(5, 0, 4));                   // outer
		write_instr(36, enc_addi(2, 2, 1));                   // inner
		write_instr(40, enc_addi(5, 5, -12'sd1));
		write_instr(44, enc_branch(BNE, 5, 0, -13'sd8));
		write_instr(48, enc_addi(1, 1, -12'sd1));
		write_instr(52, enc_branch(BNE, 1, 0, -13'sd20));
		run_program(80);
		check_val("nested     count  ", R[2], 32'd12);
		check_flushes("nested    ", 5);

		$display("  --- history: an alternating branch becomes predictable ---");
		// The BNE at 40 goes taken, not taken, taken... 24 times. One counter per
		// branch cannot learn that (the 2-bit predictor alone flushes 26 times).
		// With history, the two cases use different counters, so it is soon right.
		// The branch also waits for a load, so its BHT row must survive a stall.
		begin_program;
		for (int k = 0; k < 24; k++) write_data(32'h200 + 4*k, (k % 2 == 0) ? 1 : 0);
		write_instr(4,  enc_addi(1, 0, 24));
		write_instr(8,  enc_addi(7, 0, 12'h200));
		write_instr(32, enc_addi(7, 7, 4));
		write_instr(36, enc_lw(6, 7, -12'sd4));
		write_instr(40, enc_branch(BNE, 6, 0, 13'd8));
		write_instr(44, enc_addi(3, 3, 1));                   // runs when not taken
		write_instr(48, enc_addi(1, 1, -12'sd1));
		write_instr(52, enc_branch(BNE, 1, 0, -13'sd20));
		run_program(220);
		check_val("alternate  count  ", R[3], 32'd12);
		check_flushes("alternate ", 6);

		$display("  --- a branch that stops being taken is unlearned ---");
		// The BLT is taken on passes 1-2 and never again. Each new history starts
		// from a fresh "taken" counter, so this costs more than the 5 flushes of a
		// predictor without history. It also catches training a row that EX worked
		// out again (9), and history left over from the program above.
		begin_program;
		write_instr(4,  enc_addi(1, 0, 8));
		write_instr(8,  enc_addi(5, 0, 3));
		write_instr(32, enc_addi(2, 2, 1));
		write_instr(36, enc_branch(BLT, 2, 5, 13'd8));
		write_instr(40, enc_addi(3, 3, 1));                   // runs when not taken
		write_instr(44, enc_addi(1, 1, -12'sd1));
		write_instr(48, enc_branch(BNE, 1, 0, -13'sd16));
		run_program(80);
		check_val("unlearn    count  ", {R[2][15:0], R[3][15:0]}, 32'h00080006);
		check_flushes("unlearn   ", 8);

		$display("  --- a correctly guessed jump redirects only once ---");
		// The JAL is wrong on pass 1 only; the BNE on pass 1 and the exit. If the
		// JAL still redirected from EX, its target would run twice per pass.
		begin_program;
		write_instr(4,  enc_addi(1, 0, 6));
		write_instr(32, enc_addi(1, 1, -12'sd1));
		write_instr(36, enc_jal(0, 21'd12));
		write_instr(40, enc_addi(10, 10, 1));                 // poison
		write_instr(44, enc_addi(11, 11, 1));                 // poison
		write_instr(48, enc_addi(2, 2, 1));                   // JAL target
		write_instr(52, enc_addi(3, 3, 1));
		write_instr(56, enc_addi(4, 4, 1));
		write_instr(60, enc_branch(BNE, 1, 0, -13'sd28));
		run_program(80);
		check_val("jump loop  target ", R[2], 32'd6);
		check_val("jump loop  after  ", {R[3][15:0], R[4][15:0]}, 32'h00060006);
		check_val("jump loop  poison ", R[10] | R[11], 32'd0);
		check_flushes("jump loop ", 3);

		$display("  --- a jump does not use the branch counters ---");
		// Once the loop settles, the never-taken BNE at 44 sees history 01010101 and
		// the JAL at 976 sees 10101010, so both select the same BHT row. The BNE
		// drives that counter to 0. The JAL must still be guessed taken.
		begin_program;
		write_instr(4,   enc_addi(1, 0, 12));
		write_instr(44,  enc_branch(BNE, 0, 0, 13'd12));
		// two NOPs, so the BNE's result is in the history before the JAL is fetched
		write_instr(56,  enc_jal(0, 21'd920));                // to 976
		write_instr(976, enc_jal(0, -21'sd912));              // back to 64
		write_instr(64,  enc_addi(1, 1, -12'sd1));
		write_instr(68,  enc_branch(BNE, 1, 0, -13'sd36));
		write_instr(72,  enc_addi(2, 2, 1));
		run_program(160);
		check_val("jump row   exit   ", R[2], 32'd1);
		check_flushes("jump row  ", 4);

		$display("  --- a return guessed taken, but to the wrong place ---");
		// Second call: the BTB still holds the first return address. The guess
		// has the right direction and the wrong target, so it must still flush.
		begin_program;
		write_instr(40,  enc_jal(1, 21'd60));                 // call 100
		write_instr(44,  enc_addi(20, 20, 1));                // first return lands here
		write_instr(48,  enc_addi(21, 21, 1));
		write_instr(52,  enc_jal(1, 21'd48));                 // call 100
		write_instr(56,  enc_addi(22, 22, 1));                // second return lands here
		write_instr(60,  enc_jal(0, 0));                      // stop: jump to self
		write_instr(100, enc_addi(23, 23, 1));
		write_instr(104, enc_addi(24, 24, 1));
		write_instr(108, enc_jalr(0, 1, 0));                  // return
		run_program(70);
		check_val("two calls  first  ", {R[20][15:0], R[21][15:0]}, 32'h00010001);
		check_val("two calls  second ", R[22], 32'd1);
		check_val("two calls  body   ", {R[23][15:0], R[24][15:0]}, 32'h00020002);
		check_flushes("two calls ", 5);                       // 2 calls, 2 returns, first jump to self

		$display("  --- the guess survives a load-use stall ---");
		// Linked list: 0x200 -> 0x210 -> 0x220 -> 0x230 -> 0. The BNE waits in ID
		// for the load on every pass, and must still have its guess afterwards.
		begin_program;
		write_data(32'h200, 32'h210);
		write_data(32'h210, 32'h220);
		write_data(32'h220, 32'h230);
		write_data(32'h230, 32'h000);
		write_instr(4,  enc_addi(1, 0, 12'h200));
		write_instr(32, enc_addi(2, 2, 1));
		write_instr(36, enc_lw(1, 1, 0));
		write_instr(40, enc_branch(BNE, 1, 0, -13'sd8));
		write_instr(44, enc_addi(3, 3, 1));
		run_program(60);
		check_val("list       nodes  ", R[2], 32'd4);
		check_val("list       exit   ", R[3], 32'd1);
		check_flushes("list      ", 2);

		$display("  --- same BTB row, different tag: not a hit ---");
		// 296 is 256 bytes after the loop's branch at 40, so both use one BTB
		// row. The tag is what stops the ADDI there being guessed as a jump.
		begin_program;
		place_loop(32);
		write_instr(48,  enc_jal(4, 21'd232));                // on to 280
		write_instr(280, enc_addi(3, 3, 0));
		write_instr(296, enc_addi(6, 6, 1));
		write_instr(300, enc_addi(7, 7, 1));
		run_program(90);
		check_val("alias      run    ", {R[6][15:0], R[7][15:0]}, 32'h00010001);
		check_flushes("alias     ", 3);

		// ---- phase 9: multiply and divide, one freshly reset program per case ----
		$display("");
		$display("=========== MULTIPLY AND DIVIDE TEST RESULTS ===========");
		$display("  --- values ---");
		m_values(32'hFFFFFFF9, 32'h00000002, {32'hFFFFFFF2, 32'hFFFFFFFF, 32'hFFFFFFFF, 32'h00000001, 32'hFFFFFFFD, 32'h7FFFFFFC, 32'hFFFFFFFF, 32'h00000001}, "-7, 2      ");
		m_values(32'h00000007, 32'hFFFFFFFE, {32'hFFFFFFF2, 32'hFFFFFFFF, 32'h00000006, 32'h00000006, 32'hFFFFFFFD, 32'h00000000, 32'h00000001, 32'h00000007}, "7, -2      ");
		m_values(32'h80000000, 32'hFFFFFFFF, {32'h80000000, 32'h00000000, 32'h80000000, 32'h7FFFFFFF, 32'h80000000, 32'h00000000, 32'h00000000, 32'h80000000}, "min, -1    ");
		m_values(32'hFFFFFFF9, 32'h00000000, {32'h00000000, 32'h00000000, 32'h00000000, 32'h00000000, 32'hFFFFFFFF, 32'hFFFFFFFF, 32'hFFFFFFF9, 32'hFFFFFFF9}, "-7, 0      ");
		m_values(32'h00BC614E, 32'hDEADBEEF, {32'hE5CCBBD2, 32'hFFE77AED, 32'h00A3DC3B, 32'h00A3DC3B, 32'h00000000, 32'h00000000, 32'h00BC614E, 32'h00BC614E}, "mixed      ");
		m_values(32'hFFFFFFFE, 32'h00000003, {32'hFFFFFFFA, 32'hFFFFFFFF, 32'hFFFFFFFF, 32'h00000002, 32'h00000000, 32'h55555554, 32'hFFFFFFFE, 32'h00000002}, "big, 3     ");
		m_values(32'h00000006, 32'h00000006, {32'h00000024, 32'h00000000, 32'h00000000, 32'h00000000, 32'h00000001, 32'h00000001, 32'h00000000, 32'h00000000}, "equal      ");

		$display("  --- operands forwarded into a divide ---");
		for (i = 1; i <= 3; i = i + 1) begin
			div_operand(1'b0, i, 1'b0);
			div_operand(1'b0, i, 1'b1);
			div_operand(1'b1, i, 1'b0);
			div_operand(1'b1, i, 1'b1);
		end

		$display("  --- the instructions around a divide ---");
		// Each x20-x22 counter must end at 1: nothing lost, nothing run twice.
		begin_program;
		write_instr(4,  enc_addi(1, 0, 100));
		write_instr(8,  enc_addi(2, 0, 7));
		write_instr(32, enc_addi(20, 20, 1));
		write_instr(36, enc_m(DIV, 3, 1, 2));                 // 14
		write_instr(40, enc_add(4, 3, 3));                    // 28, one after
		write_instr(44, enc_add(5, 3, 1));                    // 114, two after
		write_instr(48, enc_add(6, 3, 2));                    // 21, three after
		write_instr(52, enc_addi(21, 21, 1));
		write_instr(56, enc_addi(22, 22, 1));
		run_program(70);
		check_val("div        result ", R[3], 32'd14);
		check_val("div        users  ", {R[4][7:0], R[5][7:0], R[6][7:0]}, {8'd28, 8'd114, 8'd21});
		check_val("div        once   ", {R[20][7:0], R[21][7:0], R[22][7:0]}, 24'h010101);
		check_val("div        held   ", div_cycles, 32'd33);
		check_val("div        writes ", x3_writes, 32'd1);

		// Each divide needs the one before it: 1000 / 7 = 142, 142 % 9 = 7,
		// 1000 / 7 = 142 again, now with rd = rs1.
		begin_program;
		write_instr(4,  enc_addi(1, 0, 1000));
		write_instr(8,  enc_addi(2, 0, 7));
		write_instr(12, enc_addi(3, 0, 9));
		write_instr(32, enc_m(DIV, 4, 1, 2));
		write_instr(36, enc_m(REM, 5, 4, 3));
		write_instr(40, enc_m(DIVU, 1, 1, 5));
		write_instr(44, enc_m(MUL, 6, 1, 5));                 // 142 * 7 = 994
		run_program(130);
		check_val("chain      results", {R[4][7:0], R[5][7:0], R[1][7:0]}, {8'd142, 8'd7, 8'd142});
		check_val("chain      mul    ", R[6], 32'd994);
		check_val("chain      held   ", div_cycles, 32'd99);

		// Store data, a store's base, a load's base and a branch, all from a divide.
		begin_program;
		write_data(32'h208, 32'h0000600D);
		write_instr(4,  enc_addi(1, 0, 12'h410));             // / 2 = 0x208
		write_instr(8,  enc_addi(2, 0, 2));
		write_instr(32, enc_m(DIV, 3, 1, 2));
		write_instr(36, enc_lw(4, 3, 0));                     // base from the divide
		write_instr(40, enc_m(DIV, 5, 1, 2));
		write_instr(44, enc_sw(5, 5, 4));                     // base and data from the divide
		write_instr(48, enc_lw(6, 0, 12'h20C));
		write_instr(52, enc_m(REM, 7, 1, 2));                 // 0
		place_branch(56, BEQ, 7, 0);
		run_program(140);
		check_val("div        lw base", R[4], 32'h0000600D);
		check_val("div        sw     ", R[6], 32'h00000208);
		check_branch("div to beq", 1'b1);

		// Multiply results are ready like an ADD's: no stall, even straight after a load.
		begin_program;
		write_data(32'h200, 32'd6);
		write_instr(4,  enc_addi(2, 0, 7));
		write_instr(32, enc_lw(1, 0, 12'h200));
		write_instr(36, enc_m(MUL, 3, 1, 2));                 // 42
		write_instr(40, enc_m(MUL, 4, 3, 3));                 // 1764
		write_instr(44, enc_sw(4, 0, 12'h204));
		write_instr(48, enc_lw(5, 0, 12'h204));
		run_program(30);
		check_val("mul        chain  ", {R[3][15:0], R[4][15:0]}, {16'd42, 16'd1764});
		check_val("mul        sw     ", R[5], 32'd1764);

		$display("  --- a divide on the wrong path never starts ---");
		begin_program;
		write_instr(4,  enc_addi(1, 0, 100));
		write_instr(8,  enc_addi(2, 0, 7));
		write_instr(32, enc_branch(BEQ, 0, 0, 13'd12));
		write_instr(36, enc_m(DIV, 3, 1, 2));                 // skipped
		write_instr(40, enc_m(DIV, 4, 1, 2));                 // skipped
		write_instr(44, enc_addi(5, 5, 1));
		run_program(60);
		check_val("wrong path result ", {R[3][7:0], R[4][7:0], R[5][7:0]}, 24'h000001);
		check_val("wrong path held   ", div_cycles, 32'd0);
		$display("===============================================");

		// ================= PHASE 10: BLOCK RAM AND RESET =================
		$display("============ MEMORY AND RESET TEST ============");
		$display("  --- the instruction at address 0 runs, exactly once ---");
		begin_program;
		write_instr(0, enc_addi(1, 1, 5));
		write_instr(4, enc_addi(2, 1, 1));
		run_program(12);
		check_val("addi at 0         ", {R[1][15:0], R[2][15:0]}, {16'd5, 16'd6});

		begin_program;
		write_instr(0, enc_jal(1, 21'd12));                   // like C startup code: jump over a table
		write_instr(4, enc_addi(2, 2, 1));                    // skipped
		write_instr(8, enc_addi(2, 2, 1));                    // skipped
		write_instr(12, enc_addi(3, 3, 1));
		run_program(14);
		check_val("jal at 0          ", {R[1][7:0], R[2][7:0], R[3][7:0]}, 24'h040001);

		$display("  --- a store changes only its own bytes ---");
		for (i = 0; i < 4; i = i + 1) begin
			store_case(3'b000, i, 32'hAABBCCDD & ~(32'hFF << 8*i) | (32'h44 << 8*i), "sb");
			store_case(3'b001, i, i[0] ? 32'hAABBCCDD : 32'hAABBCCDD & ~(32'hFFFF << 8*i) | (32'h3344 << 8*i), "sh");
			store_case(3'b010, i, i == 0 ? 32'h11223344 : 32'hAABBCCDD, "sw");
		end

		$display("  --- each load picks and extends the right bytes ---");
		for (i = 0; i < 4; i = i + 1) begin
			load_case(3'b000, i, {{24{1'b1}}, 8'h80 + i[7:0]}, "lb ");
			load_case(3'b100, i, {24'b0, 8'h80 + i[7:0]}, "lbu");
			load_case(3'b001, i, i[0] ? 0 : {16'hFFFF, 8'h81 + i[7:0], 8'h80 + i[7:0]}, "lh ");
			load_case(3'b101, i, i[0] ? 0 : {16'h0000, 8'h81 + i[7:0], 8'h80 + i[7:0]}, "lhu");
			load_case(3'b010, i, i == 0 ? 32'h83828180 : 0, "lw ");
		end

		$display("  --- an address past the end does not wrap around to 0 ---");
		begin_program;
		write_data(0, 32'hAABBCCDD);
		write_instr(4,  enc_addi(1, 0, 12'h123));
		write_instr(8,  enc_addi(4, 0, 12'h7FF));             // so x4 must be overwritten
		write_instr(32, enc_sw(1, 0, 12'h400));               // memory ends at 0x3FF
		write_instr(36, enc_lw(3, 0, 12'h000));
		write_instr(40, enc_lw(4, 0, 12'h400));
		run_program(20);
		check_val("store past end    ", R[3], 32'hAABBCCDD);
		check_val("load past end     ", R[4], 32'd0);

		begin_program;                                        // fills all of memory with NOPs
		write_instr(0, enc_addi(1, 1, 1));
		run_program(300);                                     // runs off the end at cycle 256
		check_val("fetch past end    ", R[1], 32'd1);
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

	Instr_Mem InstructionMemory (
		.clock(clk),
		.mem_en(mem_enable),
		.instr_req_ip(imem_req),
		.instr_addr_ip(imem_addr),
		.instr_valid_op(imem_valid),
		.instr_data_op(imem_data)
	);

	DRAM MainMemory (
		.clock(clk),
		.mem_en(mem_enable),
		.data_req_ip(dmem_req),
		.data_addr_ip(dmem_addr),
		.wdata_ip(dmem_wdata),
		.lsu_operator(dmem_operator),
		.mem_gnt_op(dmem_gnt),
		.load_data_op(dmem_rdata)
	);

endmodule
