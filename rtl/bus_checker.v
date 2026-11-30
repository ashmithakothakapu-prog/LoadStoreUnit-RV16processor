`default_nettype none
`include "rv16_defs.vh"

module bus_checker #(parameter NAME = "bus", parameter MAX_WAIT = 1000) (
    input  wire        clk, rst,
    input  wire        req, we,
    input  wire [15:0] addr, wdata,
    input  wire [1:0]  be,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [15:0] rdata,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire        ready, err,
    output reg  [31:0] error_count
);

    localparam integer R_TIMEOUT = 7;
    localparam [7:0] MMIO_FIRST_PAGE = 8'h80;
    localparam [7:0] MMIO_LAST_PAGE  = MMIO_FIRST_PAGE + (`SLV_MMU - `SLV_GPIO);

    reg        p_req, p_ready, p_we;
    reg [15:0] p_addr, p_wdata;
    reg [1:0]  p_be;
    integer    wait_cnt;

    reg [31:0] n_xfer, n_rd, n_wr, n_b2b, n_err_resp, max_wait;
    reg [31:0] n_rule1, n_rule2, n_rule3, n_rule5, n_rule6, n_timeout;

    /* verilator lint_off UNUSEDSIGNAL */
    integer last_rule;
    /* verilator lint_on UNUSEDSIGNAL */

    initial begin
        error_count = 32'd0;
        n_xfer = 32'd0;
        n_rd = 32'd0;
        n_wr = 32'd0;
        n_b2b = 32'd0;
        n_err_resp = 32'd0;
        max_wait = 32'd0;

        n_rule1 = 32'd0;
        n_rule2 = 32'd0;
        n_rule3 = 32'd0;
        n_rule5 = 32'd0;
        n_rule6 = 32'd0;
        n_timeout = 32'd0;

        last_rule = 0;

        p_req = 1'b0;
        p_ready = 1'b0;
        p_we = 1'b0;
        p_addr = 16'd0;
        p_wdata = 16'd0;
        p_be = 2'd0;

        wait_cnt = 0;
    end

    reg        pend;
    reg        active;
    reg        start;
    reg        waiting;
    reg        done;
    reg        unmapped;
    reg        fld_x;

    integer wait_next;

    reg v1, v2, v3, v5, v6, vto;
    reg [2:0] why1, why3, why5, why6;

    always @* begin
        v1 = 1'b0;
        v2 = 1'b0;
        v3 = 1'b0;
        v5 = 1'b0;
        v6 = 1'b0;
        vto = 1'b0;

        why1 = 3'd0;
        why3 = 3'd0;
        why5 = 3'd0;
        why6 = 3'd0;

        pend = (p_req === 1'b1) && (p_ready !== 1'b1);
        active = (req === 1'b1);
        start = active && !pend;
        waiting = active && (ready !== 1'b1);
        done = active && (ready === 1'b1);

        unmapped = (addr[15] === 1'b1) &&
                   !((addr[15:8] >= MMIO_FIRST_PAGE) &&
                     (addr[15:8] <= MMIO_LAST_PAGE));

        fld_x = ((^{we, addr, be}) !== 1'b0 &&
                 (^{we, addr, be}) !== 1'b1) ||
                ((we === 1'b1) &&
                 (^wdata) !== 1'b0 &&
                 (^wdata) !== 1'b1);

        wait_next = waiting ? (pend ? wait_cnt + 1 : 1) : 0;

        // RULE 1: Request and control signals must remain stable until ready.
        if (pend) begin
            if      (req   !== 1'b1)    why1 = 3'd1;
            else if (addr  !== p_addr)  why1 = 3'd2;
            else if (we    !== p_we)    why1 = 3'd3;
            else if (be    !== p_be)    why1 = 3'd4;
            else if (wdata !== p_wdata) why1 = 3'd5;
        end
        else if (req !== 1'b0 && req !== 1'b1) begin
            why1 = 3'd6;
        end
        else if (start && fld_x) begin
            why1 = 3'd7;
        end

        v1 = (why1 != 3'd0);

        // RULE 2: Ready must be a known logic value during a request.
        v2 = active && (ready !== 1'b0) && (ready !== 1'b1);

        // RULE 3: Ready must be low when there is no request.
        if (req === 1'b0) begin
            if      (ready === 1'b1) why3 = 3'd1;
            else if (ready !== 1'b0) why3 = 3'd2;
        end

        v3 = (why3 != 3'd0);

        // RULE 5: Check byte enables, address alignment and replicated byte data.
        if (start && !fld_x) begin
            case (be)
                2'b00: why5 = 3'd1;
                2'b11: if (addr[0] == 1'b1) why5 = 3'd2;
                2'b01: if (addr[0] == 1'b1) why5 = 3'd3;
                default: if (addr[0] == 1'b0) why5 = 3'd4;
            endcase

            if (why5 == 3'd0 && we == 1'b1 && be != 2'b11 &&
                wdata[15:8] != wdata[7:0])
                why5 = 3'd5;
        end

        v5 = (why5 != 3'd0);

        // RULE 6: Error is valid only for a completed unmapped-address request.
        if (err !== 1'b0) begin
            if      (err   !== 1'b1) why6 = 3'd1;
            else if (req   !== 1'b1) why6 = 3'd2;
            else if (ready !== 1'b1) why6 = 3'd3;
            else if (!unmapped)      why6 = 3'd4;
        end

        v6 = (why6 != 3'd0);

        // RULE 7: Detect a transfer that exceeds MAX_WAIT cycles.
        vto = waiting && (wait_next == MAX_WAIT);
    end

    always @(posedge clk) begin
        if (rst !== 1'b0) begin
            p_req <= 1'b0;
            p_ready <= 1'b0;
            p_we <= 1'b0;
            p_addr <= 16'd0;
            p_wdata <= 16'd0;
            p_be <= 2'd0;
            wait_cnt <= 0;
        end
        else begin
            if (v1) case (why1)
                3'd1: $display("BUSCHK %0s t=%0t rule 1: req withdrawn before ready (addr=%h)",
                               NAME, $time, p_addr);
                3'd2: $display("BUSCHK %0s t=%0t rule 1: addr changed while waiting (%h -> %h)",
                               NAME, $time, p_addr, addr);
                3'd3: $display("BUSCHK %0s t=%0t rule 1: we changed while waiting (%b -> %b) addr=%h",
                               NAME, $time, p_we, we, addr);
                3'd4: $display("BUSCHK %0s t=%0t rule 1: be changed while waiting (%b -> %b) addr=%h",
                               NAME, $time, p_be, be, addr);
                3'd5: $display("BUSCHK %0s t=%0t rule 1: wdata changed while waiting (%h -> %h) addr=%h",
                               NAME, $time, p_wdata, wdata, addr);
                3'd6: $display("BUSCHK %0s t=%0t rule 1: req is not 0/1 (%b)",
                               NAME, $time, req);
                default: $display("BUSCHK %0s t=%0t rule 1: request fields not valid we=%b addr=%h be=%b wdata=%h",
                                  NAME, $time, we, addr, be, wdata);
            endcase

            if (v2)
                $display("BUSCHK %0s t=%0t rule 2: ready is not 0/1 (%b) during a request, addr=%h",
                         NAME, $time, ready, addr);

            if (v3) begin
                if (why3 == 3'd1)
                    $display("BUSCHK %0s t=%0t rule 3: ready=1 while req=0", NAME, $time);
                else
                    $display("BUSCHK %0s t=%0t rule 3: ready is not 0 (%b) while req=0",
                             NAME, $time, ready);
            end

            if (v5) case (why5)
                3'd1: $display("BUSCHK %0s t=%0t rule 5: be=00 (no byte lane) addr=%h",
                               NAME, $time, addr);
                3'd2: $display("BUSCHK %0s t=%0t rule 5: halfword access (be=11) at odd addr=%h",
                               NAME, $time, addr);
                3'd3: $display("BUSCHK %0s t=%0t rule 5: be=01 (even lane) at odd addr=%h",
                               NAME, $time, addr);
                3'd4: $display("BUSCHK %0s t=%0t rule 5: be=10 (odd lane) at even addr=%h",
                               NAME, $time, addr);
                default: $display("BUSCHK %0s t=%0t rule 5: byte write not replicated, wdata=%h be=%b addr=%h",
                                  NAME, $time, wdata, be, addr);
            endcase

            if (v6) case (why6)
                3'd1: $display("BUSCHK %0s t=%0t rule 6: err is not 0/1 (%b)", NAME, $time, err);
                3'd2: $display("BUSCHK %0s t=%0t rule 6: err=1 without req", NAME, $time);
                3'd3: $display("BUSCHK %0s t=%0t rule 6: err=1 without ready, addr=%h", NAME, $time, addr);
                default: $display("BUSCHK %0s t=%0t rule 6: err=1 for mapped addr=%h", NAME, $time, addr);
            endcase

            if (vto)
                $display("BUSCHK %0s t=%0t rule %0d: timeout, no ready after %0d cycles, addr=%h",
                         NAME, $time, R_TIMEOUT, MAX_WAIT, addr);

            error_count <= error_count + {31'd0, v1} + {31'd0, v2} +
                           {31'd0, v3} + {31'd0, v5} +
                           {31'd0, v6} + {31'd0, vto};

            n_rule1 <= n_rule1 + {31'd0, v1};
            n_rule2 <= n_rule2 + {31'd0, v2};
            n_rule3 <= n_rule3 + {31'd0, v3};
            n_rule5 <= n_rule5 + {31'd0, v5};
            n_rule6 <= n_rule6 + {31'd0, v6};
            n_timeout <= n_timeout + {31'd0, vto};

            if      (vto) last_rule <= R_TIMEOUT;
            else if (v6)  last_rule <= 6;
            else if (v5)  last_rule <= 5;
            else if (v3)  last_rule <= 3;
            else if (v2)  last_rule <= 2;
            else if (v1)  last_rule <= 1;

            if (done) begin
                n_xfer <= n_xfer + 32'd1;
                if (we === 1'b1) n_wr <= n_wr + 32'd1;
                else             n_rd <= n_rd + 32'd1;

                if (err === 1'b1) n_err_resp <= n_err_resp + 32'd1;
                if (pend && (wait_cnt > max_wait)) max_wait <= wait_cnt;
            end

            if (start && (p_req === 1'b1) && (p_ready === 1'b1))
                n_b2b <= n_b2b + 32'd1;

            p_req <= req;
            p_ready <= ready;
            p_we <= we;
            p_addr <= addr;
            p_wdata <= wdata;
            p_be <= be;
            wait_cnt <= wait_next;
        end
    end

    task report;
    begin
        $display("[bus_checker %0s] %0d transfers (%0d rd, %0d wr, %0d back-to-back, %0d err responses), max wait %0d",
                 NAME, n_xfer, n_rd, n_wr, n_b2b, n_err_resp, max_wait);

        $display("[bus_checker %0s] violations: rule1=%0d rule2=%0d rule3=%0d rule5=%0d rule6=%0d timeout=%0d error_count=%0d",
                 NAME, n_rule1, n_rule2, n_rule3, n_rule5, n_rule6, n_timeout, error_count);
    end
    endtask

endmodule

`default_nettype wire