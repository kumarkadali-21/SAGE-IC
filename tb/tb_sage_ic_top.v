`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_sage_ic_top -- directed system tests using ONLY the physical pins of
// sage_ic_top, so the same bench runs on RTL and on the synthesized netlist.
//   1  latency: frame_done = final pixel + 3 clocks, spray = + 5 clocks
//   2  3-frame confirmation, exact pulse widths at the pins
//   3  e-stop mid-pulse: output drops with no clock edge; latched; no resume;
//      image processing continues; recovery needs fault_clear + 3 new frames
//   4  e-stop held through a confirming frame: no spray at all
//   5  protocol error does not cut a running pulse but restarts confirmation
//   6  reset in the middle of a frame
// -----------------------------------------------------------------------------
module tb_sage_ic_top;
    reg clk = 0;
    always #20 clk = ~clk;

    reg rst_n = 0, pv = 0, sof = 0, eol = 0, eof = 0, abort = 0, rule_sel = 1;
    reg estop = 0, extf = 0, clr = 0;
    reg [23:0] rgb = 0;
    wire [3:0] spray;
    wire done, perr, factive;

    sage_ic_top dut (.clk(clk), .rst_n(rst_n), .rgb_data(rgb), .pixel_valid(pv),
        .frame_start(sof), .line_end(eol), .frame_end(eof), .frame_abort(abort),
        .rule_sel(rule_sel), .emergency_stop(estop), .external_fault(extf),
        .fault_clear(clr), .spray_out(spray), .frame_done(done),
        .protocol_error(perr), .fault_active(factive));

    localparam [23:0] RED = 24'hFF2020, GREEN = 24'h208020, AMBER = 24'hC88C28;
    integer errors = 0;
    integer w [0:3];
    integer ndone = 0, c;
    always @(negedge clk) begin
        for (c = 0; c < 4; c = c + 1) if (spray[c]) w[c] = w[c] + 1;
        if (done) ndone = ndone + 1;
    end
    task clear_w; begin for (c = 0; c < 4; c = c + 1) w[c] = 0; end endtask

    task fail(input [8*90-1:0] m);
        begin errors = errors + 1; $display("  ERROR @%0t: %0s", $time, m); end
    endtask

    // full frame, solid colour per zone; returns with the LAST pixel just applied
    task frame_body(input [23:0] c0, input [23:0] c1, input [23:0] c2, input [23:0] c3);
        integer i, x, y;
        begin
            for (i = 0; i < 16384; i = i + 1) begin
                @(negedge clk);
                x = i % 128; y = i / 128;
                pv = 1; sof = (i == 0); eol = (x == 127); eof = (i == 16383);
                rgb = (y < 64) ? ((x < 64) ? c0 : c1) : ((x < 64) ? c2 : c3);
            end
        end
    endtask
    task idle; begin @(negedge clk); pv = 0; sof = 0; eol = 0; eof = 0; end endtask
    task frame(input [23:0] c0, input [23:0] c1, input [23:0] c2, input [23:0] c3);
        begin frame_body(c0, c1, c2, c3); idle; repeat (20) @(negedge clk); end
    endtask
    task pulse_clear; begin clr = 1; repeat (4) @(negedge clk); clr = 0; repeat (4) @(negedge clk); end endtask

    integer t;
    initial begin
        clear_w;
        repeat (3) @(negedge clk);
        if (spray !== 0 || !factive) fail("during reset: spray must be 0 and fault_active 1");
        rst_n = 1; repeat (3) @(negedge clk);
        if (factive) fail("fault_active after reset");

        // ---- 1 + 2: confirmation, latency, widths ----
        frame(RED, GREEN, AMBER, GREEN);
        frame(RED, GREEN, AMBER, GREEN);
        if (w[0] + w[1] + w[2] + w[3] != 0) fail("spray before 3rd frame");
        frame_body(RED, GREEN, AMBER, GREEN);       // 3rd frame, last pixel applied now
        idle;                                       // = negedge t0 + 1
        for (t = 2; t <= 6; t = t + 1) begin
            @(negedge clk);
            if (t == 3 && !done) fail("frame_done not at final pixel + 3");
            if (t != 3 && done)  fail("frame_done at wrong cycle");
            if (t < 5 && spray !== 0) fail("spray too early");
            if (t == 5 && spray !== 4'b0101) fail("spray not at final pixel + 5 on zones 0 and 2");
        end
        repeat (20) @(negedge clk);
        // RED -> score 255 HIGH (10 clocks), AMBER (200,140,40) -> rule B hit -> HIGH too
        if (w[0] != 10 || w[2] != 10 || w[1] != 0 || w[3] != 0) begin
            fail("pulse widths after confirmation");
            $display("    widths %0d %0d %0d %0d", w[0], w[1], w[2], w[3]);
        end else $display("  ok  confirmation on frame 3, frame_done @+3, spray @+5, widths 10/0/10/0");

        // ---- 3: e-stop in the middle of a pulse ----
        clear_w;
        frame_body(RED, GREEN, GREEN, GREEN); idle;        // 4th frame: sustained spray
        repeat (6) @(negedge clk);                          // pulse has started
        if (spray[0] !== 1'b1) fail("expected pulse running");
        #3 estop = 1; #1;
        if (spray !== 0) fail("e-stop did not cut output before the next clock edge");
        if (!factive) fail("fault_active not set");
        repeat (20) @(negedge clk); estop = 0; repeat (20) @(negedge clk);
        if (spray !== 0 || !factive) fail("output resumed / fault cleared without fault_clear");
        ndone = 0;
        frame(RED, RED, RED, RED);
        if (ndone != 1) fail("image processing should continue during a fault");
        if (w[1] + w[2] + w[3] != 0) fail("spray while latched");
        pulse_clear;
        if (factive) fail("fault_clear did not recover");
        clear_w;
        frame(RED, RED, RED, RED); frame(RED, RED, RED, RED);
        if (w[0] + w[1] + w[2] + w[3] != 0) fail("sprayed before 3 fresh frames after recovery");
        frame(RED, RED, RED, RED);
        if (w[0] != 10 || w[1] != 10 || w[2] != 10 || w[3] != 10) fail("no spray on 3rd frame after recovery");
        else $display("  ok  e-stop: immediate cut, latched, no resume, 3 fresh frames after fault_clear");

        // ---- 4: e-stop held through the confirming frame ----
        clear_w;
        frame(RED, GREEN, GREEN, GREEN);                     // sustained frame (fires)
        clear_w;
        extf = 1;
        frame(RED, GREEN, GREEN, GREEN);
        if (w[0] != 0) fail("sprayed with external_fault active");
        extf = 0; repeat (5) @(negedge clk); pulse_clear;
        $display("  ok  external fault held through a frame: no spray");

        // ---- 5: protocol error after a confirmed frame ----
        clear_w;
        frame(GREEN, RED, GREEN, GREEN); frame(GREEN, RED, GREEN, GREEN);
        frame_body(GREEN, RED, GREEN, GREEN); idle;          // 3rd -> fires on zone 1
        @(negedge clk); pv = 1; rgb = RED; @(negedge clk); pv = 0;   // stray pixel
        repeat (25) @(negedge clk);
        if (w[1] != 10) fail("protocol error must not cut a confirmed pulse");
        if (!perr) fail("protocol_error not set by stray pixel");
        clear_w;
        frame(GREEN, RED, GREEN, GREEN); frame(GREEN, RED, GREEN, GREEN);
        if (w[1] != 0) fail("streak should have restarted after protocol error");
        if (perr) fail("protocol_error should clear after a good frame");
        frame(GREEN, RED, GREEN, GREEN);
        if (w[1] != 10) fail("3rd frame after protocol error should fire");
        else $display("  ok  protocol error: pulse kept, streak restarted, flag sticky until good frame");

        // ---- 6: reset in the middle of a frame ----
        frame(RED, RED, RED, RED);              // zones 0,2,3 now at streak 1, zone 1 at 3
        for (t = 0; t < 8000; t = t + 1) begin  // half of the next frame
            @(negedge clk); pv = 1; sof = (t == 0); eol = (t % 128 == 127); eof = 0; rgb = RED;
        end
        rst_n = 0; #1;
        if (spray !== 0) fail("spray during reset");
        idle; rst_n = 1; repeat (30) @(negedge clk);
        clear_w;
        frame(RED, RED, RED, RED); frame(RED, RED, RED, RED);
        if (w[0] != 0) fail("reset must clear confirmation");
        frame(RED, RED, RED, RED);
        if (w[0] != 10) fail("3 frames after reset should spray");
        else $display("  ok  reset clears outputs and confirmation");

        if (errors == 0) $display("PASS tb_sage_ic_top");
        else             $display("FAIL tb_sage_ic_top errors=%0d", errors);
        $finish;
    end
endmodule
