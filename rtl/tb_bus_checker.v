
`default_nettype none
`timescale 1ns/1ps
`include "rv16_defs.vh"

module tb_bus_checker;

    localparam integer MAXW = 8;
    localparam integer N_XFER = 10000;

    reg clk = 0;
    always #10 clk = ~clk;

    reg rst = 1;

    reg m_req = 0;
    reg m_we = 0;
    reg [15:0] m_addr = 0;
    reg [15:0] m_wdata = 0;
    reg [1:0] m_be = 2'b11;

    wire s_ready, s_err;
    wire [15:0] s_rdata;

    reg slv_manual = 0;
    reg man_ready = 0;
    reg man_err = 0;

    integer seed = 1414;
    integer scnt = 0;
    integer slat = 0;

    wire a_unmapped = (m_addr >= 16'h8500);
    wire a_ready = (m_req === 1'b1) &&
                   (a_unmapped || scnt >= slat);
    wire a_err = (m_req === 1'b1) && a_unmapped;

    assign s_ready = slv_manual ? man_ready : a_ready;
    assign s_err = slv_manual ? man_err : a_err;

    assign s_rdata = (s_ready === 1'b1) ?
                     (a_unmapped ? 16'h0000 : (m_addr ^ 16'h5A5A)) :
                     16'hxxxx;

    always @(posedge clk) begin
        if (rst || !(m_req === 1'b1) || a_ready)
            scnt <= 0;
        else
            scnt <= scnt + 1;
    end

    wire [31:0] err_cnt;

    bus_checker #(
        .NAME("tb"),
        .MAX_WAIT(MAXW)
    ) u_chk (
        .clk(clk),
        .rst(rst),
        .req(m_req),
        .we(m_we),
        .addr(m_addr),
        .wdata(m_wdata),
        .be(m_be),
        .rdata(s_rdata),
        .ready(s_ready),
        .err(s_err),
        .error_count(err_cnt)
    );

    integer errors = 0;
    integer n;
    integer p;
    integer gap;
    integer before_count;

    reg w;
    reg [15:0] a, d;
    reg [1:0] b;

    // Drive one bus cycle.
    task cycle(
        input rq,
        input wr,
        input [15:0] address,
        input [15:0] data,
        input [1:0] byte_enable,
        input ready_value,
        input error_value
    );
    begin
        @(negedge clk);
        m_req = rq;
        m_we = wr;
        m_addr = address;
        m_wdata = data;
        m_be = byte_enable;
        man_ready = ready_value;
        man_err = error_value;
        @(posedge clk);
    end
    endtask

    // Generate one legal random transfer.
    task random_transfer;
        integer latency;
    begin
        p = {$random(seed)} % 20;

        if (p < 12)
            a = $random(seed) & 16'h7FFE;
        else if (p < 17)
            a = 16'h8000 + ({$random(seed)} % 16'h0500);
        else
            a = 16'h8500 + ({$random(seed)} % 16'h7B00);

        w = $random(seed);

        if ($random(seed) & 1) begin
            a[0] = 1'b0;
            b = 2'b11;
            d = $random(seed);
        end
        else begin
            b = a[0] ? 2'b10 : 2'b01;
            d = $random(seed);
            d[15:8] = d[7:0];
        end

        if (!w)
            d = 16'hxxxx;

        latency = {$random(seed)} % MAXW;

        @(negedge clk);
        slat = latency;
        m_req = 1;
        m_we = w;
        m_addr = a;
        m_wdata = d;
        m_be = b;

        @(posedge clk);
        while (s_ready !== 1'b1)
            @(posedge clk);

        @(negedge clk);
        m_req = 0;
        m_we = $random(seed);
        m_addr = $random(seed);
        m_wdata = $random(seed);
        m_be = $random(seed);

        gap = {$random(seed)} % 3;
        repeat (gap) @(posedge clk);
    end
    endtask

    // Check that exactly one expected violation was detected.
    task check_result(
        input [8*60-1:0] test_name,
        input integer expected
    );
    begin
        @(negedge clk);

        if (err_cnt - before_count == expected) begin
            $display("%0s: PASS", test_name);
        end
        else begin
            $display("%0s: FAIL, expected %0d violations, got %0d",
                     test_name, expected, err_cnt - before_count);
            errors = errors + 1;
        end
    end
    endtask

    initial begin

        $dumpfile("tb_bus_checker.vcd");
        $dumpvars(0, tb_bus_checker);

        repeat (3) @(posedge clk);
        rst = 0;

        // T14-6(a): 10,000 correct random transfers.
        $display("\nT14-6(a): Correct random traffic");

        for (n = 0; n < N_XFER; n = n + 1)
            random_transfer;

        repeat (3) @(posedge clk);

        if (err_cnt == 0)
            $display("Random traffic: PASS (error_count = 0)");
        else begin
            $display("Random traffic: FAIL (error_count = %0d)", err_cnt);
            errors = errors + 1;
        end

        // Switch to manually controlled slave responses.
        slv_manual = 1;

        // RULE 1: Master changes address while waiting.
        $display("\nT14-6(b): Fault injection tests");

        before_count = err_cnt;

        cycle(1,0,16'h0100,16'h0000,2'b11,0,0);
        cycle(1,0,16'h0102,16'h0000,2'b11,0,0);
        cycle(1,0,16'h0102,16'h0000,2'b11,1,0);
        cycle(0,0,16'h0000,16'h0000,2'b00,0,0);

        check_result("Rule 1: Address changed while waiting", 1);

        // RULE 3: Ready asserted without a request.
        before_count = err_cnt;

        cycle(0,0,16'h0000,16'h0000,2'b00,1,0);
        cycle(0,0,16'h0000,16'h0000,2'b00,0,0);

        check_result("Rule 3: Ready without request", 1);

        // RULE 5: Invalid byte-enable combination.
        before_count = err_cnt;

        cycle(1,0,16'h0100,16'h0000,2'b00,1,0);
        cycle(0,0,16'h0000,16'h0000,2'b00,0,0);

        check_result("Rule 5: Invalid byte enable", 1);

        // RULE 6: Error asserted for a mapped address.
        before_count = err_cnt;

        cycle(1,0,16'h0100,16'h0000,2'b11,1,1);
        cycle(0,0,16'h0000,16'h0000,2'b00,0,0);

        check_result("Rule 6: Error on mapped address", 1);

        // RULE 7: Timeout after MAX_WAIT wait cycles.
        before_count = err_cnt;

        repeat (MAXW)
            cycle(1,0,16'h0110,16'h0000,2'b11,0,0);

        cycle(1,0,16'h0110,16'h0000,2'b11,1,0);
        cycle(0,0,16'h0000,16'h0000,2'b00,0,0);

        check_result("Rule 7: Timeout", 1);

        // Final result.
        repeat (2) @(posedge clk);

        $display("\n--------------------------------");
        $display("Total violations detected: %0d", err_cnt);
        $display("Testbench errors: %0d", errors);
        $display("--------------------------------");

        if (errors == 0 && err_cnt == 5)
            $display("PASS");
        else
            $display("FAIL");

        u_chk.report;
        $finish;
    end

endmodule

`default_nettype wire
