//***********************************************************
//  Jaivardhan Jain
//  RISCV Processor System Verilog Behavioral Model
//
//  Module:     Branch_Predictor
//  Functionality:
//      Guesses, in IF, whether the instruction at pc_ip will jump and where to.
//      EX reports the real answer later, and the tables learn from it.
//
//      Two tables:
//        BTB       64 entries   WHERE does this instruction go?
//        BHT       256 x 2-bit  is this branch USUALLY taken?
//                               0,1 = predict not taken   2,3 = predict taken
//
//      A wrong guess only costs cycles, never correctness, because EX checks
//      every guess.
//***********************************************************
import CORE_PKG::*;

module Branch_Predictor (
  input logic clock,
  input logic reset,

  // Lookup, from IF. Combinational: the guess is needed in the same cycle.
  input logic [31:0] pc_ip,                 // PC of the instruction in IF
  output logic pred_taken_op,               // 1 = fetch from pred_target_op next
  output logic [31:0] pred_target_op,       // only meaningful when pred_taken_op is 1

  // I/o for gshare
  output logic [7:0] pred_bht_idx_op, // row used for this guess (result of XOR)
  input logic [7:0] update_bht_idx_ip, // row used for guess's update 

  // Update, from EX, once the real answer is known
  input logic update_en_ip,                 // a branch or jump is in EX this cycle
  input logic update_is_branch_ip,          // 1 = conditional branch, 0 = JAL/JALR
  input logic update_taken_ip,              // did it really jump?
  input logic [31:0] update_pc_ip,          // PC of that instruction
  input logic [31:0] update_target_ip       // where it really jumps to
);

  localparam BTB_ENTRIES = 64;
  localparam BHT_ENTRIES = 256;

  //~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  // Storage
  //~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  // One BTB entry is btb_valid[i], btb_is_branch[i], btb_tag[i] and btb_target[i]
  logic        btb_valid     [0:BTB_ENTRIES-1];
  logic        btb_is_branch [0:BTB_ENTRIES-1];
  logic [23:0] btb_tag       [0:BTB_ENTRIES-1];
  logic [31:0] btb_target    [0:BTB_ENTRIES-1];          

  logic [1:0]  bht           [0:BHT_ENTRIES-1];
  logic [7:0] ghr;

  logic [5:0]  lookup_btb_idx, update_btb_idx; //btb index and update
  logic [7:0]  lookup_bht_idx, update_bht_idx; //bht index and update
  logic [23:0] lookup_tag,     update_tag;

  assign lookup_btb_idx  = pc_ip[7:2];
  assign lookup_bht_idx  = ghr ^ pc_ip[9:2];
  assign pred_bht_idx_op = lookup_bht_idx;
  assign lookup_tag      = pc_ip[31:8];

  assign update_btb_idx = update_pc_ip[7:2];
  assign update_bht_idx = update_bht_idx_ip;
  assign update_tag     = update_pc_ip[31:8];

  logic btb_hit; // entry is valid and tag == this PC's tag

  assign btb_hit        = btb_valid[lookup_btb_idx] && (btb_tag[lookup_btb_idx] == lookup_tag); 
  assign pred_taken_op  = btb_hit && (!btb_is_branch[lookup_btb_idx] || bht[lookup_bht_idx][1]);
  assign pred_target_op = btb_target[lookup_btb_idx];

  //~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  // Learning from EX stage
  //~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  always_ff @(posedge clock) begin
    if (reset == 1'b1) begin
      ghr <= 8'b0;
      for (int i = 0; i < BTB_ENTRIES; i++) begin
        btb_valid[i] <= 1'b0;
      end

      for(int i = 0; i < BHT_ENTRIES; i++) begin
        bht[i] <= 2'b10;
      end

    end
    else if (update_en_ip) begin
      if (update_is_branch_ip) begin
        if (update_taken_ip) begin
          ghr <= {ghr[6:0], 1'b1};
          bht[update_bht_idx] <= bht[update_bht_idx] == 3 ? 3 : bht[update_bht_idx] + 1;
          btb_valid[update_btb_idx]     <= 1'b1;
          btb_is_branch[update_btb_idx] <= 1'b1;
          btb_tag[update_btb_idx]       <= update_tag;
          btb_target[update_btb_idx]    <= update_target_ip; 
        end
        else begin
          ghr <= {ghr[6:0], 1'b0};
          bht[update_bht_idx] <= bht[update_bht_idx] == 0 ? 0 : bht[update_bht_idx] - 1;
        end
      end
      else begin
        if (update_taken_ip) begin
          btb_valid[update_btb_idx]     <= 1'b1;
          btb_is_branch[update_btb_idx] <= 1'b0;
          btb_tag[update_btb_idx]       <= update_tag;
          btb_target[update_btb_idx]    <= update_target_ip; 
        end
      end
    end
  end
endmodule
