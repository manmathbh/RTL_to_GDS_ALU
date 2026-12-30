//-----------------------------------------------------------------------------
// Self-checking testbench for alu_16bit.
//
//   directed   edge cases for every opcode, all shift amounts, valid gaps,
//              output hold, reset at start-up and reset with work in flight
//   random     NUM_RANDOM back-to-back vectors with random idle gaps, a third
//              of the operands drawn from corner values
//
// The golden model works on plain integers and range checks, not on the
// adder/shifter structure used in the RTL. No hierarchical references are
// used, so the same file also runs on the gate-level netlist (define GL).
//
// Plusargs: +seed=<n>  +novcd
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

`ifndef VCD_FILE
`define VCD_FILE "simulation/alu_wave.vcd"
`endif

module alu_16bit_tb;

    localparam integer NUM_RANDOM = 5000;
    localparam integer LATENCY    = 2;
    localparam real    PERIOD     = 10.0;
    localparam real    DRIVE_DLY  = 2.0;   // input delay after posedge

    reg         clk = 1'b0;
    reg         rst_n;
    reg  [15:0] op_a, op_b;
    reg  [3:0]  opcode;
    reg         valid_in;
    wire [15:0] result;
    wire        valid_out, zero, carry, overflow, negative;

    alu_16bit dut (
        .clk(clk), .rst_n(rst_n), .op_a(op_a), .op_b(op_b), .opcode(opcode),
        .valid_in(valid_in), .result(result), .valid_out(valid_out),
        .zero(zero), .carry(carry), .overflow(overflow), .negative(negative)
    );

    always #(PERIOD/2.0) clk = ~clk;

    //-------------------------------------------------------------------------
    // Golden model: returns {zero, carry, overflow, negative, result}
    //-------------------------------------------------------------------------
    function [19:0] golden;
        input [3:0]  op;
        input [15:0] a, b;
        integer ua, ub, sa, sb, u, s, k;
        reg [15:0] r;
        reg c, v;
        begin
            ua = a;
            ub = b;
            sa = (ua > 32767) ? ua - 65536 : ua;
            sb = (ub > 32767) ? ub - 65536 : ub;
            u  = 0;
            s  = 0;
            c  = 1'b0;
            case (op)
                4'h0: begin u = ua + ub; s = sa + sb; r = u; end
                4'h1: begin u = ua - ub; s = sa - sb; r = u; end
                4'h2: for (k = 0; k < 16; k = k + 1) r[k] = (a[k] && b[k]);
                4'h3: for (k = 0; k < 16; k = k + 1) r[k] = (a[k] || b[k]);
                4'h4: for (k = 0; k < 16; k = k + 1) r[k] = (a[k] != b[k]);
                4'h5: r = 65535 - ua;
                4'h6: for (k = 0; k < 16; k = k + 1) r[k] = !(a[k] && b[k]);
                4'h7: for (k = 0; k < 16; k = k + 1) r[k] = !(a[k] || b[k]);
                4'h8: begin
                    s = ua;
                    for (k = 0; k < (ub % 16); k = k + 1) s = (s * 2) % 65536;
                    r = s; s = 0;
                end
                4'h9: begin
                    s = ua;
                    for (k = 0; k < (ub % 16); k = k + 1) s = s / 2;
                    r = s; s = 0;
                end
                4'hA: begin // floor division by two on the signed value
                    s = sa;
                    for (k = 0; k < (ub % 16); k = k + 1)
                        s = (s < 0) ? (s - 1) / 2 : s / 2;
                    r = s; s = 0;
                end
                4'hB: r = (sa < sb) ? 1 : 0;
                4'hC: r = (ua < ub) ? 1 : 0;
                4'hD: begin u = ua + 1; s = sa + 1; r = u; end
                4'hE: begin u = ua - 1; s = sa - 1; r = u; end
                default: r = a;
            endcase
            c = (u > 65535) || (u < 0);
            v = (s > 32767) || (s < -32768);
            golden = {(r == 16'h0000), c, v, r[15], r};
        end
    endfunction

    //-------------------------------------------------------------------------
    // Scoreboard: expected values travel down a LATENCY-deep pipeline and are
    // compared on every clock, including clocks with no valid output.
    //-------------------------------------------------------------------------
    reg  [LATENCY-1:0] exp_valid;
    reg  [19:0]        exp_pipe [0:LATENCY-1];
    reg  [35:0]        exp_stim [0:LATENCY-1];
    reg  [19:0]        exp_hold;
    wire [19:0]        actual = {zero, carry, overflow, negative, result};

    integer checked, directed_checked, errors, idle_checks;
    integer op_count [0:15];
    integer i, j, seed, n;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            exp_valid <= {LATENCY{1'b0}};
            exp_hold  <= 20'h0;
        end else begin
            exp_valid   <= {exp_valid[LATENCY-2:0], valid_in};
            exp_pipe[0] <= golden(opcode, op_a, op_b);
            exp_stim[0] <= {opcode, op_a, op_b};
            for (i = 1; i < LATENCY; i = i + 1) begin
                exp_pipe[i] <= exp_pipe[i-1];
                exp_stim[i] <= exp_stim[i-1];
            end
            if (exp_valid[LATENCY-2]) exp_hold <= exp_pipe[LATENCY-2];
        end
    end

    // Sample just before the falling edge, when everything has settled.
    always @(negedge clk) begin
        if (valid_out !== exp_valid[LATENCY-1]) begin
            errors = errors + 1;
            $display("FAIL t=%0t valid_out=%b expected=%b",
                     $time, valid_out, exp_valid[LATENCY-1]);
        end
        if (actual !== exp_hold) begin
            errors = errors + 1;
            if (errors <= 20)
                $display("FAIL t=%0t op=%h a=%h b=%h got zcvn=%b r=%h expected zcvn=%b r=%h",
                         $time, exp_stim[LATENCY-1][35:32],
                         exp_stim[LATENCY-1][31:16], exp_stim[LATENCY-1][15:0],
                         actual[19:16], actual[15:0],
                         exp_hold[19:16], exp_hold[15:0]);
        end
        if (exp_valid[LATENCY-1]) begin
            checked = checked + 1;
            op_count[exp_stim[LATENCY-1][35:32]] =
                op_count[exp_stim[LATENCY-1][35:32]] + 1;
        end else
            idle_checks = idle_checks + 1;
    end

    //-------------------------------------------------------------------------
    // Stimulus helpers
    //-------------------------------------------------------------------------
    task drive(input [3:0] op, input [15:0] a, input [15:0] b);
        begin
            @(posedge clk); #(DRIVE_DLY);
            valid_in = 1'b1; opcode = op; op_a = a; op_b = b;
        end
    endtask

    // Idle clocks carry junk operands: they must not reach the outputs.
    task idle(input integer cycles);
        integer c;
        for (c = 0; c < cycles; c = c + 1) begin
            @(posedge clk); #(DRIVE_DLY);
            valid_in = 1'b0; opcode = $random(seed);
            op_a = $random(seed); op_b = $random(seed);
        end
    endtask

    function [15:0] corner(input integer idx);
        case (idx)
            0: corner = 16'h0000;
            1: corner = 16'h0001;
            2: corner = 16'h7FFF;
            3: corner = 16'h8000;
            4: corner = 16'h8001;
            5: corner = 16'hFFFE;
            6: corner = 16'hFFFF;
            7: corner = 16'h5555;
            8: corner = 16'hAAAA;
            default: corner = 16'h000F;
        endcase
    endfunction

    // Hard-coded expectations, so the golden model itself is checked too.
    task expect_model(input [3:0] op, input [15:0] a, input [15:0] b,
                      input [3:0] zcvn, input [15:0] r);
        begin
            if (golden(op, a, b) !== {zcvn, r}) begin
                errors = errors + 1;
                $display("FAIL golden model op=%h a=%h b=%h gives %h, expected %h",
                         op, a, b, golden(op, a, b), {zcvn, r});
            end
            drive(op, a, b);
        end
    endtask

    //-------------------------------------------------------------------------
    // Main sequence
    //-------------------------------------------------------------------------
    initial begin
        checked = 0; errors = 0; idle_checks = 0;
        for (j = 0; j < 16; j = j + 1) op_count[j] = 0;
        if (!$value$plusargs("seed=%d", seed)) seed = 32'h0A1B2C3D;
        $display("seed = %0d", seed);
        if (!$test$plusargs("novcd")) begin
            $dumpfile(`VCD_FILE);
            $dumpvars(1, alu_16bit_tb);
        end

        // Reset with inputs active: nothing may be captured.
        rst_n = 1'b0; valid_in = 1'b1; opcode = 4'h0;
        op_a = 16'hDEAD; op_b = 16'hBEEF;
        repeat (3) @(posedge clk);
        #(DRIVE_DLY) valid_in = 1'b0;
        @(posedge clk); #(DRIVE_DLY) rst_n = 1'b1;
        idle(1);

        // Hand-computed vectors                          ZCVN
        expect_model(4'h0, 16'h1234, 16'h1111, 4'b0000, 16'h2345); // ADD
        expect_model(4'h0, 16'hFFFF, 16'h0001, 4'b1100, 16'h0000);
        expect_model(4'h0, 16'h7FFF, 16'h0001, 4'b0011, 16'h8000);
        expect_model(4'h0, 16'h8000, 16'h8000, 4'b1110, 16'h0000);
        expect_model(4'h1, 16'h0005, 16'h0003, 4'b0000, 16'h0002); // SUB
        expect_model(4'h1, 16'h0000, 16'h0001, 4'b0101, 16'hFFFF);
        expect_model(4'h1, 16'h8000, 16'h0001, 4'b0010, 16'h7FFF);
        expect_model(4'h1, 16'h7FFF, 16'hFFFF, 4'b0111, 16'h8000);
        expect_model(4'h2, 16'hF0F0, 16'hFF00, 4'b0001, 16'hF000); // AND
        expect_model(4'h3, 16'hF0F0, 16'h0F00, 4'b0001, 16'hFFF0); // OR
        expect_model(4'h4, 16'hAAAA, 16'hFFFF, 4'b0000, 16'h5555); // XOR
        expect_model(4'h5, 16'hFFFF, 16'h1234, 4'b1000, 16'h0000); // NOT
        expect_model(4'h6, 16'hFFFF, 16'hFFFF, 4'b1000, 16'h0000); // NAND
        expect_model(4'h7, 16'h0000, 16'h0000, 4'b0001, 16'hFFFF); // NOR
        expect_model(4'h8, 16'h0001, 16'h000F, 4'b0001, 16'h8000); // SLL
        expect_model(4'h9, 16'h8000, 16'h000F, 4'b0000, 16'h0001); // SRL
        expect_model(4'hA, 16'h8000, 16'h000F, 4'b0001, 16'hFFFF); // SRA
        expect_model(4'hA, 16'h4000, 16'hFFF0, 4'b0000, 16'h4000); // B[15:4] ignored
        expect_model(4'hB, 16'h8000, 16'h7FFF, 4'b0000, 16'h0001); // SLT
        expect_model(4'hC, 16'h8000, 16'h7FFF, 4'b1000, 16'h0000); // SLTU
        expect_model(4'hD, 16'hFFFF, 16'h1234, 4'b1100, 16'h0000); // INC
        expect_model(4'hD, 16'h7FFF, 16'h0000, 4'b0011, 16'h8000);
        expect_model(4'hE, 16'h0000, 16'h1234, 4'b0101, 16'hFFFF); // DEC
        expect_model(4'hE, 16'h8000, 16'h0000, 4'b0010, 16'h7FFF);
        expect_model(4'hF, 16'hCAFE, 16'h1234, 4'b0001, 16'hCAFE); // PASS_A
        idle(4);

        // Every opcode against every pair of corner operands
        for (j = 0; j < 16; j = j + 1)
            for (n = 0; n < 100; n = n + 1)
                drive(j[3:0], corner(n / 10), corner(n % 10));

        // Every shift amount, for each shift opcode
        for (j = 8; j <= 10; j = j + 1)
            for (n = 0; n < 16; n = n + 1) begin
                drive(j[3:0], 16'h8001, n[15:0]);
                drive(j[3:0], 16'h7BDE, n[15:0]);
            end
        idle(LATENCY + 1);

        // Reset asserted between clock edges with two operations in flight:
        // outputs must clear at once and neither operation may complete.
        drive(4'h0, 16'h1111, 16'h2222);
        drive(4'hF, 16'hFFFF, 16'h0000);
        @(posedge clk); #(DRIVE_DLY) rst_n = 1'b0; valid_in = 1'b0;
        #2; // still ahead of any clock edge, but past the gate-level flop delay
        if ({valid_out, actual} !== 21'h0) begin
            errors = errors + 1;
            $display("FAIL t=%0t asynchronous reset did not clear outputs", $time);
        end
        repeat (2) @(posedge clk);
        #(DRIVE_DLY) rst_n = 1'b1;
        idle(LATENCY + 2);
        directed_checked = checked;

        // Random phase
        for (n = 0; n < NUM_RANDOM; n = n + 1) begin
            drive($random(seed),
                  ($unsigned($random(seed)) % 3 == 0)
                      ? corner($unsigned($random(seed)) % 10) : $random(seed),
                  ($unsigned($random(seed)) % 3 == 0)
                      ? corner($unsigned($random(seed)) % 10) : $random(seed));
            if ($unsigned($random(seed)) % 8 == 0)
                idle(1 + $unsigned($random(seed)) % 3);
        end
        idle(LATENCY + 2);

        $display("------------------------------------------------------------");
        for (j = 0; j < 16; j = j + 1)
            $display("opcode %h : %0d vectors", j[3:0], op_count[j]);
        $display("------------------------------------------------------------");
        $display("directed vectors : %0d", directed_checked);
        $display("random vectors   : %0d", checked - directed_checked);
        $display("idle-cycle checks: %0d", idle_checks);
        $display("errors           : %0d", errors);
        if (errors == 0 && checked - directed_checked == NUM_RANDOM)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

    initial begin
        #(PERIOD * 50000);
        $display("RESULT: FAIL (timeout)");
        $finish;
    end

endmodule

`default_nettype wire
