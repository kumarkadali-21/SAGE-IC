`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// pulse_generator -- four independent, exactly-timed spray pulses.
//
//   start[i] & !high[i]  -> spray_req[i] high for exactly MEDIUM_CYCLES clocks
//   start[i] &  high[i]  -> spray_req[i] high for exactly HIGH_CYCLES   clocks
//   (NORMAL severity never produces a start event, so it never pulses.)
//
// Timing: start sampled at edge E0 -> output high from E0 to E0+N (N clocks).
//
// Re-trigger policy (no event is ever silently dropped):
//   A start that arrives while the channel is busy reloads the remaining time
//   with max(remaining, requested). The pulse is extended so the newest event
//   still gets its full duration, but a MEDIUM event can never shorten a HIGH
//   pulse that is already running. merged[i] pulses for one cycle whenever
//   this happens so it is observable.
//
// Counter width is derived from the longest pulse, so MEDIUM_CYCLES and
// HIGH_CYCLES can be scaled to real valve times (e.g. 12_500_000 = 0.5 s at
// 25 MHz) without overflow.
//
// Safety: run_enable = 0 clears every channel synchronously (a pulse is never
// resumed after a fault). safety_ok gates the physical outputs combinationally
// for immediate suppression. spray_req is a flop output, so spray_out is
// glitch-free apart from the intended safety cut-off.
// -----------------------------------------------------------------------------
module pulse_generator #(
    parameter integer MEDIUM_CYCLES = 5,
    parameter integer HIGH_CYCLES   = 10
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       run_enable,   // synchronous: 0 clears all channels
    input  wire       safety_ok,    // combinational output gate
    input  wire [3:0] start,
    input  wire [3:0] high,
    output wire [3:0] spray_out,    // physical outputs (gated)
    output wire [3:0] busy,         // ungated internal pulse state
    output wire [3:0] merged        // debug: start arrived while busy
);
    localparam integer MAXC = (HIGH_CYCLES > MEDIUM_CYCLES) ? HIGH_CYCLES : MEDIUM_CYCLES;
    localparam integer CW   = (MAXC < 2) ? 1 : $clog2(MAXC + 1);

    localparam [31:0]   MED_32  = MEDIUM_CYCLES;
    localparam [31:0]   HIGH_32 = HIGH_CYCLES;
    localparam [CW-1:0] MED_LEN  = MED_32[CW-1:0];
    localparam [CW-1:0] HIGH_LEN = HIGH_32[CW-1:0];

    genvar c;
    generate
        for (c = 0; c < 4; c = c + 1) begin : g_ch
            reg  [CW-1:0] cnt_q;      // clocks still to output, including this one
            reg           active_q;   // registered (cnt_q != 0)
            reg           merged_q;

            wire [CW-1:0] req_len = high[c] ? HIGH_LEN : MED_LEN;
            wire [CW-1:0] dec     = (cnt_q != {CW{1'b0}}) ? (cnt_q - 1'b1) : {CW{1'b0}};
            wire [CW-1:0] loaded  = (req_len > dec) ? req_len : dec;
            wire [CW-1:0] cnt_d   = !run_enable ? {CW{1'b0}} :
                                    start[c]    ? loaded     : dec;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    cnt_q    <= {CW{1'b0}};
                    active_q <= 1'b0;
                    merged_q <= 1'b0;
                end else begin
                    cnt_q    <= cnt_d;
                    active_q <= (cnt_d != {CW{1'b0}});
                    merged_q <= run_enable && start[c] && active_q;
                end
            end

            assign busy[c]      = active_q;
            assign spray_out[c] = active_q & safety_ok;
            assign merged[c]    = merged_q;
        end
    endgenerate
endmodule
`default_nettype wire
