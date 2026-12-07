`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_pixel_interface -- frame protocol, coordinates and every error path.
// Each pixel carries its own raster index in rgb_data, so on every accepted
// pixel the checker knows the exact (x, y) it must have been assigned.
// -----------------------------------------------------------------------------
module tb_pixel_interface;
    localparam integer N = 128 * 128;
    localparam [2:0] E_ABORT = 1, E_SOF = 2, E_EOL = 3, E_EOFE = 4, E_EOFM = 5, E_STRAY = 6;

    reg clk = 0;
    always #20 clk = ~clk;

    reg rst_n = 0, pv = 0, sof = 0, eol = 0, eof = 0, abort = 0;
    reg [23:0] rgb = 0;
    wire [23:0] pix_rgb;
    wire acc, first, ok, err, active;
    wire [1:0] zone;
    wire [2:0] code;
    wire [6:0] nx, ny;

    pixel_interface dut (
        .clk(clk), .rst_n(rst_n), .pixel_valid(pv), .frame_start(sof), .line_end(eol),
        .frame_end(eof), .frame_abort(abort), .rgb_data(rgb), .pix_rgb(pix_rgb),
        .pix_accept(acc), .pix_first(first), .pix_zone(zone), .frame_ok(ok),
        .frame_err(err), .err_code(code), .frame_active(active), .next_x(nx), .next_y(ny));

    integer errors = 0, n_ok = 0, n_err = 0, n_acc = 0;
    reg [2:0] last_code = 0;
    integer idx, ex, ey;
    reg check_coords = 1;

    task fail(input [8*100-1:0] m);
        begin errors = errors + 1; if (errors < 25) $display("  ERROR @%0t: %0s", $time, m); end
    endtask

    // -------- monitor: sample combinational outputs just before the edge --------
    always @(negedge clk) if (rst_n) begin
        if (ok && err) fail("frame_ok and frame_err together");
        if (ok && !acc) fail("frame_ok without accept");
        if (acc) begin
            n_acc = n_acc + 1;
            if (check_coords) begin
                idx = pix_rgb;                     // raster index carried in the data
                ex = idx % 128; ey = idx / 128;
                if (zone !== {ey >= 64, ex >= 64}) fail("wrong zone");
                if (first !== (idx == 0)) fail("pix_first wrong");
                if (ok !== (idx == N - 1)) fail("frame_ok on wrong pixel");
            end
        end
        if (ok) n_ok = n_ok + 1;
        if (err) begin n_err = n_err + 1; last_code = code; end
    end

    // coordinates after each accepted pixel (checked at the following negedge)
    reg acc_d = 0; integer idx_d = 0;
    always @(posedge clk) begin acc_d <= acc & check_coords; idx_d <= pix_rgb; end
    always @(negedge clk) if (rst_n && acc_d) begin
        if (idx_d == N - 1) begin
            if (nx !== 0 || ny !== 0 || active) fail("state not idle after last pixel");
        end else if (nx !== (idx_d + 1) % 128 || ny !== (idx_d + 1) / 128 || !active)
            fail("next coordinate wrong");
    end

    // -------- drivers --------
    task beat(input v, input s, input l, input e, input [23:0] d);
        begin pv = v; sof = s; eol = l; eof = e; rgb = d; @(negedge clk); pv = 0; sof = 0; eol = 0; eof = 0; end
    endtask

    // Send a frame. kind: 0 good, 1 stop at pos (no EOF), 2 EOL missing at pos,
    // 3 EOL early at pos, 4 EOF early at pos, 5 EOF missing at last pixel,
    // 6 abort at pos. stall_every: insert a stall after every k pixels (0 = none)
    task frame(input integer kind, input integer pos, input integer stall_every);
        integer i, x, y, l, e;
        begin
            for (i = 0; i < N; i = i + 1) begin
                x = i % 128; y = i / 128;
                l = (x == 127); e = (i == N - 1);
                if (i == pos) begin
                    if (kind == 1) i = N;                         // truncate
                    else if (kind == 2) l = 0;
                    else if (kind == 3) l = 1;
                    else if (kind == 4) begin l = 1; e = 1; end
                    else if (kind == 5) e = 0;
                    else if (kind == 6) begin abort = 1; @(negedge clk); abort = 0; i = N; end
                end
                if (i < N) begin
                    beat(1, i == 0, l[0], e[0], i[23:0]);
                    if (stall_every != 0 && (i % stall_every) == 0) begin
                        pv = 0; @(negedge clk); @(negedge clk);
                    end
                end
            end
        end
    endtask

    task expect_counts(input integer okc, input integer errc, input [2:0] c, input [8*80-1:0] name);
        begin
            repeat (3) @(negedge clk);
            if (n_ok !== okc || n_err !== errc || (errc > 0 && last_code !== c)) begin
                fail(name);
                $display("    ok=%0d (exp %0d) err=%0d (exp %0d) code=%0d (exp %0d)",
                         n_ok, okc, n_err, errc, last_code, c);
            end else $display("  ok  %0s", name);
            n_ok = 0; n_err = 0; last_code = 0;
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        if (active || nx !== 0 || ny !== 0 || acc || err) fail("reset values");
        rst_n = 1; @(negedge clk);

        frame(0, -1, 0);                    expect_counts(1, 0, 0, "good frame");
        frame(0, -1, 7);                    expect_counts(1, 0, 0, "good frame with stalls");
        frame(0, -1, 0); frame(0, -1, 0);   expect_counts(2, 0, 0, "two back-to-back frames, zero gap");
        frame(4, 50*128+127, 0);            expect_counts(0, 1, E_EOFE, "too few pixels: EOF early");
        frame(1, 9000, 0); frame(0, -1, 0); expect_counts(1, 1, E_SOF, "truncated frame + resync on next SOF");
        frame(5, N-1, 0);                   // EOF missing on pixel 16383 ...
        repeat (128) beat(1, 0, 0, 0, 24'd7); // ... and the source sends an extra row
        frame(0, -1, 0);                    expect_counts(1, 1, E_EOFM, "too many pixels: EOF missing, extra row swallowed, next frame ok");
        frame(2, 5*128+127, 0);             expect_counts(0, 1, E_EOL, "EOL missing at end of row");
        frame(3, 7*128+3, 0);               expect_counts(0, 1, E_EOL, "EOL early (short line)");
        frame(6, 4321, 3);                  expect_counts(0, 1, E_ABORT, "abort mid-frame (with stalls)");
        repeat (50) beat(1, 0, 0, 0, 24'd9); expect_counts(0, 0, 0, "rest of aborted frame swallowed silently");
        frame(0, -1, 0);                    expect_counts(1, 0, 0, "frame after abort");
        repeat (5) beat(1, 0, 0, 0, 24'd5); expect_counts(0, 1, E_STRAY, "5 stray pixels after a frame -> exactly one error");
        frame(0, -1, 0);                    expect_counts(1, 0, 0, "frame after stray burst");
        abort = 1; @(negedge clk); abort = 0; expect_counts(0, 0, 0, "abort while idle is harmless");
        frame(0, -1, 0);                    expect_counts(1, 0, 0, "frame after idle abort");
        // SOF without pixel_valid must be ignored
        pv = 0; sof = 1; @(negedge clk); sof = 0; expect_counts(0, 0, 0, "SOF without valid ignored");
        // malformed first pixel (EOL on pixel 0)
        beat(1, 1, 1, 0, 24'd0);            expect_counts(0, 1, E_EOL, "EOL on first pixel");
        // abort in the same cycle as a valid pixel: pixel discarded, frame rejected
        beat(1, 1, 0, 0, 24'd0); pv = 1; abort = 1; rgb = 1; @(negedge clk); pv = 0; abort = 0;
        expect_counts(0, 1, E_ABORT, "abort coincident with pixel");
        // reset in the middle of a frame
        beat(1, 1, 0, 0, 24'd0);
        for (idx = 1; idx <= 10; idx = idx + 1) beat(1, 0, 0, 0, idx[23:0]);
        rst_n = 0; @(negedge clk); rst_n = 1; @(negedge clk);
        if (active) fail("active after reset");
        n_acc = 0; n_ok = 0; n_err = 0;
        frame(0, -1, 0);                    expect_counts(1, 0, 0, "good frame after mid-frame reset");
        if (n_acc !== N) fail("accept count after reset frame");

        if (errors == 0) $display("PASS tb_pixel_interface");
        else             $display("FAIL tb_pixel_interface errors=%0d", errors);
        $finish;
    end
endmodule
