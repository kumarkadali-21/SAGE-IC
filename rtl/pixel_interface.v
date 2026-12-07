`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// pixel_interface -- registers the pixel-stream pins, tracks raster position
// and checks the frame protocol. Does NOT classify colour.
//
// PROTOCOL (all inputs synchronous to clk; side-band flags are only looked at
// when pixel_valid = 1, i.e. they describe the pixel on the same cycle):
//
//   frame_start (SOF) : 1 on the FIRST pixel of a frame, pixel (0,0)
//   line_end    (EOL) : 1 on the LAST pixel of every row,  pixel (W-1, y)
//   frame_end   (EOF) : 1 on the LAST pixel of the frame,  pixel (W-1, H-1)
//                       (that pixel therefore carries EOL and EOF together)
//   frame_abort       : 1 for one or more cycles to abandon the current frame
//                       (does not need pixel_valid). A pixel presented in the
//                       same cycle is discarded.
//   pixel_valid = 0   : stall; nothing advances.
//
// A frame is accepted only if every pixel carries exactly the expected flags.
// Any mismatch rejects the frame (one frame_err pulse), and the remainder of
// that frame is swallowed silently until the next SOF. A SOF while a frame is
// in progress rejects the old frame AND starts the new one (re-sync), so one
// truncated frame never costs two frames.
//
// PIPELINE: pins -> input register (1 cycle) -> checks below. All pix_* /
// frame_* outputs describe the pixel currently in the input register.
//
// err_code values (valid with frame_err):
//   1 ABORT        frame_abort while a frame was active
//   2 SOF_EARLY    new SOF before the active frame finished (too few pixels)
//   3 EOL_BAD      line_end missing at x = W-1, or present at x < W-1
//   4 EOF_EARLY    frame_end before pixel (W-1, H-1)           (too few pixels)
//   5 EOF_MISSING  pixel (W-1, H-1) arrived without frame_end  (too many pixels)
//   6 STRAY        pixel with no SOF while no frame was active
// -----------------------------------------------------------------------------
module pixel_interface #(
    parameter integer IMG_W = 128,   // must be even
    parameter integer IMG_H = 128,   // must be even
    parameter integer CW    = 7      // coordinate width: 2**CW >= max(IMG_W, IMG_H)
) (
    input  wire          clk,
    input  wire          rst_n,
    // ---- stream pins ----
    input  wire          pixel_valid,
    input  wire          frame_start,
    input  wire          line_end,
    input  wire          frame_end,
    input  wire          frame_abort,
    input  wire [23:0]   rgb_data,
    // ---- to datapath ----
    output wire [23:0]   pix_rgb,      // registered pixel data
    output reg           pix_accept,   // pixel belongs to a frame that is still good
    output reg           pix_first,    // accepted pixel is (0,0): clear accumulators
    output wire [1:0]    pix_zone,     // {y >= H/2, x >= W/2}
    output reg           frame_ok,     // accepted pixel completes a good frame
    output reg           frame_err,    // a frame was rejected on this pixel/cycle
    output reg  [2:0]    err_code,
    // ---- status / debug ----
    output wire          frame_active,
    output wire [CW-1:0] next_x,
    output wire [CW-1:0] next_y
);
    // ---------------- constants ----------------
    localparam [2:0] ERR_NONE        = 3'd0;
    localparam [2:0] ERR_ABORT       = 3'd1;
    localparam [2:0] ERR_SOF_EARLY   = 3'd2;
    localparam [2:0] ERR_EOL_BAD     = 3'd3;
    localparam [2:0] ERR_EOF_EARLY   = 3'd4;
    localparam [2:0] ERR_EOF_MISSING = 3'd5;
    localparam [2:0] ERR_STRAY       = 3'd6;

    localparam [1:0] S_IDLE    = 2'd0;   // between frames: a pixel without SOF is an error
    localparam [1:0] S_ACTIVE  = 2'd1;   // receiving a good frame
    localparam [1:0] S_DISCARD = 2'd2;   // swallowing a rejected frame until next SOF

    localparam [31:0] XMAX_32  = IMG_W - 1;
    localparam [31:0] YMAX_32  = IMG_H - 1;
    localparam [31:0] XHALF_32 = IMG_W / 2;
    localparam [31:0] YHALF_32 = IMG_H / 2;
    localparam [CW-1:0] XMAX   = XMAX_32[CW-1:0];
    localparam [CW-1:0] YMAX   = YMAX_32[CW-1:0];
    localparam [CW-1:0] XHALF  = XHALF_32[CW-1:0];
    localparam [CW-1:0] YHALF  = YHALF_32[CW-1:0];

    // ---------------- stage 0: input registers ----------------
    reg        in_v, in_sof, in_eol, in_eof, in_abort;
    reg [23:0] in_rgb;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            in_v     <= 1'b0;
            in_sof   <= 1'b0;
            in_eol   <= 1'b0;
            in_eof   <= 1'b0;
            in_abort <= 1'b0;
            in_rgb   <= 24'd0;
        end else begin
            in_v     <= pixel_valid;
            in_sof   <= frame_start;
            in_eol   <= line_end;
            in_eof   <= frame_end;
            in_abort <= frame_abort;
            in_rgb   <= rgb_data;
        end
    end

    assign pix_rgb = in_rgb;

    // ---------------- raster state ----------------
    reg [1:0]    state;
    reg [CW-1:0] x, y;            // coordinate the NEXT accepted pixel will get

    // Coordinate the pixel in the input register would occupy.
    wire [CW-1:0] cx = in_sof ? {CW{1'b0}} : x;
    wire [CW-1:0] cy = in_sof ? {CW{1'b0}} : y;

    wire exp_eol  = (cx == XMAX);
    wire exp_eof  = exp_eol && (cy == YMAX);
    wire marks_ok = (in_eol == exp_eol) && (in_eof == exp_eof);

    // Which marker went wrong (only meaningful when !marks_ok)
    wire [2:0] mark_err = ( in_eof && !exp_eof) ? ERR_EOF_EARLY   :
                          (!in_eof &&  exp_eof) ? ERR_EOF_MISSING :
                                                  ERR_EOL_BAD;

    assign pix_zone = { (cy >= YHALF), (cx >= XHALF) };

    // ---------------- per-cycle decision (combinational) ----------------
    always @* begin
        pix_accept = 1'b0;
        pix_first  = 1'b0;
        frame_ok   = 1'b0;
        frame_err  = 1'b0;
        err_code   = ERR_NONE;

        if (in_abort) begin
            if (state == S_ACTIVE) begin
                frame_err = 1'b1;
                err_code  = ERR_ABORT;
            end
        end else if (in_v) begin
            if (in_sof) begin
                // Start of a new frame. If one was active it was truncated.
                if (state == S_ACTIVE) begin
                    frame_err = 1'b1;
                    err_code  = ERR_SOF_EARLY;
                end
                if (marks_ok) begin
                    pix_accept = 1'b1;
                    pix_first  = 1'b1;
                end else if (state != S_ACTIVE) begin
                    frame_err = 1'b1;           // first pixel itself is malformed
                    err_code  = mark_err;
                end
            end else begin
                case (state)
                    S_ACTIVE: begin
                        if (marks_ok) begin
                            pix_accept = 1'b1;
                            frame_ok   = exp_eof;
                        end else begin
                            frame_err = 1'b1;
                            err_code  = mark_err;
                        end
                    end
                    S_IDLE: begin
                        frame_err = 1'b1;
                        err_code  = ERR_STRAY;
                    end
                    default: ;                  // S_DISCARD: swallow silently
                endcase
            end
        end
    end

    // ---------------- state update ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            x     <= {CW{1'b0}};
            y     <= {CW{1'b0}};
        end else if (in_abort) begin
            state <= S_DISCARD;
            x     <= {CW{1'b0}};
            y     <= {CW{1'b0}};
        end else if (in_v) begin
            if (pix_accept) begin
                if (frame_ok) begin
                    state <= S_IDLE;
                    x     <= {CW{1'b0}};
                    y     <= {CW{1'b0}};
                end else begin
                    state <= S_ACTIVE;
                    if (cx == XMAX) begin
                        x <= {CW{1'b0}};
                        y <= cy + 1'b1;
                    end else begin
                        x <= cx + 1'b1;
                        y <= cy;
                    end
                end
            end else if (frame_err) begin
                state <= S_DISCARD;
                x     <= {CW{1'b0}};
                y     <= {CW{1'b0}};
            end
        end
    end

    assign frame_active = (state == S_ACTIVE);
    assign next_x       = x;
    assign next_y       = y;
endmodule
`default_nettype wire
