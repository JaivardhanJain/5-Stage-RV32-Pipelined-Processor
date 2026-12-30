//***********************************************************
//  Module:     uart_tx_tb
//  Functionality:
//      Sends random bytes with uart_tx and checks the wire and busy_op in every cycle,
//      with every mix of parity and stop bits. While a byte is going out, all the inputs
//      change at random, which must not affect it.
//      Build and run it with:  python tests/soc/run.py uart_tx
//***********************************************************
`timescale 1ns / 1ns

module uart_tx_tb;
	localparam BYTES = 4000;

	logic clk = 0, reset = 1;
	logic start = 0, parity_en = 0, parity_odd = 0, two_stop = 0;
	logic [7:0]  data = 0;
	logic [15:0] clks_per_bit = 16;
	logic tx, busy;
	integer checks = 0, errors = 0;

	uart_tx dut (.clock(clk), .reset(reset), .start_ip(start), .data_ip(data),
		.clks_per_bit_ip(clks_per_bit), .parity_en_ip(parity_en), .parity_odd_ip(parity_odd),
		.two_stop_ip(two_stop), .tx_op(tx), .busy_op(busy));

	always #1 clk = ~clk;

	task check(input logic want_tx, input logic want_busy);
		begin
			checks++;
			if (tx !== want_tx || busy !== want_busy) begin
				errors++;
				if (errors <= 5) $display("FAIL  at %0t: tx=%b busy=%b (expected %b %b)", $time, tx, busy, want_tx, want_busy);
			end
		end
	endtask

	logic frame [0:12];         // the bits expected on the wire, in order
	logic [7:0] b;
	bit p, o, t;
	int n, len;

	initial begin
		if ($test$plusargs("vcd")) begin $dumpfile("uart_tx_tb.vcd"); $dumpvars(0, uart_tx_tb); end
		repeat (3) @(negedge clk);
		reset = 0;
		repeat (3) @(negedge clk);
		check(1, 0);

		for (int i = 0; i < BYTES; i++) begin
			b = $urandom; p = $urandom; o = $urandom; t = $urandom;
			n = 2 + $urandom % 30;
			if (i < 8) begin {p, o, t} = i; n = 434; end       // every mix at the real speed

			len = 0;
			frame[len++] = 0;
			for (int k = 0; k < 8; k++) frame[len++] = b[k];
			if (p) frame[len++] = (($countones(b) % 2) == 1) ^ o;
			frame[len++] = 1;
			if (t) frame[len++] = 1;

			data = b; clks_per_bit = n; parity_en = p; parity_odd = o; two_stop = t;
			start = 1;
			@(negedge clk);
			check(1, 1);        // busy at once. The wire follows a cycle later, as it is a register

			data = $urandom; clks_per_bit = 1 + $urandom % 50;
			parity_en = $urandom; parity_odd = $urandom; two_stop = $urandom;
			for (int k = 0; k < len * n; k++) begin
				start = (k < len * n - 1) ? $urandom : 0;      // ignored while busy
				@(negedge clk);
				check(frame[k / n], k < len * n - 1);
			end
			repeat ($urandom % 4) begin @(negedge clk); check(1, 0); end
		end
		$display("RESULT checks=%0d errors=%0d", checks, errors);
		$finish;
	end
endmodule
