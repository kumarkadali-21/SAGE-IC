`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// zone_accumulator -- four independent per-zone damage-pixel counters and the
// end-of-frame score calculation. Makes no spray decisions.
//
// Counting (edge E of an accepted pixel):
//     base_i  = pix_first ? 0 : cnt_i          (frame boundary clears)
//     cnt_i  <= base_i + (damage_pixel && pix_zone == i)
//   The first pixel of a frame is counted in the same edge that clears, so no
//   pixel is ever lost at either end of the frame.
//
// End of frame (no next-count trick needed):
//   edge E   : final pixel is counted, done_q <= 1
//   edge E+1 : count registers now include the final pixel; scores are
//              computed FROM THE REGISTERS and scores_valid pulses.
//   If the next frame's first pixel arrives at edge E+1 it overwrites cnt_i,
//   but the score logic samples the pre-edge register value, so back-to-back
//   frames with zero gap are handled correctly.
//
// Score unit (the ONLY unit the controller sees):
//     score_i = floor(255 * D_i / ZONE_PIXELS)      0..255, 8 bit
//   with ZONE_PIXELS = 4096 this is ((D << 8) - D) >> 12  (no multiplier).
//   Equivalent raw-count thresholds: score >= 100  <=>  D >= 1607
//                                    score >= 180  <=>  D >= 2892
//
// Rejected frames: frame_err is delayed by the same one stage as scores so
// that scores_valid and frame_invalid reach the controller in stream order and
// can never be high in the same cycle. A rejected frame never updates scores.
// -----------------------------------------------------------------------------
module zone_accumulator #(
    parameter integer IMG_W = 128,
    parameter integer IMG_H = 128,
    // derived -- do not override
    parameter integer CNT_W = $clog2((IMG_W / 2) * (IMG_H / 2) + 1)   // 13 bits for 4096
) (
    input  wire         clk,
    input  wire         rst_n,
    // from pixel_interface / colour_segmenter
    input  wire         pix_accept,
    input  wire         pix_first,
    input  wire [1:0]   pix_zone,
    input  wire         damage_pixel,
    input  wire         frame_ok,
    input  wire         frame_err,
    input  wire [2:0]   err_code_in,
    // frame result
    output reg          scores_valid,     // 1-cycle pulse: a good frame finished
    output reg          frame_invalid,    // 1-cycle pulse: a frame was rejected
    output reg  [2:0]   err_code,         // cause, held until next rejection
    output wire [31:0]  scores,           // {score3, score2, score1, score0}
    output wire [4*CNT_W-1:0] counts      // {count3 .. count0}, snapshot (debug)
);
    localparam integer ZONE_PIXELS = (IMG_W / 2) * (IMG_H / 2);
    localparam integer ZONE_SHIFT  = $clog2(ZONE_PIXELS);   // ZONE_PIXELS must be a power of 2
    localparam integer PROD_W      = CNT_W + 8;              // holds 255 * D

    // ---------------- working counters ----------------
    reg              done_q;
    reg              err_q;
    reg  [2:0]       err_code_q;

    genvar z;
    generate
        for (z = 0; z < 4; z = z + 1) begin : g_zone
            localparam [31:0] ZID_32 = z;
            wire [1:0]       zid  = ZID_32[1:0];
            reg  [CNT_W-1:0] cnt_q;   // working counter for this zone
            wire [CNT_W-1:0] base = pix_first ? {CNT_W{1'b0}} : cnt_q;
            wire             inc  = damage_pixel && (pix_zone == zid);
            reg  [7:0]       score_q;
            reg  [CNT_W-1:0] count_q;
            // score = floor(255 * D / 2**ZONE_SHIFT) = ((D << 8) - D) >> ZONE_SHIFT
            // Low ZONE_SHIFT bits are the discarded fraction (floor); the top
            // bit is always 0 because 255 * 4096 < 2**20.
            /* verilator lint_off UNUSEDSIGNAL */
            wire [PROD_W-1:0] prod    = {cnt_q, 8'd0} - {8'd0, cnt_q};
            /* verilator lint_on UNUSEDSIGNAL */
            wire [7:0]        score_d = prod[ZONE_SHIFT +: 8];

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    cnt_q <= {CNT_W{1'b0}};
                end else if (pix_accept) begin
                    cnt_q <= base + {{(CNT_W-1){1'b0}}, inc};
                end
            end

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    score_q <= 8'd0;
                    count_q <= {CNT_W{1'b0}};
                end else if (done_q) begin
                    score_q <= score_d;
                    count_q <= cnt_q;
                end
            end

            assign scores[8*z +: 8]         = score_q;
            assign counts[CNT_W*z +: CNT_W] = count_q;
        end
    endgenerate

    // ---------------- frame-result pipeline ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            done_q        <= 1'b0;
            err_q         <= 1'b0;
            err_code_q    <= 3'd0;
            scores_valid  <= 1'b0;
            frame_invalid <= 1'b0;
            err_code      <= 3'd0;
        end else begin
            done_q        <= frame_ok;
            err_q         <= frame_err;
            err_code_q    <= err_code_in;
            scores_valid  <= done_q;
            frame_invalid <= err_q;
            if (err_q) err_code <= err_code_q;
        end
    end
endmodule
`default_nettype wire
