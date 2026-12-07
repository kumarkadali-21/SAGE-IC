`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_colour_segmenter
//  Part 1: Python-generated directed boundary + random vectors (seg.hex).
//  Part 2: EXHAUSTIVE sweep of all 2^24 colours for both rules against an
//          independent integer-arithmetic reference written in this file.
// Usage: vvp sim +VEC=build/vec [+QUICK]   (+QUICK skips the exhaustive sweep)
// -----------------------------------------------------------------------------
module tb_colour_segmenter;
    reg  [23:0] rgb = 0;
    reg         rule_sel = 0;
    wire        dmg, a_hit, b_hit;

    colour_segmenter dut (.rgb(rgb), .rule_sel(rule_sel), .damage_pixel(dmg),
                          .rule_a_hit(a_hit), .rule_b_hit(b_hit));

    // independent reference (32-bit integers: no overflow possible)
    function ref_a(input integer r, input integer g, input integer b);
        ref_a = (r >= 150 && g >= 120 && b <= 130) ||
                (r >= 70 && r > g && g > b && g <= 170);
    endfunction
    function ref_b(input integer r, input integer g, input integer b);
        ref_b = (r > 120) && (r > g + 24);
    endfunction

    reg [25:0] vec [0:400000];
    reg [8*256-1:0] vdir;
    integer n, i, errors, fd, dummy, hits_a, hits_b;
    integer r, g, b;

    initial begin
        errors = 0; hits_a = 0; hits_b = 0;
        if (!$value$plusargs("VEC=%s", vdir)) vdir = "build/vec";
        fd = $fopen({vdir, "/seg.hex"}, "r");
        if (fd == 0) begin $display("FAIL tb_colour_segmenter: no seg.hex"); $finish; end
        dummy = $fscanf(fd, "%h", n); $fclose(fd);
        $readmemh({vdir, "/seg.hex"}, vec, 0, n);

        // ---- Part 1: vectors from the Python model ----
        for (i = 1; i <= n; i = i + 1) begin
            {rule_sel, rgb} = {vec[i][25], vec[i][23:0]};
            #1;
            if (dmg !== vec[i][24]) begin
                errors = errors + 1;
                if (errors < 10) $display("  ERROR python vector %0d rgb=%h rule=%0d got %b exp %b",
                                          i, rgb, rule_sel, dmg, vec[i][24]);
            end
        end
        $display("  part 1: %0d Python-model vectors checked", n);

        // ---- Part 2: exhaustive ----
        if (!$test$plusargs("QUICK")) begin
            for (r = 0; r < 256; r = r + 1)
                for (g = 0; g < 256; g = g + 1)
                    for (b = 0; b < 256; b = b + 1) begin
                        rgb = {r[7:0], g[7:0], b[7:0]};
                        #1;
                        if (a_hit !== ref_a(r, g, b) || b_hit !== ref_b(r, g, b)) begin
                            errors = errors + 1;
                            if (errors < 10) $display("  ERROR exhaustive rgb=%h a=%b b=%b", rgb, a_hit, b_hit);
                        end
                        hits_a = hits_a + a_hit;
                        hits_b = hits_b + b_hit;
                    end
            // mux check
            rgb = 24'hD2C850; rule_sel = 0; #1; if (dmg !== a_hit) errors = errors + 1;
            rule_sel = 1; #1; if (dmg !== b_hit) errors = errors + 1;
            $display("  part 2: all 16,777,216 colours x 2 rules checked (A flags %0d, B flags %0d)",
                     hits_a, hits_b);
        end

        if (errors == 0) $display("PASS tb_colour_segmenter");
        else             $display("FAIL tb_colour_segmenter errors=%0d", errors);
        $finish;
    end
endmodule
