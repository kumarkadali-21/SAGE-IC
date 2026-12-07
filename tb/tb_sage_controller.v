`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_sage_controller -- severity boundaries, confirmation, policy, retrigger mode,
// invalid frames, fault reset, stalls, zone independence.
// Four instances run on the same stimulus:
//   u_def  CONFIRM=3, sustained (default)     u_one  CONFIRM=3, ONE_SHOT
//   u_c1   CONFIRM=1                          u_c5   CONFIRM=5 (failed in v1.0)
// -----------------------------------------------------------------------------
module tb_sage_controller;
    reg clk = 0;
    always #20 clk = ~clk;

    reg rst_n = 0, run = 1, sv = 0, inv = 0;
    reg [7:0] s0 = 0, s1 = 0, s2 = 0, s3 = 0;
    wire [31:0] scores = {s3, s2, s1, s0};

    wire [3:0] e_def, h_def, e_one, h_one, e_c1, h_c1, e_c5, h_c5;
    wire [7:0] sev_def;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [7:0] st_def, st_one;  wire [3:0] st_c1; wire [11:0] st_c5;
    wire [7:0] sev_one, sev_c1, sev_c5;
    wire [3:0] a_def, a_one, a_c1, a_c5;
    /* verilator lint_on UNUSEDSIGNAL */

    sage_controller u_def (.clk(clk), .rst_n(rst_n), .run_enable(run), .scores_valid(sv),
        .frame_invalid(inv), .scores(scores), .evt_start(e_def), .evt_high(h_def),
        .severity(sev_def), .streak(st_def), .armed(a_def));
    sage_controller #(.ONE_SHOT(1)) u_one (.clk(clk), .rst_n(rst_n), .run_enable(run),
        .scores_valid(sv), .frame_invalid(inv), .scores(scores), .evt_start(e_one),
        .evt_high(h_one), .severity(sev_one), .streak(st_one), .armed(a_one));
    sage_controller #(.CONFIRM_FRAMES(1)) u_c1 (.clk(clk), .rst_n(rst_n), .run_enable(run),
        .scores_valid(sv), .frame_invalid(inv), .scores(scores), .evt_start(e_c1),
        .evt_high(h_c1), .severity(sev_c1), .streak(st_c1), .armed(a_c1));
    sage_controller #(.CONFIRM_FRAMES(5)) u_c5 (.clk(clk), .rst_n(rst_n), .run_enable(run),
        .scores_valid(sv), .frame_invalid(inv), .scores(scores), .evt_start(e_c5),
        .evt_high(h_c5), .severity(sev_c5), .streak(st_c5), .armed(a_c5));

    integer errors = 0;
    reg [3:0] Ed, Hd, Eo, Ho, E1, H1, E5, H5;

    // events must be 1 cycle wide and only in the cycle after scores_valid
    reg sv_d = 0;
    always @(posedge clk) sv_d <= sv;           // scores_valid seen by the DUT at this edge
    always @(negedge clk) begin
        if (!sv_d && (e_def | e_one | e_c1 | e_c5) !== 4'b0) begin
            errors = errors + 1; $display("  ERROR event outside the post-frame cycle @%0t", $time);
        end
    end

    task frame(input [7:0] a, input [7:0] b, input [7:0] c, input [7:0] d);
        begin
            s0 = a; s1 = b; s2 = c; s3 = d; sv = 1; @(negedge clk); sv = 0;
            Ed = e_def; Hd = h_def & e_def; Eo = e_one; Ho = h_one & e_one;
            E1 = e_c1;  H1 = h_c1 & e_c1;   E5 = e_c5;  H5 = h_c5 & e_c5;
            repeat (3) @(negedge clk);            // frames are far apart in reality
        end
    endtask

    task bad_frame;
        begin inv = 1; @(negedge clk); inv = 0; repeat (3) @(negedge clk); end
    endtask

    task exp4(input [3:0] got, input [3:0] want, input [8*70-1:0] name);
        begin
            if (got !== want) begin
                errors = errors + 1; $display("  ERROR %0s: got %b want %b", name, got, want);
            end
        end
    endtask

    integer f;
    initial begin
        repeat (2) @(negedge clk);
        if ((e_def | e_one | e_c1 | e_c5) !== 0 || sev_def !== 0) begin errors = errors + 1; $display("  ERROR reset"); end
        rst_n = 1; @(negedge clk);

        // ---- severity boundaries 99/100/101/179/180/181 ----
        frame(99, 100, 179, 180);  if (sev_def !== {2'b10, 2'b01, 2'b01, 2'b00}) begin errors = errors + 1; $display("  ERROR severity 99/100/179/180 = %b", sev_def); end
        frame(101, 181, 0, 255);   if (sev_def !== {2'b10, 2'b00, 2'b10, 2'b01}) begin errors = errors + 1; $display("  ERROR severity 101/181/0/255 = %b", sev_def); end
        $display("  ok  severity boundaries");
        // CONFIRM=1 fires on every qualifying frame immediately
        exp4(E1, 4'b1011, "CONFIRM=1 fires on first qualifying frame"); exp4(H1, 4'b1010, "CONFIRM=1 severity");

        // ---- clean slate ----
        frame(0, 0, 0, 0);
        // ---- 1, 2, 3 consecutive frames (zone 0 MEDIUM exactly at 100) ----
        frame(100, 0, 0, 0); exp4(Ed, 0, "1 frame: no event");
        frame(100, 0, 0, 0); exp4(Ed, 0, "2 frames: no event");
        frame(100, 0, 0, 0); exp4(Ed, 4'b0001, "3rd frame fires"); exp4(Hd, 0, "medium pulse");
        exp4(Eo, 4'b0001, "one-shot fires on 3rd");
        frame(100, 0, 0, 0); exp4(Ed, 4'b0001, "sustained: 4th frame fires again");
        exp4(Eo, 0, "one-shot: 4th frame silent");
        frame(99, 0, 0, 0);  exp4(Ed, 0, "score 99 is NORMAL: resets");
        frame(180, 0, 0, 0); frame(180, 0, 0, 0); exp4(Ed, 0, "2 frames after reset");
        exp4(Eo, 0, "one-shot re-armed but needs 3");
        frame(180, 0, 0, 0); exp4(Ed, 4'b0001, "high fires"); exp4(Hd, 4'b0001, "high severity");
        exp4(Eo, 4'b0001, "one-shot fires again after NORMAL re-arm");
        $display("  ok  1/2/3-frame confirmation, sustained vs one-shot");

        // ---- policy A: mixed MEDIUM/HIGH qualifies, latest severity used ----
        frame(0, 179, 0, 0); frame(0, 180, 0, 0); frame(0, 179, 0, 0);
        exp4(Ed, 4'b0010, "M,H,M fires"); exp4(Hd, 0, "latest severity MEDIUM");
        frame(0, 0, 0, 0);
        frame(0, 181, 0, 0); frame(0, 100, 0, 0); frame(0, 255, 0, 0);
        exp4(Ed, 4'b0010, "H,M,H fires"); exp4(Hd, 4'b0010, "latest severity HIGH");
        frame(0, 0, 0, 0);
        $display("  ok  policy A (any non-normal, latest severity)");

        // ---- rejected frame resets every streak ----
        frame(200, 200, 200, 200); frame(200, 200, 200, 200); bad_frame;
        frame(200, 200, 200, 200); frame(200, 200, 200, 200); exp4(Ed, 0, "invalid frame broke streak");
        frame(200, 200, 200, 200); exp4(Ed, 4'b1111, "3 valid after invalid fires all");
        frame(0, 0, 0, 0);
        $display("  ok  invalid frame resets streaks");

        // ---- fault (run_enable low) resets and suppresses ----
        frame(200, 0, 0, 0); frame(200, 0, 0, 0);
        run = 0; @(negedge clk);
        frame(200, 0, 0, 0); exp4(Ed, 0, "no event while run_enable=0");
        exp4(E1, 0, "CONFIRM=1: no event while run_enable=0");
        run = 1; @(negedge clk);
        frame(200, 0, 0, 0); frame(200, 0, 0, 0); exp4(Ed, 0, "fault cleared streak");
        frame(200, 0, 0, 0); exp4(Ed, 4'b0001, "fires 3 frames after recovery");
        frame(0, 0, 0, 0);
        $display("  ok  fault resets and suppresses");

        // ---- stall: no frames for a long time changes nothing ----
        frame(150, 0, 0, 0); frame(150, 0, 0, 0);
        repeat (500) @(negedge clk);
        frame(150, 0, 0, 0); exp4(Ed, 4'b0001, "streak survives a stall");
        frame(0, 0, 0, 0);
        $display("  ok  stalls do not count");

        // ---- zone independence ----
        frame(200, 0, 120, 0);   // z0 1, z2 1
        frame(200, 120, 120, 0); // z0 2, z1 1, z2 2
        frame(0, 120, 120, 250); // z0 reset, z1 2, z2 3 -> fire, z3 1
        exp4(Ed, 4'b0100, "only zone 2 fires");
        frame(0, 120, 120, 250); // z1 3 -> fire, z2 sustained, z3 2
        exp4(Ed, 4'b0110, "zones 1 and 2 fire"); exp4(Hd, 0, "both medium");
        frame(0, 0, 0, 250);
        exp4(Ed, 4'b1000, "zone 3 fires alone"); exp4(Hd, 4'b1000, "zone 3 high");
        frame(0, 0, 0, 0);
        $display("  ok  zones independent");

        // ---- CONFIRM=5 (v1.0 2-bit counter never reached it) ----
        for (f = 1; f <= 5; f = f + 1) begin
            frame(255, 255, 255, 255);
            if (f < 5) exp4(E5, 0, "CONFIRM=5 early");
        end
        exp4(E5, 4'b1111, "CONFIRM=5 fires on 5th"); exp4(H5, 4'b1111, "CONFIRM=5 high");
        frame(255, 255, 255, 255); exp4(E5, 4'b1111, "CONFIRM=5 sustained");
        $display("  ok  CONFIRM_FRAMES = 1 and 5");

        if (errors == 0) $display("PASS tb_sage_controller");
        else             $display("FAIL tb_sage_controller errors=%0d", errors);
        $finish;
    end
endmodule
