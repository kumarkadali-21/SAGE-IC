`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_fault_manager -- latched e-stop / external fault with explicit recovery.
// -----------------------------------------------------------------------------
module tb_fault_manager;
    reg clk = 0;
    always #20 clk = ~clk;

    reg rst_n = 0, estop = 0, extf = 0, clr = 0;
    wire ok, run, latched, active;

    fault_manager dut (.clk(clk), .rst_n(rst_n), .emergency_stop(estop), .external_fault(extf),
        .fault_clear(clr), .safety_ok(ok), .run_enable(run), .fault_latched(latched),
        .fault_active(active));

    integer errors = 0;
    task chk(input e_ok, input e_run, input e_lat, input [8*70-1:0] name);
        begin
            if (ok !== e_ok || run !== e_run || latched !== e_lat || active !== !e_ok) begin
                errors = errors + 1;
                $display("  ERROR %0s: ok=%b run=%b latched=%b (want %b %b %b)", name, ok, run, latched, e_ok, e_run, e_lat);
            end else $display("  ok  %0s", name);
        end
    endtask

    task pulse_clear;
        begin clr = 1; repeat (4) @(negedge clk); clr = 0; repeat (4) @(negedge clk); end
    endtask

    initial begin
        @(negedge clk); chk(0, 0, 0, "outputs inhibited during reset");
        repeat (2) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
        chk(1, 1, 0, "running after reset");

        // e-stop asserted between clock edges: output gate drops with no clock
        #7 estop = 1; #1;
        chk(0, 1, 0, "e-stop: safety_ok drops immediately (before any clock)");
        repeat (4) @(negedge clk);
        chk(0, 0, 1, "e-stop: latched and run disabled after synchroniser");
        pulse_clear;
        chk(0, 0, 1, "clear while e-stop still pressed is ignored");
        estop = 0; repeat (4) @(negedge clk);
        chk(0, 0, 1, "release alone does NOT resume");
        pulse_clear;
        chk(1, 1, 0, "rising edge of fault_clear with inputs low recovers");

        // external fault, same behaviour
        extf = 1; repeat (4) @(negedge clk);
        chk(0, 0, 1, "external fault latched");
        extf = 0; repeat (4) @(negedge clk);
        chk(0, 0, 1, "external fault released, still latched");
        pulse_clear;
        chk(1, 1, 0, "external fault cleared");

        // stuck-high clear cannot auto-recover
        clr = 1; repeat (4) @(negedge clk);
        estop = 1; repeat (4) @(negedge clk); estop = 0; repeat (6) @(negedge clk);
        chk(0, 0, 1, "fault_clear stuck high: no auto-recovery");
        clr = 0; repeat (4) @(negedge clk); pulse_clear;
        chk(1, 1, 0, "new rising edge recovers");

        // two faults: releasing one is not enough
        estop = 1; extf = 1; repeat (4) @(negedge clk);
        estop = 0; repeat (4) @(negedge clk); pulse_clear;
        chk(0, 0, 1, "one of two faults still active: clear ignored");
        extf = 0; repeat (4) @(negedge clk); pulse_clear;
        chk(1, 1, 0, "both released + clear recovers");

        // reset clears the latch
        estop = 1; repeat (4) @(negedge clk); estop = 0; repeat (4) @(negedge clk);
        rst_n = 0; @(negedge clk); rst_n = 1; repeat (4) @(negedge clk);
        chk(1, 1, 0, "reset (with inputs low) clears the latch");

        if (errors == 0) $display("PASS tb_fault_manager");
        else             $display("FAIL tb_fault_manager errors=%0d", errors);
        $finish;
    end
endmodule
