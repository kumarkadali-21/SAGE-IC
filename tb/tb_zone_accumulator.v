`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_zone_accumulator -- counting, frame-boundary handling and the score formula.
//  * full 16384-pixel frames with exact per-zone counts incl. score boundaries
//  * only the LAST pixel damaged / only the FIRST pixel damaged
//  * zero-gap back-to-back frames (new frame's first pixel overlaps score calc)
//  * rejected frame: no score update, frame_invalid + code, never with scores_valid
//  * exhaustive score formula: every D = 0..4096 in every zone
// -----------------------------------------------------------------------------
module tb_zone_accumulator;
    reg clk = 0;
    always #20 clk = ~clk;

    reg rst_n = 0, acc = 0, first = 0, dmg = 0, ok = 0, err = 0;
    reg [1:0] zone = 0;
    reg [2:0] code_in = 0;
    wire sv, inval;
    wire [2:0] code;
    wire [31:0] scores;
    wire [51:0] counts;

    zone_accumulator dut (.clk(clk), .rst_n(rst_n), .pix_accept(acc), .pix_first(first),
        .pix_zone(zone), .damage_pixel(dmg), .frame_ok(ok), .frame_err(err),
        .err_code_in(code_in), .scores_valid(sv), .frame_invalid(inval), .err_code(code),
        .scores(scores), .counts(counts));

    integer errors = 0, nsv = 0, ninv = 0;
    always @(negedge clk) begin
        if (sv && inval) begin errors = errors + 1; $display("  ERROR sv and invalid together"); end
        if (sv) nsv = nsv + 1;
        if (inval) ninv = ninv + 1;
    end

    function integer score_ref(input integer d);
        score_ref = (255 * d) / 4096;
    endfunction

    // one full raster frame; damaged = first D pixels (raster order) inside each zone
    // plus optional "only last" / "only first" modes
    integer D [0:3];
    task full_frame(input integer mode, input integer gap);   // mode 0 = D[], 1 = only last, 2 = only first
        integer i, x, y, z, seen0, seen1, seen2, seen3, s;
        begin
            seen0 = 0; seen1 = 0; seen2 = 0; seen3 = 0;
            for (i = 0; i < 16384; i = i + 1) begin
                x = i % 128; y = i / 128; z = (y >= 64) * 2 + (x >= 64);
                case (z) 0: s = seen0; 1: s = seen1; 2: s = seen2; default: s = seen3; endcase
                acc = 1; first = (i == 0); zone = z[1:0]; ok = (i == 16383);
                dmg = (mode == 0) ? (s < D[z]) : (mode == 1) ? (i == 16383) : (i == 0);
                case (z) 0: seen0 = seen0 + 1; 1: seen1 = seen1 + 1; 2: seen2 = seen2 + 1; default: seen3 = seen3 + 1; endcase
                @(negedge clk);
            end
            acc = 0; first = 0; ok = 0; dmg = 0;
            repeat (gap) @(negedge clk);
        end
    endtask

    task check(input integer c0, input integer c1, input integer c2, input integer c3,
               input [8*60-1:0] name);
        integer z, cz, ce;
        begin
            for (z = 0; z < 4; z = z + 1) begin
                ce = (z == 0) ? c0 : (z == 1) ? c1 : (z == 2) ? c2 : c3;
                cz = counts[13*z +: 13];
                if (cz !== ce || scores[8*z +: 8] !== score_ref(ce)) begin
                    errors = errors + 1;
                    $display("  ERROR %0s zone %0d: count %0d (exp %0d) score %0d (exp %0d)",
                             name, z, cz, ce, scores[8*z +: 8], score_ref(ce));
                end
            end
            $display("  ok  %0s -> scores %0d %0d %0d %0d", name,
                     scores[7:0], scores[15:8], scores[23:16], scores[31:24]);
        end
    endtask

    integer d, z, k;
    initial begin
        repeat (2) @(negedge clk);
        if (sv || inval || scores !== 0 || counts !== 0) begin errors = errors + 1; $display("  ERROR reset values"); end
        rst_n = 1; @(negedge clk);

        D[0] = 0; D[1] = 0; D[2] = 0; D[3] = 0;          full_frame(0, 3); check(0, 0, 0, 0, "clean frame");
        D[0] = 4096; D[1] = 4096; D[2] = 4096; D[3] = 4096; full_frame(0, 3); check(4096, 4096, 4096, 4096, "all damaged");
        D[0] = 4096; D[1] = 0; D[2] = 0; D[3] = 0;       full_frame(0, 3); check(4096, 0, 0, 0, "zone 0 only");
        D[0] = 0; D[1] = 0; D[2] = 0; D[3] = 4096;       full_frame(0, 3); check(0, 0, 0, 4096, "zone 3 only");
        D[0] = 1606; D[1] = 1607; D[2] = 2891; D[3] = 2892; full_frame(0, 3); check(1606, 1607, 2891, 2892, "boundaries 99/100/179/180");
        D[0] = 1623; D[1] = 2908; D[2] = 1; D[3] = 4095; full_frame(0, 3); check(1623, 2908, 1, 4095, "boundaries 101/181 + 1 + 4095");
        full_frame(1, 3);                                 check(0, 0, 0, 1, "ONLY the final pixel damaged");
        full_frame(2, 3);                                 check(1, 0, 0, 0, "ONLY the first pixel damaged");

        // zero-gap: frame A all damaged, frame B only first pixel damaged
        D[0] = 4096; D[1] = 4096; D[2] = 4096; D[3] = 4096;
        full_frame(0, 0);
        // the first pixel of frame B is applied while A's scores are being computed
        full_frame(2, 0);
        @(negedge clk);
        check(1, 0, 0, 0, "zero-gap frame B (A was all damaged)");
        @(negedge clk); @(negedge clk);
        if (nsv !== 10) begin errors = errors + 1; $display("  ERROR scores_valid count %0d exp 10", nsv); end

        // rejected frame: half a frame then frame_err -> no score update
        D[0] = 4096; D[1] = 4096; D[2] = 4096; D[3] = 4096;
        for (k = 0; k < 5000; k = k + 1) begin acc = 1; first = (k == 0); zone = 0; dmg = 1; @(negedge clk); end
        acc = 0; first = 0; err = 1; code_in = 3'd4; @(negedge clk); err = 0; code_in = 0;
        repeat (3) @(negedge clk);
        if (ninv !== 1 || code !== 3'd4) begin errors = errors + 1; $display("  ERROR rejected frame: ninv=%0d code=%0d", ninv, code); end
        check(1, 0, 0, 0, "scores unchanged after rejected frame");
        // the next frame must start clean (stale 5000 count must not leak)
        D[0] = 10; D[1] = 0; D[2] = 0; D[3] = 0;  full_frame(0, 3); check(10, 0, 0, 0, "next frame starts clean");

        // exhaustive score formula: accumulate without pix_first, one pixel per zone per step
        rst_n = 0; @(negedge clk); rst_n = 1; @(negedge clk);
        for (d = 0; d <= 4096; d = d + 1) begin
            if (d > 0) begin
                for (z = 0; z < 4; z = z + 1) begin
                    acc = 1; first = 0; zone = z[1:0]; dmg = 1; ok = (z == 3); @(negedge clk);
                end
            end else begin
                acc = 1; first = 1; zone = 0; dmg = 0; ok = 1; @(negedge clk);
            end
            acc = 0; ok = 0; dmg = 0; first = 0;
            @(negedge clk); @(negedge clk);
            for (z = 0; z < 4; z = z + 1)
                if (scores[8*z +: 8] !== score_ref(d) || counts[13*z +: 13] !== d) begin
                    errors = errors + 1;
                    if (errors < 10) $display("  ERROR formula D=%0d zone %0d score %0d exp %0d", d, z, scores[8*z +: 8], score_ref(d));
                end
        end
        $display("  ok  score formula exhaustive D = 0..4096, all zones");

        if (errors == 0) $display("PASS tb_zone_accumulator");
        else             $display("FAIL tb_zone_accumulator errors=%0d", errors);
        $finish;
    end
endmodule
