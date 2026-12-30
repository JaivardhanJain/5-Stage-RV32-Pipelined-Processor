//***********************************************************
//  Module:     decoder_checks, led_checks, timer_checks, uart_tx_checks, uart_rx_checks, uart_checks
//  Functionality:
//      Assertions and coverage for the SoC's devices. See core_checks.sv for how to read them.
//      Run it with:  python tests/checks/run.py
//***********************************************************
import CORE_PKG::*;

`define RULE(name, rule) \
	name: assert property (@(posedge clock) disable iff (reset !== 1'b0) rule) \
		else $error(`"RULE name`");

module decoder_checks (
	input logic clock, reset, req,
	input load_store_func_code operator,
	input logic ram_sel, uart_sel, timer_sel, led_sel,
	input logic [31:0] ram_rdata, uart_rdata, timer_rdata, led_rdata, rdata
);
	logic [3:0] sel;
	assign sel = {ram_sel, uart_sel, timer_sel, led_sel};
	logic store;
	assign store = operator == SW || operator == SH || operator == SB;

	`RULE(at_most_one_select, $onehot0(sel))
	// The answer comes a cycle later, from the device that was chosen, not the one chosen now
	`RULE(answer_from_ram,    req && ram_sel   |=> rdata === ram_rdata)
	`RULE(answer_from_uart,   req && uart_sel  |=> rdata === uart_rdata)
	`RULE(answer_from_timer,  req && timer_sel |=> rdata === timer_rdata)
	`RULE(answer_from_led,    req && led_sel   |=> rdata === led_rdata)
	`RULE(empty_reads_zero,   req && sel == 0  |=> rdata === 0)

	covergroup accesses @(posedge clock iff !reset);
		option.per_instance = 1;
		device: coverpoint {req, store, sel} {
			bins ram_load    = {6'b10_1000};
			bins ram_store   = {6'b11_1000};
			bins uart_load   = {6'b10_0100};
			bins uart_store  = {6'b11_0100};
			bins timer_load  = {6'b10_0010};
			bins timer_store = {6'b11_0010};
			bins led_load    = {6'b10_0001};
			bins led_store   = {6'b11_0001};
			bins empty_load  = {6'b10_0000};
			bins empty_store = {6'b11_0000};
		}
		// Loads from different devices in a row: the case that needs the saved choice
		back_to_back: coverpoint {req, store, sel} {
			bins ram_then_led = (6'b10_1000 => 6'b10_0001);
			bins led_then_ram = (6'b10_0001 => 6'b10_1000);
		}
	endgroup
	accesses cov_accesses = new;
endmodule

module led_checks (
	input logic clock, reset, write_leds,
	input logic [7:0] leds
);
	`RULE(leds_change_only_by_store, !write_leds |=> $stable(leds))
endmodule

module timer_checks (
	input logic clock, reset, write_en,
	input logic [63:0] mtime
);
	`RULE(timer_counts, !write_en |=> mtime == $past(mtime) + 1)
endmodule

module uart_tx_checks (
	input logic clock, reset, start, idle, bit_done, tx, busy,
	input logic parity_en, parity_odd, two_stop
);
	`RULE(idle_wire_is_high,  idle |=> tx)
	`RULE(start_bit_is_sent,  idle && start |=> busy ##1 !tx)
	// Every bit is held for its full time. tx follows the state one cycle later, so the bit
	// before must have finished, or the byte must have started, two cycles ago
	`RULE(wire_changes_only_between_bits, $changed(tx) |-> $past(bit_done || (idle && start), 2))

	covergroup settings @(posedge clock iff (!reset && idle && start));
		option.per_instance = 1;
		mix: coverpoint {parity_en, parity_odd, two_stop} {
			bins none_1stop      = {3'b000};
			bins none_2stop      = {3'b001};
			bins none_odd_1stop  = {3'b010};
			bins none_odd_2stop  = {3'b011};
			bins even_1stop      = {3'b100};
			bins even_2stop      = {3'b101};
			bins odd_1stop       = {3'b110};
			bins odd_2stop       = {3'b111};
		}
	endgroup
	settings cov_settings = new;
endmodule

module uart_rx_checks (
	input logic clock, reset, valid, parity_err, bit_done, in_start, in_stop, rx
);
	`RULE(valid_is_one_cycle,      valid |=> !valid)
	`RULE(parity_err_needs_valid,  parity_err |-> valid)
	`RULE(byte_needs_a_stop_bit,   valid |-> $past(in_stop && bit_done && rx))

	covergroup frames @(posedge clock iff (!reset && bit_done));
		option.per_instance = 1;
		what: coverpoint {in_start, in_stop, rx} {
			bins real_start = {3'b100};
			bins noise      = {3'b101};
			bins good_stop  = {3'b011};
			bins bad_stop   = {3'b010};
		}
	endgroup
	frames cov_frames = new;
endmodule

module uart_checks (
	input logic clock, reset, read_data, write_en, tx_start, tx_busy,
	input logic [11:0] offset,
	input logic [31:0] wdata,
	input logic rx_done, rx_byte_bad, rx_valid, rx_overrun, parity_err
);
	`RULE(byte_leaves_only_by_load, $fell(rx_valid) |-> $past(read_data))
	// An error is remembered until the program clears it
	`RULE(overrun_stays, rx_overrun && !(write_en && offset == 12'h004 && wdata[2]) |=> rx_overrun)
	`RULE(parity_stays,  parity_err && !(write_en && offset == 12'h004 && wdata[4]) |=> parity_err)

	covergroup events @(posedge clock iff !reset);
		option.per_instance = 1;
		arrival: coverpoint {rx_done, rx_valid, read_data} {
			bins into_empty    = {3'b100, 3'b101};
			bins overrun       = {3'b110};
			bins while_taken   = {3'b111};      // the old byte is read in the same cycle
		}
		bad_parity:   coverpoint (rx_done && rx_byte_bad)  { bins seen = {1}; }
		sent_busy:    coverpoint (tx_start && tx_busy)     { bins lost = {1}; }
		read_empty:   coverpoint (read_data && !rx_valid)  { bins seen = {1}; }
		clear_and_set: coverpoint (write_en && offset == 12'h004 && wdata[2] && rx_done && rx_valid)
			{ bins same_cycle = {1}; }
	endgroup
	events cov_events = new;
endmodule

bind decoder decoder_checks checks (
	.clock(clock), .reset(reset), .req(req_ip), .operator(soc_top.dmem_operator),
	.ram_sel(ram_sel_op), .uart_sel(uart_sel_op), .timer_sel(timer_sel_op), .led_sel(led_sel_op),
	.ram_rdata(ram_rdata_ip), .uart_rdata(uart_rdata_ip), .timer_rdata(timer_rdata_ip),
	.led_rdata(led_rdata_ip), .rdata(rdata_op)
);

bind led led_checks checks (
	.clock(clock), .reset(reset), .leds(leds_op),
	.write_leds(req_ip && led_sel_ip && operator_ip == SW && addr_ip[11:0] == 12'h000)
);

bind timer timer_checks checks (
	.clock(clock), .reset(reset), .write_en(write_en), .mtime(mtime)
);

bind uart_tx uart_tx_checks checks (
	.clock(clock), .reset(reset), .start(start_ip), .idle(state == IDLE), .bit_done(bit_done),
	.tx(tx_op), .busy(busy_op),
	.parity_en(parity_en_ip), .parity_odd(parity_odd_ip), .two_stop(two_stop_ip)
);

bind uart_rx uart_rx_checks checks (
	.clock(clock), .reset(reset), .valid(valid_op), .parity_err(parity_err_op), .bit_done(bit_done),
	.in_start(state == START), .in_stop(state == STOP), .rx(rx_sync)
);

bind uart uart_checks checks (
	.clock(clock), .reset(reset), .read_data(read_data), .write_en(write_en),
	.tx_start(tx_start), .tx_busy(tx_busy), .offset(addr_ip[11:0]), .wdata(wdata_ip),
	.rx_done(rx_done), .rx_byte_bad(rx_byte_bad), .rx_valid(rx_valid),
	.rx_overrun(rx_overrun), .parity_err(parity_err)
);
