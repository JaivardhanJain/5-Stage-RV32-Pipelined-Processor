//***********************************************************
//  Module:     uart_rx_tb
//  Functionality:
//      Drives the RX wire the way a real sender would: up to 2% too fast or too slow, and not
//      lined up with our clock. It also adds noise, wrong parity bits and damaged stop bits.
//      Simulated flip-flops never go metastable, so this cannot show that the synchronizer
//      is needed.
//      Build and run it with:  python tests/soc/run.py uart_rx
//***********************************************************
`timescale 1ps / 1ps

module uart_rx_tb;
	localparam FRAMES = 3000;
	localparam CYCLE  = 1000;           // one clock cycle, in ps

	logic clk = 0, reset = 1, rx = 1;
	logic parity_en = 0, parity_odd = 0;
	logic [15:0] clks_per_bit = 16;
	logic [7:0] data;
	logic valid, parity_err;
	integer checks = 0, errors = 0;

	uart_rx dut (.clock(clk), .reset(reset), .rx_ip(rx), .clks_per_bit_ip(clks_per_bit),
		.parity_en_ip(parity_en), .parity_odd_ip(parity_odd),
		.data_op(data), .valid_op(valid), .parity_err_op(parity_err));

	always #(CYCLE / 2) clk = ~clk;

	task fail(input string what);
		begin
			errors++;
			if (errors <= 5) $display("FAIL  at %0t: %s", $time, what);
		end
	endtask

	logic [8:0] expected [$];           // {wrong parity, byte}
	logic [8:0] want;
	always @(negedge clk) if (!reset) begin
		if (valid === 1) begin
			checks++;
			if (expected.size() == 0) fail("a byte nobody sent");
			else begin
				want = expected.pop_front();
				if ({parity_err, data} !== want) fail("wrong byte or parity flag");
			end
		end
		else if (valid !== 0 || parity_err !== 0) fail("parity_err_op without valid_op, or unknown");
	end

	int n, bit_time;
	bit p, o, two_stop, wrong_parity, bad_stop;
	logic [7:0] b;

	initial begin
		if ($test$plusargs("vcd")) begin $dumpfile("uart_rx_tb.vcd"); $dumpvars(0, uart_rx_tb); end
		#(5 * CYCLE + 200) reset = 0;
		#(20 * CYCLE);
		for (int i = 0; i < FRAMES; i++) begin
			n = (i < 6) ? 434 : 16 + $urandom % 40;
			bit_time = n * (980 + $urandom % 41);              // 98% to 102% of a bit
			b = $urandom; p = $urandom; o = $urandom; two_stop = $urandom;
			wrong_parity = ($urandom % 8 == 0);
			bad_stop = ($urandom % 10 == 0);
			clks_per_bit = n; parity_en = p; parity_odd = o;
			#(3 * CYCLE + $urandom % CYCLE);

			if ($urandom % 6 == 0) begin                       // noise, shorter than half a bit
				rx = 0; #(CYCLE + $urandom % (n * 300));
				rx = 1; #(n * 1500);
			end

			if (!bad_stop) expected.push_back({p & wrong_parity, b});
			rx = 0; #bit_time;
			clks_per_bit = 16 + $urandom % 50;                 // must not affect this byte
			parity_en = $urandom; parity_odd = $urandom;
			for (int k = 0; k < 8; k++) begin rx = b[k]; #bit_time; end
			if (p) begin rx = (($countones(b) % 2) == 1) ^ o ^ wrong_parity; #bit_time; end
			rx = !bad_stop; #bit_time;
			rx = 1;
			if (two_stop) #bit_time;
			if (bad_stop) #(2 * bit_time);
			else          #($urandom % (2 * bit_time));
			#(4 * CYCLE);
		end
		#(200 * CYCLE);
		checks++;
		if (expected.size() != 0) fail("some bytes were never received");
		$display("RESULT checks=%0d errors=%0d", checks, errors);
		$finish;
	end
endmodule
