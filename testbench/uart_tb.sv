//***********************************************************
//  Module:     uart_tb
//  Functionality:
//      Makes random loads and stores to uart.sv in every cycle, and compares its registers and
//      its answers with a model. At the other end of the wires, a second uart_tx sends it
//      bytes and a second uart_rx reads what it sends.
//      The model takes tx_busy and rx_done from inside uart.sv, so it knows the exact cycle.
//      Build and run it with:  python tests/soc/run.py uart
//***********************************************************
`timescale 1ns / 1ns
import CORE_PKG::*;

module uart_tb;
	localparam ROUNDS = 150;            // each one uses new settings
	localparam CYCLES = 2500;           // per round

	logic clk = 0, reset = 1;
	logic req = 0, sel = 0;
	load_store_func_code op = LW;
	logic [31:0] addr = 0, wdata = 0, rdata;
	logic to_uart, from_uart, irq;

	// The other end
	logic send = 0, sending, got, got_bad, wrong_parity = 0;
	logic [7:0] send_byte = 0, got_byte;

	// The model
	logic [15:0] m_baud = 434;
	logic [3:0]  m_ctrl = 0;
	logic [7:0]  m_data = 0;
	logic m_valid = 0, m_overrun = 0, m_parity = 0;
	logic [7:0] tx_expected [$];
	logic [8:0] rx_expected [$];        // {wrong parity, byte}

	integer checks = 0, errors = 0;

	uart dut (.clock(clk), .reset(reset), .req_ip(req), .operator_ip(op), .addr_ip(addr),
		.wdata_ip(wdata), .uart_sel_ip(sel), .rdata_op(rdata),
		.rx_ip(to_uart), .tx_op(from_uart), .uart_irq_op(irq));

	uart_tx far_tx (.clock(clk), .reset(reset), .start_ip(send), .data_ip(send_byte),
		.clks_per_bit_ip(m_baud), .parity_en_ip(m_ctrl[1]), .parity_odd_ip(m_ctrl[2] ^ wrong_parity),
		.two_stop_ip(m_ctrl[3]), .tx_op(to_uart), .busy_op(sending));

	uart_rx far_rx (.clock(clk), .reset(reset), .rx_ip(from_uart), .clks_per_bit_ip(m_baud),
		.parity_en_ip(m_ctrl[1]), .parity_odd_ip(m_ctrl[2]),
		.data_op(got_byte), .valid_op(got), .parity_err_op(got_bad));

	always #5 clk = ~clk;

	task check(input string name, input logic [31:0] actual, input logic [31:0] expected);
		begin
			checks++;
			if (actual !== expected) begin
				errors++;
				if (errors <= 5) $display("FAIL  at %0t: %s = 0x%0h (expected 0x%0h)", $time, name, actual, expected);
				if (errors == 200) begin
					$display("RESULT checks=%0d errors=%0d", checks, errors);
					$finish;
				end
			end
		end
	endtask

	always @(negedge clk) if (!reset && got === 1) begin
		if (tx_expected.size() == 0) check("a byte nobody stored", 1, 0);
		else check("byte on the TX wire", {got_bad, got_byte}, tx_expected.pop_front());
	end

	// One clock cycle: work out what must happen, let it happen, then compare
	logic load, store, take;
	logic [31:0] want;
	task cycle;
		begin
			#1;
			load  = req && sel && !(op == SW || op == SH || op == SB);
			store = req && sel && op == SW;
			take  = load && addr[11:0] == 12'h000;
			case (addr[11:0])
				12'h000: want = m_valid ? m_data : 0;
				12'h004: want = {m_parity, !dut.tx_busy, m_overrun, m_valid, dut.tx_busy};
				12'h008: want = m_ctrl;
				12'h00C: want = m_baud;
				default: want = 0;
			endcase

			if (send && !sending) rx_expected.push_back({m_ctrl[1] & wrong_parity, send_byte});
			if (store && addr[11:0] == 12'h000 && !dut.tx_busy) tx_expected.push_back(wdata[7:0]);
			if (store && addr[11:0] == 12'h004) begin
				if (wdata[2]) m_overrun = 0;
				if (wdata[4]) m_parity  = 0;
			end
			if (dut.rx_done === 1) begin
				if (rx_expected.size() == 0) check("a byte nobody sent", 1, 0);
				else check("byte from the RX wire", {dut.rx_byte_bad, dut.rx_byte}, rx_expected.pop_front());
				if (!m_valid || take) begin
					m_data = dut.rx_byte; m_valid = 1;
					if (dut.rx_byte_bad) m_parity = 1;
				end
				else m_overrun = 1;
			end
			else if (take) m_valid = 0;
			if (store && addr[11:0] == 12'h008) m_ctrl = wdata[3:0];
			if (store && addr[11:0] == 12'h00C) m_baud = wdata[15:0];

			@(negedge clk);
			if (load) check("load", rdata, want);
			check("flags", {dut.rx_valid, dut.rx_overrun, dut.parity_err}, {m_valid, m_overrun, m_parity});
			check("settings", {dut.ctrl, dut.baud}, {m_ctrl, m_baud});
			check("interrupt", irq, m_valid && m_ctrl[0]);
		end
	endtask

	task store_word(input logic [11:0] offset, input logic [31:0] value);
		begin
			req = 1; sel = 1; op = SW; addr = {20'h10000, offset}; wdata = value;
			cycle;
			req = 0;
		end
	endtask

	bit quiet;
	int pick;
	initial begin
		if ($test$plusargs("vcd")) begin $dumpfile("uart_tb.vcd"); $dumpvars(0, uart_tb); end
		repeat (3) @(negedge clk);
		reset = 0;
		for (int i = 0; i < ROUNDS; i++) begin
			// Settings may only change when nothing is being sent, either way
			req = 0; send = 0;
			repeat (3) cycle;
			while (sending || dut.tx_busy) cycle;
			repeat (60) cycle;
			store_word(12'h00C, 16 + $urandom % 20);
			store_word(12'h008, $urandom % 16);

			quiet = i % 2;      // half the rounds rarely touch the UART, so bytes pile up
			repeat (CYCLES) begin
				pick = $urandom % 16;
				addr = {20'h10000, 12'(pick < 5 ? 0 : pick < 11 ? 4 : $urandom % 16)};
				op = load_store_func_code'(1 + $urandom % 8);
				req = $urandom % 3 != 0;
				sel = $urandom % 4 != 0;
				wdata = $urandom;
				if (quiet && $urandom % 40 != 0 && !dut.rx_done) sel = 0;
				if (req && sel && op == SW && (addr[11:0] == 8 || addr[11:0] == 12)) addr[11:0] = 4;
				send = !sending && $urandom % 4 == 0;
				send_byte = $urandom;
				wrong_parity = $urandom % 6 == 0;
				cycle;
			end
		end
		req = 0; send = 0;
		repeat (1000) cycle;
		check("bytes never sent", tx_expected.size(), 0);
		check("bytes never received", rx_expected.size(), 0);
		$display("RESULT checks=%0d errors=%0d", checks, errors);
		$finish;
	end
endmodule
