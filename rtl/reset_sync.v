`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// reset_sync -- asynchronous-assert / synchronous-deassert reset bridge.
//
// rst_n_async low  -> rst_n_sync goes low immediately (no clock needed).
// rst_n_async high -> rst_n_sync goes high on the 2nd rising clk edge, so the
//                     release of reset can never violate recovery/removal
//                     timing in the rest of the design.
// -----------------------------------------------------------------------------
module reset_sync (
    input  wire clk,
    input  wire rst_n_async,
    output wire rst_n_sync
);
    reg [1:0] sync_q;

    always @(posedge clk or negedge rst_n_async) begin
        if (!rst_n_async) sync_q <= 2'b00;
        else              sync_q <= {sync_q[0], 1'b1};
    end

    assign rst_n_sync = sync_q[1];
endmodule
`default_nettype wire
