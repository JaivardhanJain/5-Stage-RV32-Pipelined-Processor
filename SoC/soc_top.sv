import CORE_PKG::*;

// The whole chip: the core, its two memories, the address decoder and the devices.
// It only creates them and connects them. The addresses are in docs/MEMORY_MAP.md.
module soc_top (
    input logic clock,
    input logic reset,

    // ports to the board
    input logic [7:0] switches_ip,
    output logic [7:0] leds_op,

    // serial wires. They rest at 1
    input logic uart_rx_ip,             // from the computer
    output logic uart_tx_op             // to the computer
);

    localparam MEM_BYTES = 65536;       // 64 KB for each memory

    // Instruction side: core <-> Instr_Mem
    logic imem_req, imem_valid;
    logic [31:0] imem_addr, imem_data;

    // Data side: core <-> RAM and devices. All of them see the same address, store data and
    // operator. Each one acts only when dmem_req and its own select are both 1.
    logic dmem_req, dmem_gnt;
    load_store_func_code dmem_operator;
    logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;

    // From the decoder: which device the address belongs to
    logic ram_sel, uart_sel, timer_sel, led_sel;

    // Read data from each device. The decoder passes one of them on as dmem_rdata
    logic [31:0] ram_rdata, uart_rdata, timer_rdata, led_rdata;

    logic uart_irq, timer_irq;          // unused until the core has interrupts (step 5)

    Core core_proc (
        .clock(clock),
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

    // Instructions come only from this memory, so fetches do not need the decoder
    Instr_Mem #(.PARAM_MEM_length(MEM_BYTES)) InstructionMemory (
        .clock(clock),
        .mem_en(1'b1),
        .instr_req_ip(imem_req),
        .instr_addr_ip(imem_addr),
        .instr_valid_op(imem_valid),
        .instr_data_op(imem_data)
    );

    // DRAM has no select input, so its request is combined with the select here
    DRAM #(.PARAM_MEM_length(MEM_BYTES)) MainMemory (
        .clock(clock),
        .mem_en(1'b1),
        .data_req_ip(dmem_req && ram_sel),
        .data_addr_ip(dmem_addr),
        .wdata_ip(dmem_wdata),
        .lsu_operator(dmem_operator),
        .mem_gnt_op(dmem_gnt),
        .load_data_op(ram_rdata)
    );

    decoder AddressDecoder (
        .clock(clock),
        .reset(reset),
        .addr_ip(dmem_addr),
        .req_ip(dmem_req),

        .uart_rdata_ip(uart_rdata),
        .timer_rdata_ip(timer_rdata),
        .ram_rdata_ip(ram_rdata),
        .led_rdata_ip(led_rdata),

        .uart_sel_op(uart_sel),
        .timer_sel_op(timer_sel),
        .ram_sel_op(ram_sel),
        .led_sel_op(led_sel),

        .rdata_op(dmem_rdata)
    );

    // RESET_BAUD stays at 434, which is 115200 baud with a 50 MHz clock
    uart Uart (
        .clock(clock),
        .reset(reset),
        .addr_ip(dmem_addr),
        .wdata_ip(dmem_wdata),
        .req_ip(dmem_req),
        .operator_ip(dmem_operator),
        .uart_sel_ip(uart_sel),
        .rx_ip(uart_rx_ip),
        .tx_op(uart_tx_op),
        .uart_irq_op(uart_irq),
        .rdata_op(uart_rdata)
    );

    timer Timer (
        .clock(clock),
        .reset(reset),
        .addr_ip(dmem_addr),
        .wdata_ip(dmem_wdata),
        .req_ip(dmem_req),
        .operator_ip(dmem_operator),
        .timer_sel_ip(timer_sel),
        .timer_irq_op(timer_irq),
        .rdata_op(timer_rdata)
    );

    led LedsAndSwitches (
        .clock(clock),
        .reset(reset),
        .addr_ip(dmem_addr),
        .wdata_ip(dmem_wdata),
        .req_ip(dmem_req),
        .operator_ip(dmem_operator),
        .led_sel_ip(led_sel),
        .switches_ip(switches_ip),
        .leds_op(leds_op),
        .rdata_op(led_rdata)
    );

endmodule
