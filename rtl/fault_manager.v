`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// fault_manager -- safety interlock. Highest priority in the design.
//
// Fault inputs: emergency_stop, external_fault (active high, asynchronous).
//
// Behaviour = LATCHED (chosen explicitly, like a machine e-stop):
//   * Either input high -> spray outputs forced low IMMEDIATELY through a
//     purely combinational gate (safety_ok), with no clock involved.
//   * The synchronised input sets fault_latched and drops run_enable, which
//     clears every confirmation streak and every running pulse.
//   * Releasing the input does NOT resume operation. Recovery requires a
//     RISING EDGE on fault_clear while both fault inputs are low, or a reset.
//     A fault_clear that is stuck high cannot auto-clear a later fault.
//   * After recovery the controller starts from zero: CONFIRM_FRAMES fresh
//     valid frames are needed before anything sprays. Nothing pending resumes.
//
// Frame-protocol errors are NOT safety faults here: they reject the frame
// and reset the confirmation streaks (see sage_controller), but they do not
// cut a pulse that was confirmed from earlier valid frames.
// -----------------------------------------------------------------------------
module fault_manager (
    input  wire clk,
    input  wire rst_n,              // synchronised reset
    input  wire emergency_stop,     // raw pin, asynchronous
    input  wire external_fault,     // raw pin, asynchronous
    input  wire fault_clear,        // raw pin, asynchronous
    output wire safety_ok,          // combinational output-gate enable
    output wire run_enable,         // synchronous enable for state machines
    output wire fault_latched,
    output wire fault_active        // = !safety_ok
);
    wire estop_s, extf_s, clr_s;

    sync_2ff #(.W(3)) u_sync (
        .clk   (clk),
        .rst_n (rst_n),
        .d     ({fault_clear, external_fault, emergency_stop}),
        .q     ({clr_s,       extf_s,         estop_s})
    );

    reg clr_s_q;
    reg latched_q;
    wire clr_rise = clr_s & ~clr_s_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            clr_s_q   <= 1'b0;
            latched_q <= 1'b0;
        end else begin
            clr_s_q <= clr_s;
            if (estop_s | extf_s)
                latched_q <= 1'b1;            // fault has priority over clear
            else if (clr_rise)
                latched_q <= 1'b0;
        end
    end

    assign run_enable    = rst_n & ~latched_q & ~estop_s & ~extf_s;
    assign safety_ok     = rst_n & ~latched_q & ~emergency_stop & ~external_fault;
    assign fault_latched = latched_q;
    assign fault_active  = ~safety_ok;
endmodule
`default_nettype wire
