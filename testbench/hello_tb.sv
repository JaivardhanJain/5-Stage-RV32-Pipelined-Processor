//***********************************************************
//  Module:     hello_tb
//  Functionality:
//      Runs tests/soc/hello.s, or the C firmware if FIRMWARE is 1, on the whole SoC. Either
//      must print "hello", then send back every byte it is given. Another uart_tx and uart_rx
//      play the part of the computer.
//      Build and run it with:  python tests/soc/run.py hello firmware
//***********************************************************
`timescale 1ns / 1ns

module hello_tb #(parameter FIRMWARE = 0);
	localparam IMAGE_BYTES = 4096;           // more than the program needs, a multiple of 4
	localparam ECHOES      = 300;
	localparam BAUD        = 16;             // hello.s sets the same, see defparam for the firmware

	logic clk = 1, reset = 1;
	logic to_soc, from_soc;
	logic send = 0, sending, got, got_bad;
	logic [7:0] send_byte = 0, got_byte;
	logic [7:0] expected [$];
	string message = "hello\n";
	string hex;
	logic [7:0] image [0:IMAGE_BYTES-1];
	integer checks = 0, errors = 0;

	soc_top soc (.clock(clk), .reset(reset), .switches_ip(8'h00), .leds_op(),
		.uart_rx_ip(to_soc), .uart_tx_op(from_soc));

	// The firmware keeps the baud rate from reset. 115200 would take too long to simulate
	defparam soc.Uart.RESET_BAUD = FIRMWARE ? BAUD : 434;

	uart_tx far_tx (.clock(clk), .reset(reset), .start_ip(send), .data_ip(send_byte),
		.clks_per_bit_ip(16'(BAUD)), .parity_en_ip(1'b0), .parity_odd_ip(1'b0), .two_stop_ip(1'b0),
		.tx_op(to_soc), .busy_op(sending));

	uart_rx far_rx (.clock(clk), .reset(reset), .rx_ip(from_soc), .clks_per_bit_ip(16'(BAUD)),
		.parity_en_ip(1'b0), .parity_odd_ip(1'b0),
		.data_op(got_byte), .valid_op(got), .parity_err_op(got_bad));

	always #1 clk <= ~clk;

	task check(input string name, input logic [31:0] actual, input logic [31:0] want);
		begin
			checks++;
			if (actual !== want) begin
				errors++;
				if (errors <= 5) $display("FAIL  %s = 0x%0h  (expected 0x%0h)", name, actual, want);
			end
		end
	endtask

	always @(negedge clk) if (!reset && got === 1) begin
		if (expected.size() == 0) check("a byte that should not be sent", 1, 0);
		else check("byte from the SoC", got_byte, expected.pop_front());
	end

	initial begin
		if (!$value$plusargs("hex=%s", hex)) begin
			$display("ERROR no +hex=<file>");
			$finish;
		end
		if ($test$plusargs("vcd")) begin $dumpfile("hello_tb.vcd"); $dumpvars(0, hello_tb); end
		#1;                                    // after the memories zero themselves
		for (int i = 0; i < IMAGE_BYTES; i++) image[i] = 8'h00;
		$readmemh(hex, image);
		for (int i = 0; i < IMAGE_BYTES; i += 4) begin
			soc.InstructionMemory.instr_RAM[i/4] = {image[i+3], image[i+2], image[i+1], image[i]};
			soc.MainMemory.data_RAM[i/4]         = {image[i+3], image[i+2], image[i+1], image[i]};
		end
		for (int i = 0; i < message.len(); i++) expected.push_back(message[i]);
		repeat (4) @(negedge clk);
		reset = 1'b0;                          // never change reset on a posedge

		repeat (2500) @(negedge clk);          // 6 characters of 160 cycles, with room to spare
		check("characters of hello not printed", expected.size(), 0);
		if (FIRMWARE) check("sp is in the top 4 KB of RAM",
			(soc.core_proc.InstructionDecode_Module.register_file.RF[2].RF.data_op - 1) >> 12, 15);
		else begin
			check("BAUD after reset",   soc.core_proc.InstructionDecode_Module.register_file.RF[5].RF.data_op, 434);
			check("STATUS after reset", soc.core_proc.InstructionDecode_Module.register_file.RF[6].RF.data_op, 8);
		end

		for (int i = 0; i < ECHOES; i++) begin
			send_byte = $urandom;
			expected.push_back(send_byte);
			send = 1; @(negedge clk); send = 0;
			while (sending) @(negedge clk);
			repeat ($urandom % 40) @(negedge clk);
		end
		repeat (2000) @(negedge clk);
		check("bytes not sent back", expected.size(), 0);
		$display("RESULT checks=%0d errors=%0d", checks, errors);
		$finish;
	end
endmodule
