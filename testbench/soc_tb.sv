//***********************************************************
//  Module:     soc_tb
//  Functionality:
//      Runs tests/soc/leds.s on the whole SoC and checks the result.
//      Build and run it with:  python tests/soc/run.py
//
//      The core is tested by core_tb and riscv-tests. This checks that
//      loads and stores reach the right device and bring back its data.
//***********************************************************
`timescale 1ns / 1ns

module soc_tb;
	localparam IMAGE_BYTES = 4096;           // more than the program needs, a multiple of 4
	localparam SETTINGS    = 200;            // switch settings to try

	logic clk = 1;
	logic reset = 1;
	logic [7:0] switches = 8'h3C;
	logic [7:0] leds;
	integer checks = 0, errors = 0;
	string hex;
	logic [7:0] image [0:IMAGE_BYTES-1];

	soc_top soc (
		.clock(clk),
		.reset(reset),
		.switches_ip(switches),
		.leds_op(leds),
		.uart_rx_ip(1'b1),                   // nothing is sent to it: the wire rests at 1
		.uart_tx_op()
	);

	always #1 clk <= ~clk;

	// The register file as an array, so checks can index it
	logic [31:0] R [1:31];
	genvar gi;
	generate
		for (gi = 1; gi < 32; gi = gi + 1) begin : reg_probe
			assign R[gi] = soc.core_proc.InstructionDecode_Module.register_file.RF[gi].RF.data_op;
		end
	endgenerate

	// === also fails if a value is unknown (x)
	task check(input string name, input logic [31:0] actual, input logic [31:0] expected);
		begin
			checks = checks + 1;
			if (actual !== expected) begin
				errors = errors + 1;
				$display("FAIL  %s = 0x%08h  (expected 0x%08h)", name, actual, expected);
			end
		end
	endtask

	initial begin
		if (!$value$plusargs("hex=%s", hex)) begin
			$display("ERROR no +hex=<file>");
			$finish;
		end
		if ($test$plusargs("vcd")) begin
			$dumpfile("soc_tb.vcd");
			$dumpvars(0, soc_tb);
		end
		#1;                                    // after the memories zero themselves
		for (int i = 0; i < IMAGE_BYTES; i++) image[i] = 8'h00;
		$readmemh(hex, image);
		for (int i = 0; i < IMAGE_BYTES; i += 4) begin   // the memories hold one word per row
			soc.InstructionMemory.instr_RAM[i/4] = {image[i+3], image[i+2], image[i+1], image[i]};
			soc.MainMemory.data_RAM[i/4]         = {image[i+3], image[i+2], image[i+1], image[i]};
		end
		repeat (4) @(negedge clk);
		check("LEDs during reset", leds, 0);
		reset = 1'b0;                          // never change reset on a posedge

		// Part 1: long enough for everything before the loop
		repeat (100) @(negedge clk);
		check("RAM load",                    R[3],  32'h155);
		check("LED load after a RAM load",   R[4],  32'hAA);
		check("RAM load after an LED load",  R[5],  32'h155);
		check("switch load",                 R[6],  32'h3C);
		check("timer, two loads apart",      R[9],  1);
		check("MTIMECMP low after reset",    R[14], 32'hFFFFFFFF);
		check("empty address",               R[10], 0);
		check("RAM word 0 unchanged",        R[11], {image[3], image[2], image[1], image[0]});
		check("LEDs after ignored stores",   R[13], 32'hAA);
		check("device load then store",      R[16], 32'hAA);
		check("device load-use",             R[17], 32'h3D);
		check("timer store then load",       R[23], 32'hAA);
		check("timer interrupt, too early",  soc.timer_irq, 0);

		// Part 2: the LEDs follow the switches
		check("LEDs copy the switches", leds, switches);
		for (int k = 0; k < SETTINGS; k++) begin
			switches = $urandom;
			repeat (20) @(negedge clk);
			check("LEDs copy the switches", leds, switches);
		end

		// By now the timer is far past 0x200
		check("timer interrupt",             soc.timer_irq, 1);

		$display("RESULT checks=%0d errors=%0d", checks, errors);
		$finish;
	end
endmodule
