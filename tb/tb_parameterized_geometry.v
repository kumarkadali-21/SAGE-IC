`timescale 1ns/1ps
`default_nettype none
// V4 geometry contract smoke test: non-default 32x16 raster, 16x8 quadrants.
// Exercises the real stream checker, classifier and score/count accumulator.
module tb_parameterized_geometry;
  localparam integer W=32, H=16, Z=(W/2)*(H/2), CW=$clog2((W>H)?W:H), CNT_W=$clog2(Z+1);
  reg clk=0; always #5 clk=~clk;
  reg rst_n=0, pixel_valid=0, frame_start=0, line_end=0, frame_end=0, frame_abort=0;
  reg [23:0] rgb_data=0;
  wire [23:0] pix_rgb;
  wire pix_accept,pix_first,frame_ok,frame_err,frame_active;
  wire [1:0] pix_zone; wire [2:0] err_code;
  wire [CW-1:0] next_x,next_y;
  wire damage_pixel,hit_a,hit_b;
  wire scores_valid,frame_invalid; wire [2:0] acc_err;
  wire [31:0] scores; wire [4*CNT_W-1:0] counts;
  integer x,y,timeout;
  reg [CNT_W-1:0] c0,c1,c2,c3;
  reg [7:0] s0,s1,s2,s3;

  pixel_interface #(.IMG_W(W),.IMG_H(H),.CW(CW)) u_if (
    .clk(clk),.rst_n(rst_n),.pixel_valid(pixel_valid),.frame_start(frame_start),
    .line_end(line_end),.frame_end(frame_end),.frame_abort(frame_abort),.rgb_data(rgb_data),
    .pix_rgb(pix_rgb),.pix_accept(pix_accept),.pix_first(pix_first),.pix_zone(pix_zone),
    .frame_ok(frame_ok),.frame_err(frame_err),.err_code(err_code),.frame_active(frame_active),
    .next_x(next_x),.next_y(next_y));
  colour_segmenter u_seg(.rgb(pix_rgb),.rule_sel(1'b1),.damage_pixel(damage_pixel),.rule_a_hit(hit_a),.rule_b_hit(hit_b));
  zone_accumulator #(.IMG_W(W),.IMG_H(H),.CNT_W(CNT_W)) u_acc (
    .clk(clk),.rst_n(rst_n),.pix_accept(pix_accept),.pix_first(pix_first),.pix_zone(pix_zone),
    .damage_pixel(damage_pixel),.frame_ok(frame_ok),.frame_err(frame_err),.err_code_in(err_code),
    .scores_valid(scores_valid),.frame_invalid(frame_invalid),.err_code(acc_err),.scores(scores),.counts(counts));

  task beat(input integer px,input integer py);
    begin
      @(negedge clk); pixel_valid=1; frame_start=(px==0 && py==0);
      line_end=(px==W-1); frame_end=(px==W-1 && py==H-1); frame_abort=0;
      // Damage distribution: zone0=100%, zone1=50%, zone2=0%, zone3=25%.
      if (py<H/2 && px<W/2) rgb_data=24'hff0000;
      else if (py<H/2 && px>=W/2 && ((px-W/2)%2==0)) rgb_data=24'hff0000;
      else if (py>=H/2 && px>=W/2 && ((px-W/2)%2==0) && ((py-H/2)%2==0)) rgb_data=24'hff0000;
      else rgb_data=24'h000000;
      @(negedge clk); pixel_valid=0; frame_start=0; line_end=0; frame_end=0;
    end
  endtask
  initial begin
    repeat(4) @(negedge clk); rst_n=1;
    for(y=0;y<H;y=y+1) for(x=0;x<W;x=x+1) beat(x,y);
    timeout=0; while(!scores_valid && timeout<20) begin @(negedge clk); timeout=timeout+1; end
    if(!scores_valid) $fatal(1,"timeout waiting for parameterized geometry result");
    if(frame_invalid) $fatal(1,"unexpected invalid frame");
    c0=counts[0* CNT_W +: CNT_W]; c1=counts[1* CNT_W +: CNT_W];
    c2=counts[2* CNT_W +: CNT_W]; c3=counts[3* CNT_W +: CNT_W];
    s0=scores[7:0]; s1=scores[15:8]; s2=scores[23:16]; s3=scores[31:24];
    if(c0!=128 || c1!=64 || c2!=0 || c3!=32) $fatal(1,"counts mismatch %0d %0d %0d %0d",c0,c1,c2,c3);
    if(s0!=255 || s1!=127 || s2!=0 || s3!=63) $fatal(1,"scores mismatch %0d %0d %0d %0d",s0,s1,s2,s3);
    $display("PASS tb_parameterized_geometry (32x16; counts 128/64/0/32; scores 255/127/0/63)");
    $finish;
  end
  initial begin #1000000; $fatal(1,"global timeout"); end
endmodule
`default_nettype wire
