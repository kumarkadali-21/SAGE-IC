`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_pulse_generator -- exact widths, independence, re-trigger policy, safety.
//   u     : MEDIUM=5,  HIGH=10   (spec)
//   u_long: MEDIUM=300, HIGH=1000 (v1.0's 4-bit counter overflowed above 15)
// -----------------------------------------------------------------------------
module tb_pulse_generator;
    reg clk = 0;
    always #20 clk = ~clk;

    reg rst_n = 0, run = 1, safe = 1;
    reg [3:0] start = 0, high = 0;
    wire [3:0] spray, busy, merged, spray_l, busy_l;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [3:0] merged_l;
    /* verilator lint_on UNUSEDSIGNAL */

    pulse_generator u (.clk(clk), .rst_n(rst_n), .run_enable(run), .safety_ok(safe),
        .start(start), .high(high), .spray_out(spray), .busy(busy), .merged(merged));
    pulse_generator #(.MEDIUM_CYCLES(300), .HIGH_CYCLES(1000)) u_long (.clk(clk), .rst_n(rst_n),
        .run_enable(run), .safety_ok(safe), .start(start), .high(high),
        .spray_out(spray_l), .busy(busy_l), .merged(merged_l));

    integer errors = 0;
    integer w [0:3];
    integer wl [0:3];
    integer nmerged;
    integer c;

    // count high cycles per channel (sampled at negedge)
    always @(negedge clk) begin
        for (c = 0; c < 4; c = c + 1) begin
            if (spray[c])   w[c]  = w[c] + 1;
            if (spray_l[c]) wl[c] = wl[c] + 1;
        end
        if (merged !== 0) nmerged = nmerged + 1;
    end

    task clear_counts;
        begin for (c = 0; c < 4; c = c + 1) begin w[c] = 0; wl[c] = 0; end nmerged = 0; end
    endtask

    task fire(input [3:0] s, input [3:0] h);
        begin start = s; high = h; @(negedge clk); start = 0; high = 0; end
    endtask

    task expect_w(input integer a, input integer b, input integer cc, input integer d, input [8*60-1:0] name);
        begin
            if (w[0] != a || w[1] != b || w[2] != cc || w[3] != d) begin
                errors = errors + 1;
                $display("  ERROR %0s: widths %0d %0d %0d %0d, want %0d %0d %0d %0d",
                         name, w[0], w[1], w[2], w[3], a, b, cc, d);
            end else $display("  ok  %0s", name);
        end
    endtask

    integer k;
    initial begin
        clear_counts;
        repeat (2) @(negedge clk);
        if (spray !== 0 || busy !== 0 || spray_l !== 0) begin errors = errors + 1; $display("  ERROR reset"); end
        rst_n = 1; @(negedge clk);

        for (k = 0; k < 4; k = k + 1) begin
            clear_counts; fire(4'b0001 << k, 4'b0000); repeat (15) @(negedge clk);
            if (w[k] != 5) begin errors = errors + 1; $display("  ERROR medium ch%0d width %0d", k, w[k]); end
            clear_counts; fire(4'b0001 << k, 4'b1111); repeat (15) @(negedge clk);
            if (w[k] != 10) begin errors = errors + 1; $display("  ERROR high ch%0d width %0d", k, w[k]); end
        end
        $display("  ok  medium = 5 and high = 10 clocks on every channel");

        clear_counts; fire(4'b1111, 4'b1010); repeat (15) @(negedge clk);
        expect_w(5, 10, 5, 10, "all four channels at once, mixed severity");

        // first rising: output must rise exactly one clock after start is sampled
        start = 4'b0001; @(posedge clk); #1;
        if (spray[0] !== 1'b1) begin errors = errors + 1; $display("  ERROR output not high right after start edge"); end
        @(negedge clk); start = 0; repeat (12) @(negedge clk);

        // re-trigger: HIGH running, MEDIUM arrives 3 clocks later -> not shortened
        clear_counts; fire(4'b0001, 4'b0001); repeat (2) @(negedge clk); fire(4'b0001, 4'b0000);
        repeat (15) @(negedge clk);
        expect_w(10, 0, 0, 0, "MEDIUM during HIGH does not shorten it");
        if (nmerged != 1) begin errors = errors + 1; $display("  ERROR merged not flagged"); end
        // re-trigger: MEDIUM running, HIGH arrives 3 clocks later -> 3 + 10
        clear_counts; fire(4'b0010, 4'b0000); repeat (2) @(negedge clk); fire(4'b0010, 4'b0010);
        repeat (15) @(negedge clk);
        expect_w(0, 13, 0, 0, "HIGH during MEDIUM extends to 3 + 10");
        // re-trigger on the very last cycle -> seamless 4 + 5
        clear_counts; fire(4'b0100, 0); repeat (3) @(negedge clk); fire(4'b0100, 0);
        repeat (15) @(negedge clk);
        expect_w(0, 0, 9, 0, "re-trigger on last cycle: seamless 4 + 5");

        // run_enable low mid-pulse: cleared, never resumes
        clear_counts; fire(4'b1000, 4'b1000); repeat (3) @(negedge clk);
        run = 0; @(negedge clk); run = 1; repeat (15) @(negedge clk);
        if (w[3] < 3 || w[3] > 5 || busy[3]) begin errors = errors + 1; $display("  ERROR run_enable cut: width %0d", w[3]); end
        else $display("  ok  run_enable=0 cancels the pulse; it does not resume (width %0d)", w[3]);

        // safety_ok gate: immediate, no clock needed
        fire(4'b0001, 4'b0001); @(negedge clk);
        #5 safe = 0; #1;
        if (spray[0] !== 1'b0) begin errors = errors + 1; $display("  ERROR safety gate not immediate"); end
        if (busy[0] !== 1'b1) begin errors = errors + 1; $display("  ERROR busy should be ungated"); end
        else $display("  ok  safety_ok gates the output combinationally (no clock edge)");
        safe = 1; run = 0; @(negedge clk); run = 1; repeat (12) @(negedge clk);

        // long pulses (v1.0 overflow case)
        clear_counts; fire(4'b0011, 4'b0010); repeat (1100) @(negedge clk);
        if (wl[0] != 300 || wl[1] != 1000) begin errors = errors + 1; $display("  ERROR long pulses %0d %0d", wl[0], wl[1]); end
        else $display("  ok  long pulses exact: 300 and 1000 clocks");

        // reset mid-pulse
        fire(4'b1111, 4'b1111); @(negedge clk);
        rst_n = 0; #1;
        if (spray !== 0 || spray_l !== 0) begin errors = errors + 1; $display("  ERROR reset did not clear outputs"); end
        @(negedge clk); rst_n = 1; repeat (12) @(negedge clk);
        if (busy !== 0) begin errors = errors + 1; $display("  ERROR pulse resumed after reset"); end
        else $display("  ok  reset clears outputs immediately, no resume");

        if (errors == 0) $display("PASS tb_pulse_generator");
        else             $display("FAIL tb_pulse_generator errors=%0d", errors);
        $finish;
    end
endmodule
