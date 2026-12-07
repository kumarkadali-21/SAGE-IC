`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// sync_2ff -- two-flop synchroniser for slow, asynchronous level inputs
// (emergency stop, external fault, fault clear, rule select).
// Each bit is synchronised independently: only use it for signals whose bits
// do not need to be sampled coherently with each other.
// -----------------------------------------------------------------------------
module sync_2ff #(
    parameter integer W = 1
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [W-1:0] d,
    output wire [W-1:0] q
);
    reg [W-1:0] meta_q;
    reg [W-1:0] sync_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            meta_q <= {W{1'b0}};
            sync_q <= {W{1'b0}};
        end else begin
            meta_q <= d;
            sync_q <= meta_q;
        end
    end

    assign q = sync_q;
endmodule
`default_nettype wire
