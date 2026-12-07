`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_sage_ic_regress -- full-chip regression against the Python reference model.
//
// Drives the cycle-by-cycle stimulus from verification/gen_vectors.py and
// checks, against expect.hex:
//   * every frame result in order: valid/rejected, error code, 4 scores, 4 counts
//   * the controller event mask/severity exactly one cycle after each result
//   * no event at any other time
//   * every spray pulse: starts exactly one cycle after its event, lasts exactly
//     MEDIUM (5) or HIGH (10) clocks, never appears without an event
//   * protocol_error sticky flag behaviour
// Usage: vvp sim +VEC=build/vec
// -----------------------------------------------------------------------------
module tb_sage_ic_regress;
    localparam integer MAXB = 1 << 21;
    localparam integer MAXR = 4096;

    reg clk = 1'b0;
    always #20 clk = ~clk;                         // 25 MHz

    reg         rst_n = 1'b0;
    reg  [23:0] rgb_data = 24'd0;
    reg         pixel_valid = 0, frame_start = 0, line_end = 0, frame_end = 0;
    reg         frame_abort = 0, rule_sel = 1, emergency_stop = 0;
    reg         external_fault = 0, fault_clear = 0;

    wire [3:0]  spray_out;
    wire        frame_done, protocol_error, fault_active;
    wire        sv, fi;
    wire [2:0]  ec;
    wire [31:0] scores;
    wire [51:0] counts;
    wire [7:0]  sev;
    wire [7:0]  streak;
    wire [3:0]  armed, evt, evt_high, busy, merged;
    wire        latched, run_en, factive, rule_act;

    sage_ic_core dut (
        .clk(clk), .rst_n(rst_n), .rgb_data(rgb_data), .pixel_valid(pixel_valid),
        .frame_start(frame_start), .line_end(line_end), .frame_end(frame_end),
        .frame_abort(frame_abort), .rule_sel(rule_sel), .emergency_stop(emergency_stop),
        .external_fault(external_fault), .fault_clear(fault_clear),
        .spray_out(spray_out), .frame_done(frame_done), .protocol_error(protocol_error),
        .fault_active(fault_active),
        .dbg_scores_valid(sv), .dbg_frame_invalid(fi), .dbg_err_code(ec),
        .dbg_scores(scores), .dbg_counts(counts), .dbg_severity(sev), .dbg_streak(streak),
        .dbg_armed(armed), .dbg_evt_start(evt), .dbg_evt_high(evt_high),
        .dbg_pulse_busy(busy), .dbg_pulse_merged(merged), .dbg_fault_latched(latched),
        .dbg_run_enable(run_en), .dbg_frame_active(factive), .dbg_rule_active(rule_act)
    );

    reg [32:0] stim [0:MAXB-1];
    reg [31:0] expv [0:12*MAXR];
    integer nbeats, nres, k, i, c, errors, pulses, fd, dummy;
    integer pend_evt, pend_high, pend_valid;
    integer exp_len [0:3];
    integer run_len [0:3];
    reg [3:0] evt_prev;
    reg [8*256-1:0] vec;

    task fail(input [8*120-1:0] msg);
        begin
            errors = errors + 1;
            if (errors < 30) $display("  ERROR @%0t: %0s", $time, msg);
        end
    endtask

    // ---------------- checker (samples at negedge) ----------------
    integer z;
    always @(negedge clk) if (rst_n) begin
        // event check: only allowed the cycle right after a valid frame result
        if (pend_valid) begin
            if (evt !== pend_evt[3:0])
                begin fail("event mask mismatch"); $display("    got %b exp %b (result %0d)", evt, pend_evt[3:0], k-1); end
            if ((evt_high & pend_evt[3:0]) !== pend_high[3:0])
                begin fail("event severity mismatch"); $display("    got %b exp %b", evt_high & pend_evt[3:0], pend_high[3:0]); end
            for (z = 0; z < 4; z = z + 1)
                if (pend_evt[z]) exp_len[z] = pend_high[z] ? 10 : 5;
            pend_valid = 0;
        end else if (evt !== 4'b0000) begin
            fail("unexpected spray event");
        end

        // frame results
        if (sv && fi) fail("scores_valid and frame_invalid together");
        if (sv || fi) begin
            if (k >= nres) fail("more frame results than expected");
            else begin
                if (sv !== expv[1 + 12*k][0]) begin
                    fail("valid/rejected mismatch");
                    $display("    result %0d: got sv=%b fi=%b ec=%0d, exp valid=%0d err=%0d",
                             k, sv, fi, ec, expv[1+12*k], expv[2+12*k]);
                end else if (sv) begin
                    for (z = 0; z < 4; z = z + 1) begin
                        if (scores[8*z +: 8] !== expv[3 + 12*k + z][7:0]) begin
                            fail("score mismatch");
                            $display("    result %0d zone %0d: got %0d exp %0d", k, z, scores[8*z +: 8], expv[3+12*k+z]);
                        end
                        if (counts[13*z +: 13] !== expv[7 + 12*k + z][12:0]) begin
                            fail("count mismatch");
                            $display("    result %0d zone %0d: got %0d exp %0d", k, z, counts[13*z +: 13], expv[7+12*k+z]);
                        end
                    end
                    pend_evt   = expv[11 + 12*k];
                    pend_high  = expv[12 + 12*k];
                    pend_valid = 1;
                end else begin
                    // frame_invalid: code is registered with the pulse
                    if (ec !== expv[2 + 12*k][2:0]) begin
                        fail("error code mismatch");
                        $display("    result %0d: got %0d exp %0d", k, ec, expv[2+12*k]);
                    end
                end
            end
            k = k + 1;
        end

        // spray pulses: exact width, start exactly 1 cycle after the event
        for (z = 0; z < 4; z = z + 1) begin
            if (spray_out[z]) begin
                if (run_len[z] == 0 && !evt_prev[z]) fail("spray rose without an event the cycle before");
                run_len[z] = run_len[z] + 1;
            end else if (run_len[z] != 0) begin
                if (run_len[z] != exp_len[z]) begin
                    fail("pulse width mismatch");
                    $display("    zone %0d: got %0d exp %0d", z, run_len[z], exp_len[z]);
                end
                pulses = pulses + 1;
                run_len[z] = 0;
            end
        end
        evt_prev = evt;
    end

    // protocol_error sticky flag: checked one cycle after each result
    reg sv_d = 0, fi_d = 0;
    always @(negedge clk) begin
        if (rst_n) begin
            if (fi_d && protocol_error !== 1'b1) fail("protocol_error not set after rejection");
            if (sv_d && protocol_error !== 1'b0) fail("protocol_error not cleared by good frame");
        end
        sv_d = sv; fi_d = fi;
    end

    // ---------------- stimulus ----------------
    initial begin
        errors = 0; k = 0; pulses = 0; pend_valid = 0; pend_evt = 0; pend_high = 0;
        evt_prev = 0;
        for (c = 0; c < 4; c = c + 1) begin exp_len[c] = 0; run_len[c] = 0; end
        if (!$value$plusargs("VEC=%s", vec)) vec = "build/vec";
        fd = $fopen({vec, "/stim.hex"}, "r");
        if (fd == 0) begin $display("FAIL cannot open %0s/stim.hex", vec); $finish; end
        dummy = $fscanf(fd, "%h", nbeats); $fclose(fd);
        fd = $fopen({vec, "/expect.hex"}, "r");
        dummy = $fscanf(fd, "%h", nres); $fclose(fd);
        $readmemh({vec, "/stim.hex"}, stim, 0, nbeats);
        $readmemh({vec, "/expect.hex"}, expv, 0, 12*nres);
        $display("tb_sage_ic_regress: %0d beats, %0d expected frame results", nbeats, nres);

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        for (i = 1; i <= nbeats; i = i + 1) begin
            {fault_clear, external_fault, emergency_stop, rule_sel, frame_abort,
             frame_end, line_end, frame_start, pixel_valid, rgb_data} = stim[i];
            @(negedge clk);
        end
        pixel_valid = 0; frame_start = 0; line_end = 0; frame_end = 0; frame_abort = 0;
        repeat (40) @(negedge clk);

        if (k != nres) begin
            errors = errors + 1;
            $display("  ERROR: saw %0d frame results, expected %0d", k, nres);
        end
        for (c = 0; c < 4; c = c + 1)
            if (run_len[c] != 0) begin errors = errors + 1; $display("  ERROR: pulse still running on %0d", c); end

        if (errors == 0)
            $display("PASS tb_sage_ic_regress (%0d frame results, %0d spray pulses checked)", k, pulses);
        else
            $display("FAIL tb_sage_ic_regress errors=%0d", errors);
        $finish;
    end
endmodule
