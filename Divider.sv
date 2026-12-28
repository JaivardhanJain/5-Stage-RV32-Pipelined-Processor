//***********************************************************
//  Jaivardhan Jain
//  RISCV Processor System Verilog Behavioral Model
//
//  Module:     Divider
//  Functionality:
//      DIV, DIVU, REM and REMU. Works like long division by hand, in binary:
//      one bit of the quotient per cycle, so 32 cycles of work.
//
//      Each step:  1. shift the next dividend bit into the remainder
//                  2. does the divisor fit?  yes: subtract it, quotient bit = 1
//                                            no:  leave it,    quotient bit = 0
//
//      Example, 7 / 2 with 4 bits (0111 / 0010):
//        bring down 0:  remainder 0   2 doesn't fit   quotient 0
//        bring down 1:  remainder 1   2 doesn't fit   quotient 00
//        bring down 1:  remainder 3   fits, leaves 1  quotient 001
//        bring down 1:  remainder 3   fits, leaves 1  quotient 0011
//                                                     = 3, remainder 1
//
//      The steps only work on positive numbers. Signed divides remove the signs
//      first and put them back at the end.
//***********************************************************
module Divider (
  input logic clock,
  input logic reset,

  input logic start_ip,              // a divide is in EX. Stays 1 until the divide leaves EX
  input logic is_signed_ip,          // DIV, REM = 1    DIVU, REMU = 0
  input logic is_rem_ip,             // REM, REMU = 1   DIV, DIVU = 0
  input logic [31:0] dividend_ip,    // rs1, after forwarding. Only valid in the first cycle
  input logic [31:0] divisor_ip,     // rs2, after forwarding. Only valid in the first cycle

  output logic done_op,              // result_op is ready in this cycle
  output logic [31:0] result_op
);

  // IDLE: waiting. Saves the operands when a divide arrives
  // RUN:  32 cycles, one quotient bit each
  // DONE: result is ready for one cycle, and the divide leaves EX
  typedef enum logic [1:0] {IDLE, RUN, DONE} div_state;
  div_state state;

  logic [5:0]  count;         // steps finished so far
  logic [31:0] quotient;      // starts as the dividend. Its bits leave from the top
                              // while the quotient bits enter at the bottom
  logic [31:0] remainder;
  logic [31:0] divisor;       // saved divisor, without its sign
  logic negate_quotient;      // put a minus sign on the quotient at the end?
  logic negate_remainder;     // put a minus sign on the remainder at the end?

  logic dividend_negative, divisor_negative;
  logic [31:0] abs_dividend, abs_divisor;

  assign dividend_negative = is_signed_ip && dividend_ip[31];
  assign divisor_negative  = is_signed_ip && divisor_ip[31]; 
  assign abs_dividend      = dividend_negative ? -dividend_ip : dividend_ip;
  assign abs_divisor       = divisor_negative  ? -divisor_ip  : divisor_ip; 

  logic [32:0] shifted;
  logic fits;

  assign shifted = {remainder, quotient[31]};
  assign fits    = shifted >= divisor ? 1'b1 : 1'b0; 

  always_ff @(posedge clock) begin
    if (reset) begin
      state <= IDLE;
    end
    else begin
      case (state)
        IDLE: begin
          if (start_ip) begin
            // Save everything now: forwarding moves on after this cycle, so the
            // operands are only valid here.
            quotient  <= abs_dividend;   // its bits leave from the top, one per step
            divisor   <= abs_divisor;
            remainder <= 32'b0;
            count     <= 6'd0;

            // Signs to put back at the end.
            // Quotient: negative when exactly one operand is negative. Not for a divisor
            // of 0: the steps already give all 1s (-1), the answer RISC-V asks for.
            // Remainder: takes the sign of the dividend.
            negate_quotient  <= (dividend_negative != divisor_negative) && (divisor_ip != 32'b0);
            negate_remainder <= dividend_negative;

            state <= RUN;
          end
        end

        RUN: begin
          // One step of long division.
          // If the divisor fits, subtract it. The result always fits back into 32 bits:
          // it is smaller than the divisor, or, for a divisor of 0, it is just the
          // dividend bits brought in so far.
          remainder <= fits ? shifted - divisor : shifted[31:0];

          // Drop the top bit (shifted has just used it) and bring in the answer bit.
          quotient  <= {quotient[30:0], fits};

          // count is 0 in the first step, so it is 31 in the 32nd and last one.
          count <= count + 1;
          if (count == 6'd31) state <= DONE;
        end

        DONE: begin
          state <= IDLE;
        end

        default: state <= IDLE;
      endcase
    end
  end

  //~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  // TODO (e): outputs
  //   done_op:   are we in DONE?
  //   result_op: the remainder or the quotient (is_rem_ip), negated if its flag is set
  //~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  assign done_op   = state == DONE;
  assign result_op = is_rem_ip ? (negate_remainder ? -remainder : remainder) : (negate_quotient ? -quotient : quotient);

endmodule
