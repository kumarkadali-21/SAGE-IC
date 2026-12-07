`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// sage_ic_core -- complete SAGE-IC datapath + control, FUNCTIONAL VIEW.
// Exposes every useful internal result as a debug port for simulation.
// The physical chip (sage_ic_top) instantiates this and leaves the debug
// ports unconnected; synthesis then removes the debug-only registers.
//
//   pins -> pixel_interface -> colour_segmenter -> zone_accumulator
//        -> sage_controller -> pulse_generator -> (AND safety_ok) -> spray_out
//                                 fault_manager --^
//
// Latency (one pixel per clock, no stalls):
//   final pixel on pins at cycle t     -> scores_valid high in cycle t+3
//   spray_out rises in cycle t+5 (event registered in controller, then pulse).
// -----------------------------------------------------------------------------
module sage_ic_core #(
    // colour rule constants (see colour_segmenter)
    parameter [7:0]   A_Y_R_MIN        = 8'd150,
    parameter [7:0]   A_Y_G_MIN        = 8'd120,
    parameter [7:0]   A_Y_B_MAX        = 8'd130,
    parameter [7:0]   A_BR_R_MIN       = 8'd70,
    parameter [7:0]   A_BR_G_MAX       = 8'd170,
    parameter [7:0]   B_TR             = 8'd120,
    parameter [7:0]   B_DELTA_RG       = 8'd24,
    // controller
    parameter [7:0]   MEDIUM_THRESHOLD = 8'd100,
    parameter [7:0]   HIGH_THRESHOLD   = 8'd180,
    parameter integer CONFIRM_FRAMES   = 3,
    parameter integer ONE_SHOT         = 0,
    // pulse widths in clock cycles
    parameter integer MEDIUM_CYCLES    = 5,
    parameter integer HIGH_CYCLES      = 10,
    // image geometry (frozen at 128 x 128; smaller only for experiments)
    parameter integer IMG_W            = 128,
    parameter integer IMG_H            = 128,
    // derived -- do not override
    parameter integer CNT_W = $clog2((IMG_W / 2) * (IMG_H / 2) + 1),
    parameter integer SW    = $clog2(CONFIRM_FRAMES + 1)
) (
    // ---------------- physical interface ----------------
    input  wire          clk,
    input  wire          rst_n,
    input  wire [23:0]   rgb_data,
    input  wire          pixel_valid,
    input  wire          frame_start,
    input  wire          line_end,
    input  wire          frame_end,
    input  wire          frame_abort,
    input  wire          rule_sel,
    input  wire          emergency_stop,
    input  wire          external_fault,
    input  wire          fault_clear,
    output wire [3:0]    spray_out,
    output wire          frame_done,       // = scores_valid
    output wire          protocol_error,   // sticky: last frame result was a rejection
    output wire          fault_active,
    // ---------------- debug (functional view only) ----------------
    output wire          dbg_scores_valid,
    output wire          dbg_frame_invalid,
    output wire [2:0]    dbg_err_code,
    output wire [31:0]   dbg_scores,
    output wire [4*CNT_W-1:0] dbg_counts,
    output wire [7:0]    dbg_severity,
    output wire [4*SW-1:0] dbg_streak,
    output wire [3:0]    dbg_armed,
    output wire [3:0]    dbg_evt_start,
    output wire [3:0]    dbg_evt_high,
    output wire [3:0]    dbg_pulse_busy,
    output wire [3:0]    dbg_pulse_merged,
    output wire          dbg_fault_latched,
    output wire          dbg_run_enable,
    output wire          dbg_frame_active,
    output wire          dbg_rule_active
);
    localparam integer CW = $clog2((IMG_W > IMG_H) ? IMG_W : IMG_H);

    // ---------------- reset ----------------
    wire rst_n_s;
    reset_sync u_rst (.clk(clk), .rst_n_async(rst_n), .rst_n_sync(rst_n_s));

    // ---------------- safety ----------------
    wire safety_ok, run_enable, fault_latched;
    fault_manager u_fault (
        .clk            (clk),
        .rst_n          (rst_n_s),
        .emergency_stop (emergency_stop),
        .external_fault (external_fault),
        .fault_clear    (fault_clear),
        .safety_ok      (safety_ok),
        .run_enable     (run_enable),
        .fault_latched  (fault_latched),
        .fault_active   (fault_active)
    );

    // ---------------- pixel interface ----------------
    wire [23:0]   pix_rgb;
    wire          pix_accept, pix_first, frame_ok, frame_err;
    wire [1:0]    pix_zone;
    wire [2:0]    pi_err_code;
    wire          frame_active;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [CW-1:0] next_x, next_y;      // debug only
    /* verilator lint_on UNUSEDSIGNAL */

    pixel_interface #(.IMG_W(IMG_W), .IMG_H(IMG_H), .CW(CW)) u_if (
        .clk          (clk),
        .rst_n        (rst_n_s),
        .pixel_valid  (pixel_valid),
        .frame_start  (frame_start),
        .line_end     (line_end),
        .frame_end    (frame_end),
        .frame_abort  (frame_abort),
        .rgb_data     (rgb_data),
        .pix_rgb      (pix_rgb),
        .pix_accept   (pix_accept),
        .pix_first    (pix_first),
        .pix_zone     (pix_zone),
        .frame_ok     (frame_ok),
        .frame_err    (frame_err),
        .err_code     (pi_err_code),
        .frame_active (frame_active),
        .next_x       (next_x),
        .next_y       (next_y)
    );

    // ---------------- rule select: synchronised, frozen per frame ----------------
    wire rule_sel_s;
    reg  rule_frame_q;
    sync_2ff #(.W(1)) u_rule_sync (.clk(clk), .rst_n(rst_n_s), .d(rule_sel), .q(rule_sel_s));

    always @(posedge clk or negedge rst_n_s) begin
        if (!rst_n_s)       rule_frame_q <= 1'b1;          // default: candidate B
        else if (pix_first) rule_frame_q <= rule_sel_s;
    end
    wire rule_active = pix_first ? rule_sel_s : rule_frame_q;

    // ---------------- colour segmentation ----------------
    wire damage_pixel;
    /* verilator lint_off UNUSEDSIGNAL */
    wire rule_a_hit, rule_b_hit;       // debug only
    /* verilator lint_on UNUSEDSIGNAL */
    colour_segmenter #(
        .A_Y_R_MIN (A_Y_R_MIN), .A_Y_G_MIN (A_Y_G_MIN), .A_Y_B_MAX (A_Y_B_MAX),
        .A_BR_R_MIN(A_BR_R_MIN), .A_BR_G_MAX(A_BR_G_MAX),
        .B_TR      (B_TR),      .B_DELTA_RG(B_DELTA_RG)
    ) u_seg (
        .rgb          (pix_rgb),
        .rule_sel     (rule_active),
        .damage_pixel (damage_pixel),
        .rule_a_hit   (rule_a_hit),
        .rule_b_hit   (rule_b_hit)
    );

    // ---------------- zone accumulation + scores ----------------
    wire          scores_valid, frame_invalid;
    wire [2:0]    err_code;
    wire [31:0]   scores;
    wire [4*CNT_W-1:0] counts;

    zone_accumulator #(.IMG_W(IMG_W), .IMG_H(IMG_H)) u_acc (
        .clk           (clk),
        .rst_n         (rst_n_s),
        .pix_accept    (pix_accept),
        .pix_first     (pix_first),
        .pix_zone      (pix_zone),
        .damage_pixel  (damage_pixel),
        .frame_ok      (frame_ok),
        .frame_err     (frame_err),
        .err_code_in   (pi_err_code),
        .scores_valid  (scores_valid),
        .frame_invalid (frame_invalid),
        .err_code      (err_code),
        .scores        (scores),
        .counts        (counts)
    );

    // ---------------- controller ----------------
    wire [3:0]    evt_start, evt_high, armed;
    wire [7:0]    severity;
    wire [4*SW-1:0] streak;

    sage_controller #(
        .MEDIUM_THRESHOLD (MEDIUM_THRESHOLD),
        .HIGH_THRESHOLD   (HIGH_THRESHOLD),
        .CONFIRM_FRAMES   (CONFIRM_FRAMES),
        .ONE_SHOT         (ONE_SHOT)
    ) u_ctrl (
        .clk           (clk),
        .rst_n         (rst_n_s),
        .run_enable    (run_enable),
        .scores_valid  (scores_valid),
        .frame_invalid (frame_invalid),
        .scores        (scores),
        .evt_start     (evt_start),
        .evt_high      (evt_high),
        .severity      (severity),
        .streak        (streak),
        .armed         (armed)
    );

    // ---------------- pulse generation + safety gate ----------------
    wire [3:0] busy, merged;
    pulse_generator #(.MEDIUM_CYCLES(MEDIUM_CYCLES), .HIGH_CYCLES(HIGH_CYCLES)) u_pulse (
        .clk        (clk),
        .rst_n      (rst_n_s),
        .run_enable (run_enable),
        .safety_ok  (safety_ok),
        .start      (evt_start),
        .high       (evt_high),
        .spray_out  (spray_out),
        .busy       (busy),
        .merged     (merged)
    );

    // ---------------- status ----------------
    reg protocol_error_q;
    always @(posedge clk or negedge rst_n_s) begin
        if (!rst_n_s)           protocol_error_q <= 1'b0;
        else if (frame_invalid) protocol_error_q <= 1'b1;
        else if (scores_valid)  protocol_error_q <= 1'b0;
    end

    assign frame_done        = scores_valid;
    assign protocol_error    = protocol_error_q;

    assign dbg_scores_valid  = scores_valid;
    assign dbg_frame_invalid = frame_invalid;
    assign dbg_err_code      = err_code;
    assign dbg_scores        = scores;
    assign dbg_counts        = counts;
    assign dbg_severity      = severity;
    assign dbg_streak        = streak;
    assign dbg_armed         = armed;
    assign dbg_evt_start     = evt_start;
    assign dbg_evt_high      = evt_high;
    assign dbg_pulse_busy    = busy;
    assign dbg_pulse_merged  = merged;
    assign dbg_fault_latched = fault_latched;
    assign dbg_run_enable    = run_enable;
    assign dbg_frame_active  = frame_active;
    assign dbg_rule_active   = rule_frame_q;
endmodule
`default_nettype wire
