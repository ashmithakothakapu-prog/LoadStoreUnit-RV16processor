
`default_nettype none
`timescale 1ns/1ps
`include "rv16_defs.vh"

module tb_lsu;

    // ---------------------------------------------------------
    // Clock, reset and testbench variables
    // ---------------------------------------------------------
    reg clk = 0;
    reg rst = 1;

    always #10 clk = ~clk;

    reg        mem_valid, mem_rd, mem_wr, mem_uns;
    reg [1:0]  mem_size;
    reg [15:0] addr, store_data;

    wire        bus_req, bus_we, bus_ready;
    wire [15:0] bus_addr, bus_wdata, bus_rdata, load_data;
    wire [1:0]  bus_be;
    wire        misaligned, mem_stall;

    integer errors = 0;
    integer wait_cfg = 0;
    integer wait_count = 0;
    integer stalls;
    integer i, b, lane;
    integer seed = 14;

    reg [15:0] memory [0:32767];

    // Expected values
    reg        exp_req, exp_mis;
    reg [1:0]  exp_be;
    reg [15:0] exp_wdata, exp_load;
    reg [15:0] old_word, new_word;
    reg [37:0] saved_bus;

    // ---------------------------------------------------------
    // DUT
    // ---------------------------------------------------------
    lsu dut (
        .mem_valid(mem_valid),
        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .mem_size(mem_size),
        .mem_uns(mem_uns),
        .addr(addr),
        .store_data(store_data),

        .bus_req(bus_req),
        .bus_we(bus_we),
        .bus_addr(bus_addr),
        .bus_wdata(bus_wdata),
        .bus_be(bus_be),
        .bus_rdata(bus_rdata),
        .bus_ready(bus_ready),

        .load_data(load_data),
        .misaligned(misaligned),
        .mem_stall(mem_stall)
    );

    // ---------------------------------------------------------
    // Simple slave model
    // ---------------------------------------------------------
    assign bus_ready = bus_req && (wait_count >= wait_cfg);

    assign bus_rdata = memory[bus_addr[15:1]];

    // Count wait cycles and perform stores only when ready.
    always @(posedge clk) begin
        if (rst || !bus_req || bus_ready)
            wait_count <= 0;
        else
            wait_count <= wait_count + 1;

        if (!rst && bus_req && bus_ready && bus_we) begin
            if (bus_be[0])
                memory[bus_addr[15:1]][7:0] <= bus_wdata[7:0];

            if (bus_be[1])
                memory[bus_addr[15:1]][15:8] <= bus_wdata[15:8];
        end
    end

    // ---------------------------------------------------------
    // Expected load data
    // ---------------------------------------------------------
    function [15:0] expected_load;
        input [15:0] word;
        input odd;
        input uns;
        input [1:0] size;

        reg [7:0] selected_byte;

        begin
            if (size == `SZ_B) begin
                selected_byte = odd ? word[15:8] : word[7:0];

                if (uns)
                    expected_load = {8'h00, selected_byte};
                else
                    expected_load = {{8{selected_byte[7]}},
                                      selected_byte};
            end
            else begin
                expected_load = word;
            end
        end
    endfunction

    // ---------------------------------------------------------
    // Error reporting
    // ---------------------------------------------------------
    task check;
        input condition;
        input [8*40-1:0] message;

        begin
            if (!condition) begin
                errors = errors + 1;
                $display("ERROR: %0s at time %0t",
                         message, $time);
            end
        end
    endtask

    // ---------------------------------------------------------
    // Check all important DUT outputs
    // ---------------------------------------------------------
    task check_outputs;
        begin
            check(misaligned === exp_mis,
                  "misaligned");

            check(bus_req === exp_req,
                  "bus_req");

            check(bus_we === mem_wr,
                  "bus_we");

            check(bus_addr === addr,
                  "bus_addr");

            check(bus_be === exp_be,
                  "bus_be");

            check(bus_wdata === exp_wdata,
                  "bus_wdata");

            check(mem_stall === (exp_req && !bus_ready),
                  "mem_stall");
        end
    endtask

    // ---------------------------------------------------------
    // Execute one memory operation
    //
    // Wait states are inserted by the slave model.
    // Outputs are checked while the transaction is waiting.
    // ---------------------------------------------------------
    task run_op;
        input v, rd, wr;
        input [1:0] size;
        input uns;
        input [15:0] a, data;
        input integer waits;

        begin
            @(negedge clk);

            mem_valid = v;
            mem_rd    = rd;
            mem_wr    = wr;
            mem_size  = size;
            mem_uns   = uns;
            addr      = a;
            store_data = data;
            wait_cfg  = waits;

            stalls = 0;

            // Expected bus control
            exp_mis = v && (rd || wr) &&
                      (size != `SZ_B) && a[0];

            exp_req = v && (rd || wr) && !exp_mis;

            exp_be = (size == `SZ_B) ?
                     (a[0] ? 2'b10 : 2'b01) : 2'b11;

            exp_wdata = (size == `SZ_B) ?
                        {data[7:0], data[7:0]} : data;

            old_word = memory[a[15:1]];

            exp_load = expected_load(old_word, a[0],
                                     uns, size);

            // Expected memory after a store
            new_word = old_word;

            if (exp_req && wr) begin
                if (exp_be[0])
                    new_word[7:0] = exp_wdata[7:0];

                if (exp_be[1])
                    new_word[15:8] = exp_wdata[15:8];
            end

            #1;
            check_outputs;

            saved_bus = {bus_req, bus_we, bus_addr,
                         bus_be, bus_wdata};

            // Check load data when the slave is ready
            if (bus_ready && rd && !wr)
                check(load_data === exp_load,
                      "load_data");

            // Wait until the slave becomes ready
            while (bus_req && !bus_ready) begin

                if (mem_stall)
                    stalls = stalls + 1;

                @(posedge clk);
                @(negedge clk);
                #1;

                check_outputs;

                check({bus_req, bus_we, bus_addr,
                       bus_be, bus_wdata} === saved_bus,
                      "bus outputs changed while waiting");

                if (bus_ready && rd && !wr)
                    check(load_data === exp_load,
                          "load_data");
            end

            // Count the final waiting cycle if applicable.
            // The loop above samples every waiting cycle.
            check(stalls == (exp_req ? waits : 0),
      "incorrect number of wait cycles");

            // Complete the transaction
            @(posedge clk);
            #1;

            // Verify that a store changed only the intended byte lanes.
            if (exp_req && wr)
                check(memory[a[15:1]] === new_word,
                      "memory after store");

        end
    endtask

    // ---------------------------------------------------------
    // Initialize memory and signals
    // ---------------------------------------------------------
    initial begin

        $dumpfile("tb_lsu.vcd");
        $dumpvars(0, tb_lsu);

        mem_valid = 0;
        mem_rd = 0;
        mem_wr = 0;
        mem_uns = 0;
        mem_size = `SZ_B;
        addr = 0;
        store_data = 0;

        for (i = 0; i < 32768; i = i + 1)
            memory[i] = $random(seed);

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        // =====================================================
        // T14-1: LOADS
        // =====================================================
        $display("\nT14-1: LOAD TESTS");

        // Test all byte values in both byte lanes.
        for (b = 0; b < 256; b = b + 1) begin
            for (lane = 0; lane < 2; lane = lane + 1) begin

                addr = 16'h1000 + (b * 2) + lane;

                old_word = $random(seed);

                if (lane == 0)
                    old_word[7:0] = b[7:0];
                else
                    old_word[15:8] = b[7:0];

                memory[addr[15:1]] = old_word;

                // LB
                run_op(1, 1, 0, `SZ_B, 0,
                       addr, 16'h0000, b % 3);

                // LBU
                run_op(1, 1, 0, `SZ_B, 1,
                       addr, 16'h0000, (b + 1) % 3);
            end
        end

        // LH at random even addresses
        for (i = 0; i < 200; i = i + 1) begin
            addr = $random(seed) & 16'hFFFE;
            memory[addr[15:1]] = $random(seed);

            run_op(1, 1, 0, `SZ_H, 0,
                   addr, 16'h0000, i % 3);
        end

        $display("T14-1 completed");

        // =====================================================
        // T14-2: STORES
        // =====================================================
        $display("\nT14-2: STORE TESTS");

        // SB at even address
        run_op(1, 0, 1, `SZ_B, 0,
               16'h0200, 16'hA55A, 0);

        // SB at odd address
        run_op(1, 0, 1, `SZ_B, 0,
               16'h0201, 16'hC33C, 0);

        // Read back both byte lanes
        run_op(1, 1, 0, `SZ_H, 0,
               16'h0200, 16'h0000, 0);

        check(load_data === 16'h3C5A,
              "SB readback");

        // SH
        run_op(1, 0, 1, `SZ_H, 0,
               16'h0202, 16'hBEEF, 0);

        // Read back stored halfword
        run_op(1, 1, 0, `SZ_H, 0,
               16'h0202, 16'h0000, 0);

        check(load_data === 16'hBEEF,
              "SH readback");

        $display("T14-2 completed");

        // =====================================================
        // T14-3: MISALIGNED HALFWORD ACCESS
        // =====================================================
        $display("\nT14-3: MISALIGNED ACCESS TESTS");

        for (i = 0; i < 20; i = i + 1) begin

            addr = 16'h0301 + (i * 2);
            old_word = memory[addr[15:1]];

            // Misaligned LH
            run_op(1, 1, 0, `SZ_H, 0,
                   addr, 16'h0000, 5);

            check(misaligned === 1'b1,
                  "LH misaligned flag");

            check(bus_req === 1'b0,
                  "LH must not request bus");

            check(mem_stall === 1'b0,
                  "LH must not stall");

            // Misaligned SH
            run_op(1, 0, 1, `SZ_H, 0,
                   addr, 16'hABCD, 5);

            check(misaligned === 1'b1,
                  "SH misaligned flag");

            check(bus_req === 1'b0,
                  "SH must not request bus");

            check(mem_stall === 1'b0,
                  "SH must not stall");

            check(memory[addr[15:1]] === old_word,
                  "misaligned SH changed memory");
        end

        // Odd byte accesses are legal
        run_op(1, 1, 0, `SZ_B, 0,
               16'h0401, 16'h0000, 0);

        check(misaligned === 1'b0,
              "odd LB incorrectly misaligned");

        run_op(1, 0, 1, `SZ_B, 0,
               16'h0401, 16'h1234, 0);

        check(misaligned === 1'b0,
              "odd SB incorrectly misaligned");

        $display("T14-3 completed");

        // =====================================================
        // T14-4: WAIT STATES
        // =====================================================
        $display("\nT14-4: WAIT STATE TESTS");

        // Test wait states 0, 1 and 5 for loads and stores.
        for (i = 0; i < 3; i = i + 1) begin

            case (i)
                0: b = 0;
                1: b = 1;
                2: b = 5;
            endcase

            // LB
            run_op(1, 1, 0, `SZ_B, 0,
                   16'h0500, 16'h0000, b);

            // SB
            run_op(1, 0, 1, `SZ_B, 0,
                   16'h0501, 16'h5678, b);

        end

        $display("T14-4 completed");

        // =====================================================
        // T14-5: INVALID OPERATIONS
        // =====================================================
        $display("\nT14-5: INVALID OPERATION TESTS");

        // mem_valid = 0, load
        run_op(0, 1, 0, `SZ_B, 0,
               16'h0600, 16'h0000, 5);

        // mem_valid = 0, store
        run_op(0, 0, 1, `SZ_B, 0,
               16'h0600, 16'hABCD, 5);

        // Neither read nor write
        run_op(1, 0, 0, `SZ_B, 0,
               16'h0600, 16'h0000, 5);

        // Neither read nor write, halfword at odd address
        run_op(1, 0, 0, `SZ_H, 0,
               16'h0601, 16'h0000, 5);

        $display("T14-5 completed");

        // =====================================================
        // FINAL RESULT
        // =====================================================
        @(negedge clk);

        if (errors == 0)
            $display("\nPASS");
        else
            $display("\nFAIL: %0d errors", errors);

        $finish;
    end

endmodule

`default_nettype wire
