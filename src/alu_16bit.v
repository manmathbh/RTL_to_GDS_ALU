//-----------------------------------------------------------------------------
// alu_16bit : 16-bit, 16-operation ALU with registered inputs and outputs.
//
//   latency     2 clocks (operand register -> ALU -> result register)
//   throughput  1 operation per clock
//   reset       rst_n, active low, asynchronous assert. The integrator must
//               deassert it synchronously to clk (recovery/removal are timed).
//
// Flags
//   zero, negative  derived from result, for every opcode
//   carry           ADD/INC: carry out.  SUB/DEC: borrow (1 when A < B
//                   unsigned).  All other opcodes: 0
//   overflow        two's-complement overflow for ADD/SUB/INC/DEC, otherwise 0
//
// result and flags hold their last value while valid_out is low.
//-----------------------------------------------------------------------------
`default_nettype none

module alu_16bit (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] op_a,
    input  wire [15:0] op_b,
    input  wire [3:0]  opcode,
    input  wire        valid_in,
    output reg  [15:0] result,
    output reg         valid_out,
    output reg         zero,
    output reg         carry,
    output reg         overflow,
    output reg         negative
);

    localparam [3:0] OP_ADD    = 4'h0,
                     OP_SUB    = 4'h1,
                     OP_AND    = 4'h2,
                     OP_OR     = 4'h3,
                     OP_XOR    = 4'h4,
                     OP_NOT    = 4'h5,
                     OP_NAND   = 4'h6,
                     OP_NOR    = 4'h7,
                     OP_SLL    = 4'h8,
                     OP_SRL    = 4'h9,
                     OP_SRA    = 4'hA,
                     OP_SLT    = 4'hB,
                     OP_SLTU   = 4'hC,
                     OP_INC    = 4'hD,
                     OP_DEC    = 4'hE,
                     OP_PASS_A = 4'hF;

    //-------------------------------------------------------------------------
    // Opcode decode, done ahead of the stage 1 registers. The controls reach
    // the datapath straight from flops, which keeps decode logic and its
    // fanout buffering out of the critical path.
    //-------------------------------------------------------------------------
    reg use_b_d, inv_b_d, carry_in_d;       // adder operand control
    reg sel_sum_d, sel_logic_d, sel_shift_d, sel_slt_d, sel_sltu_d;
    reg is_and_d, is_or_d, is_xor_d, is_pass_d, inv_logic_d;
    reg is_sll_d, is_sra_d;
    reg borrow_d;                           // SUB/DEC: carry flag is a borrow

    always @(*) begin
        {use_b_d, inv_b_d, carry_in_d}                              = 3'b000;
        {sel_sum_d, sel_logic_d, sel_shift_d, sel_slt_d, sel_sltu_d} = 5'b00000;
        {is_and_d, is_or_d, is_xor_d, is_pass_d, inv_logic_d}       = 5'b00000;
        {is_sll_d, is_sra_d, borrow_d}                              = 3'b000;
        case (opcode)
            //                          A + B, A + ~B + 1, A + 0 + 1, A + ~0
            OP_ADD:    begin sel_sum_d  = 1'b1; use_b_d = 1'b1; end
            OP_SUB:    begin sel_sum_d  = 1'b1; borrow_d = 1'b1;
                             {use_b_d, inv_b_d, carry_in_d} = 3'b111; end
            OP_INC:    begin sel_sum_d  = 1'b1; carry_in_d = 1'b1; end
            OP_DEC:    begin sel_sum_d  = 1'b1; borrow_d = 1'b1; inv_b_d = 1'b1; end
            OP_SLT:    begin sel_slt_d  = 1'b1;
                             {use_b_d, inv_b_d, carry_in_d} = 3'b111; end
            OP_SLTU:   begin sel_sltu_d = 1'b1;
                             {use_b_d, inv_b_d, carry_in_d} = 3'b111; end
            OP_AND:    begin sel_logic_d = 1'b1; is_and_d  = 1'b1; end
            OP_OR:     begin sel_logic_d = 1'b1; is_or_d   = 1'b1; end
            OP_XOR:    begin sel_logic_d = 1'b1; is_xor_d  = 1'b1; end
            OP_NOT:    begin sel_logic_d = 1'b1; is_pass_d = 1'b1; inv_logic_d = 1'b1; end
            OP_NAND:   begin sel_logic_d = 1'b1; is_and_d  = 1'b1; inv_logic_d = 1'b1; end
            OP_NOR:    begin sel_logic_d = 1'b1; is_or_d   = 1'b1; inv_logic_d = 1'b1; end
            OP_SLL:    begin sel_shift_d = 1'b1; is_sll_d  = 1'b1; end
            OP_SRL:    begin sel_shift_d = 1'b1; end
            OP_SRA:    begin sel_shift_d = 1'b1; is_sra_d  = 1'b1; end
            OP_PASS_A: begin sel_logic_d = 1'b1; is_pass_d = 1'b1; end
            default:   begin sel_logic_d = 1'b1; is_pass_d = 1'b1; end
        endcase
    end

    //-------------------------------------------------------------------------
    // Stage 1: operand and control registers. Loaded only on valid_in, so the
    // datapath does not toggle while idle.
    //-------------------------------------------------------------------------
    reg [15:0] a_q;
    reg [15:0] b_q;
    reg        valid_q;
    reg        use_b, inv_b, carry_in;
    reg        sel_sum, sel_logic, sel_shift, sel_slt, sel_sltu;
    reg        is_and, is_or, is_xor, is_pass, inv_logic;
    reg        is_sll, is_sra;
    reg        borrow;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_q     <= 16'h0000;
            b_q     <= 16'h0000;
            valid_q <= 1'b0;
            {use_b, inv_b, carry_in}                         <= 3'b000;
            {sel_sum, sel_logic, sel_shift, sel_slt, sel_sltu} <= 5'b00000;
            {is_and, is_or, is_xor, is_pass, inv_logic}      <= 5'b00000;
            {is_sll, is_sra, borrow}                         <= 3'b000;
        end else begin
            valid_q <= valid_in;
            if (valid_in) begin
                a_q <= op_a;
                b_q <= op_b;
                {use_b, inv_b, carry_in} <= {use_b_d, inv_b_d, carry_in_d};
                {sel_sum, sel_logic, sel_shift, sel_slt, sel_sltu}
                    <= {sel_sum_d, sel_logic_d, sel_shift_d, sel_slt_d, sel_sltu_d};
                {is_and, is_or, is_xor, is_pass, inv_logic}
                    <= {is_and_d, is_or_d, is_xor_d, is_pass_d, inv_logic_d};
                {is_sll, is_sra, borrow} <= {is_sll_d, is_sra_d, borrow_d};
            end
        end
    end

    //-------------------------------------------------------------------------
    // One adder shared by ADD, SUB, INC, DEC, SLT and SLTU.
    //-------------------------------------------------------------------------
    wire [15:0] addend       = (b_q & {16{use_b}}) ^ {16{inv_b}};
    wire [16:0] sum          = {1'b0, a_q} + {1'b0, addend} + {16'h0000, carry_in};
    wire        sum_overflow = (a_q[15] == addend[15]) && (sum[15] != a_q[15]);

    //-------------------------------------------------------------------------
    // One right shifter shared by SLL, SRL and SRA. SLL is done by reversing
    // the operand, shifting right, and reversing the result.
    //-------------------------------------------------------------------------
    function [15:0] reverse16;
        input [15:0] din;
        integer i;
        begin
            for (i = 0; i < 16; i = i + 1)
                reverse16[i] = din[15 - i];
        end
    endfunction

    wire        [15:0] shift_in  = is_sll ? reverse16(a_q) : a_q;
    wire signed [16:0] shift_ext = {is_sra & a_q[15], shift_in};
    // Bit 16 exists only to feed the sign into the shifter.
    /* verilator lint_off UNUSEDSIGNAL */
    wire signed [16:0] shift_raw = shift_ext >>> b_q[3:0];
    /* verilator lint_on UNUSEDSIGNAL */
    wire        [15:0] shift_out = is_sll ? reverse16(shift_raw[15:0])
                                          : shift_raw[15:0];

    //-------------------------------------------------------------------------
    // Bitwise unit: AND, OR, XOR and PASS_A, optionally inverted.
    //-------------------------------------------------------------------------
    wire [15:0] logic_out = (({16{is_and}}  & (a_q & b_q)) |
                             ({16{is_or}}   & (a_q | b_q)) |
                             ({16{is_xor}}  & (a_q ^ b_q)) |
                             ({16{is_pass}} & a_q)) ^ {16{inv_logic}};

    //-------------------------------------------------------------------------
    // Result and flag selection. The selects are one-hot.
    //-------------------------------------------------------------------------
    wire        less_than  = (sel_slt  & (sum[15] ^ sum_overflow)) |
                             (sel_sltu & ~sum[16]);
    wire [15:0] result_d   = ({16{sel_sum}}   & sum[15:0]) |
                             ({16{sel_logic}} & logic_out) |
                             ({16{sel_shift}} & shift_out) |
                             {15'h0000, less_than};
    wire        carry_d    = sel_sum & (sum[16] ^ borrow);
    wire        overflow_d = sel_sum & sum_overflow;

    //-------------------------------------------------------------------------
    // Stage 2: result registers.
    //-------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            result    <= 16'h0000;
            valid_out <= 1'b0;
            zero      <= 1'b0;
            carry     <= 1'b0;
            overflow  <= 1'b0;
            negative  <= 1'b0;
        end else begin
            valid_out <= valid_q;
            if (valid_q) begin
                result   <= result_d;
                zero     <= (result_d == 16'h0000);
                carry    <= carry_d;
                overflow <= overflow_d;
                negative <= result_d[15];
            end
        end
    end

endmodule

`default_nettype wire
