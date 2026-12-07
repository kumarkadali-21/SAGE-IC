`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// sage_ic_top -- PHYSICAL VIEW. Only the pins the chip actually needs.
// This is the LibreLane DESIGN_NAME. Debug ports of the core are left open
// and the logic that only fed them is removed by synthesis.
//
//   Inputs  (35): clk, rst_n, rgb_data[23:0], pixel_valid, frame_start,
//                 line_end, frame_end, frame_abort, rule_sel,
//                 emergency_stop, external_fault, fault_clear
//   Outputs  (7): spray_out[3:0], frame_done, protocol_error, fault_active
// -----------------------------------------------------------------------------
module sage_ic_top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [23:0] rgb_data,
    input  wire        pixel_valid,
    input  wire        frame_start,
    input  wire        line_end,
    input  wire        frame_end,
    input  wire        frame_abort,
    input  wire        rule_sel,
    input  wire        emergency_stop,
    input  wire        external_fault,
    input  wire        fault_clear,
    output wire [3:0]  spray_out,
    output wire        frame_done,
    output wire        protocol_error,
    output wire        fault_active
);
    /* verilator lint_off PINCONNECTEMPTY */
    sage_ic_core u_core (
        .clk               (clk),
        .rst_n             (rst_n),
        .rgb_data          (rgb_data),
        .pixel_valid       (pixel_valid),
        .frame_start       (frame_start),
        .line_end          (line_end),
        .frame_end         (frame_end),
        .frame_abort       (frame_abort),
        .rule_sel          (rule_sel),
        .emergency_stop    (emergency_stop),
        .external_fault    (external_fault),
        .fault_clear       (fault_clear),
        .spray_out         (spray_out),
        .frame_done        (frame_done),
        .protocol_error    (protocol_error),
        .fault_active      (fault_active),
        .dbg_scores_valid  (),
        .dbg_frame_invalid (),
        .dbg_err_code      (),
        .dbg_scores        (),
        .dbg_counts        (),
        .dbg_severity      (),
        .dbg_streak        (),
        .dbg_armed         (),
        .dbg_evt_start     (),
        .dbg_evt_high      (),
        .dbg_pulse_busy    (),
        .dbg_pulse_merged  (),
        .dbg_fault_latched (),
        .dbg_run_enable    (),
        .dbg_frame_active  (),
        .dbg_rule_active   ()
    );
    /* verilator lint_on PINCONNECTEMPTY */
endmodule
`default_nettype wire
