`timescale 1ns/1ps
`default_nettype none
// -----------------------------------------------------------------------------
// colour_segmenter -- purely combinational per-pixel colour classification.
//
// THIS IS A COLOUR HEURISTIC, NOT A VALIDATED PLANT-DISEASE CLASSIFIER.
//
// Both candidate rules from the specification are implemented exactly as
// written and are NOT merged. rule_sel chooses one of them:
//
//   rule_sel = 0 : Candidate A, yellow-or-brown
//       yellow = R >= A_Y_R_MIN  && G >= A_Y_G_MIN && B <= A_Y_B_MAX
//       brown  = R >= A_BR_R_MIN && R > G && G > B && G <= A_BR_G_MAX
//       hit    = yellow | brown
//
//   rule_sel = 1 : Candidate B, red-dominant          (recommended default)
//       hit    = R > B_TR && R > G + B_DELTA_RG
//       G + B_DELTA_RG is evaluated in 9 bits, so it can never wrap.
//
// RGB888 packing: rgb[23:16] = R, rgb[15:8] = G, rgb[7:0] = B (unsigned).
// The module keeps no state and does no counting.
// -----------------------------------------------------------------------------
module colour_segmenter #(
    // Candidate A
    parameter [7:0] A_Y_R_MIN  = 8'd150,
    parameter [7:0] A_Y_G_MIN  = 8'd120,
    parameter [7:0] A_Y_B_MAX  = 8'd130,
    parameter [7:0] A_BR_R_MIN = 8'd70,
    parameter [7:0] A_BR_G_MAX = 8'd170,
    // Candidate B
    parameter [7:0] B_TR       = 8'd120,
    parameter [7:0] B_DELTA_RG = 8'd24
) (
    input  wire [23:0] rgb,
    input  wire        rule_sel,
    output wire        damage_pixel,
    output wire        rule_a_hit,   // debug: candidate A result
    output wire        rule_b_hit    // debug: candidate B result
);
    wire [7:0] r = rgb[23:16];
    wire [7:0] g = rgb[15:8];
    wire [7:0] b = rgb[7:0];

    // ---- Candidate A: yellow OR brown --------------------------------------
    wire yellow = (r >= A_Y_R_MIN) && (g >= A_Y_G_MIN) && (b <= A_Y_B_MAX);
    wire brown  = (r >= A_BR_R_MIN) && (r > g) && (g > b) && (g <= A_BR_G_MAX);
    assign rule_a_hit = yellow | brown;

    // ---- Candidate B: red-dominant (9-bit compare, no 8-bit overflow) ------
    wire [8:0] g_plus_delta = {1'b0, g} + {1'b0, B_DELTA_RG};
    assign rule_b_hit = (r > B_TR) && ({1'b0, r} > g_plus_delta);

    assign damage_pixel = rule_sel ? rule_b_hit : rule_a_hit;
endmodule
`default_nettype wire
