`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// sage_controller -- per-zone severity classification and multi-frame
// confirmation. Produces one-cycle spray EVENTS; never drives outputs directly.
//
// Severity (input unit = 8-bit normalised score, see zone_accumulator):
//     score <  MEDIUM_THRESHOLD                    -> NORMAL (2'b00)
//     MEDIUM_THRESHOLD <= score < HIGH_THRESHOLD   -> MEDIUM (2'b01)
//     score >= HIGH_THRESHOLD                      -> HIGH   (2'b10)
//
// Confirmation policy = specification option A:
//   "any non-NORMAL severity for CONFIRM_FRAMES consecutive VALID frames,
//    then spray using the LATEST frame's severity".
//   A zone hovering on the MEDIUM/HIGH boundary therefore still gets sprayed
//   (option B would reset it forever).
//
// Streak rules, per zone, completely independent of the other zones:
//   valid frame, zone NORMAL       -> streak := 0 (and re-arm, ONE_SHOT mode)
//   valid frame, zone MEDIUM/HIGH  -> streak := min(streak + 1, CONFIRM_FRAMES)
//   rejected frame (frame_invalid) -> streak := 0 for ALL zones
//   run_enable = 0 (fault/e-stop)  -> streak := 0, re-armed, no events
//   no frame finishing (stall)     -> nothing changes
//
// Event rule when streak reaches CONFIRM_FRAMES on a valid frame:
//   ONE_SHOT = 0 (default, "sustained"): one event on that frame and on every
//       further consecutive qualifying frame -- a damaged area that stays in
//       view keeps being treated, at most one event per zone per frame.
//   ONE_SHOT = 1: one event only, then the zone is disarmed until it reports
//       a NORMAL frame (or a fault resets the controller).
// Events can only be generated on a scores_valid cycle, never on consecutive
// clocks, so a held condition cannot re-trigger every clock.
// -----------------------------------------------------------------------------
module sage_controller #(
    parameter [7:0]   MEDIUM_THRESHOLD = 8'd100,
    parameter [7:0]   HIGH_THRESHOLD   = 8'd180,
    parameter integer CONFIRM_FRAMES   = 3,       // >= 1
    parameter integer ONE_SHOT         = 0,
    // derived -- do not override
    parameter integer SW = $clog2(CONFIRM_FRAMES + 1)
) (
    input  wire          clk,
    input  wire          rst_n,
    input  wire          run_enable,      // synchronous enable from fault_manager
    input  wire          scores_valid,
    input  wire          frame_invalid,
    input  wire [31:0]   scores,          // {score3, score2, score1, score0}
    output wire [3:0]    evt_start,       // one-cycle spray request per zone
    output wire [3:0]    evt_high,        // severity of that request: 1 = HIGH
    output wire [7:0]    severity,        // {sev3, sev2, sev1, sev0}, last valid frame
    output wire [4*SW-1:0] streak,        // debug: consecutive qualifying frames
    output wire [3:0]    armed            // debug: zone may fire (ONE_SHOT mode)
);
    localparam [1:0] SEV_NORMAL = 2'b00;
    localparam [1:0] SEV_MEDIUM = 2'b01;
    localparam [1:0] SEV_HIGH   = 2'b10;

    localparam [31:0]   CONF_32 = CONFIRM_FRAMES;
    localparam [SW-1:0] CONF    = CONF_32[SW-1:0];

    genvar z;
    generate
        for (z = 0; z < 4; z = z + 1) begin : g_zone
            wire [7:0]    s        = scores[8*z +: 8];
            wire          is_high  = (s >= HIGH_THRESHOLD);
            wire          is_med   = (s >= MEDIUM_THRESHOLD);
            wire          qualify  = is_med;                  // any non-NORMAL
            wire [1:0]    sev_now  = is_high ? SEV_HIGH : (is_med ? SEV_MEDIUM : SEV_NORMAL);

            reg  [SW-1:0] streak_q;
            reg           armed_q;
            reg           evt_q;
            reg           evt_high_q;
            reg  [1:0]    sev_q;

            wire [SW-1:0] streak_inc = (streak_q >= CONF) ? CONF : (streak_q + 1'b1);
            wire          fire       = qualify && (streak_inc >= CONF) &&
                                       ((ONE_SHOT == 0) || armed_q);

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    streak_q   <= {SW{1'b0}};
                    armed_q    <= 1'b1;
                    evt_q      <= 1'b0;
                    evt_high_q <= 1'b0;
                    sev_q      <= SEV_NORMAL;
                end else begin
                    evt_q <= 1'b0;                            // events are 1-cycle
                    if (!run_enable) begin
                        streak_q <= {SW{1'b0}};
                        armed_q  <= 1'b1;
                    end else if (frame_invalid) begin
                        streak_q <= {SW{1'b0}};
                    end else if (scores_valid) begin
                        sev_q <= sev_now;
                        if (!qualify) begin
                            streak_q <= {SW{1'b0}};
                            armed_q  <= 1'b1;
                        end else begin
                            streak_q <= streak_inc;
                            if (fire) begin
                                evt_q      <= 1'b1;
                                evt_high_q <= is_high;
                                if (ONE_SHOT != 0) armed_q <= 1'b0;
                            end
                        end
                    end
                end
            end

            assign evt_start[z]           = evt_q;
            assign evt_high[z]            = evt_high_q;
            assign severity[2*z +: 2]     = sev_q;
            assign streak[SW*z +: SW]     = streak_q;
            assign armed[z]               = armed_q;
        end
    endgenerate
endmodule
`default_nettype wire
