`default_nettype none
`include "rv16_defs.vh"
// =============================================================================
// lsu -- RV16 load/store unit (Task 14, Group G14)
//
// Purely combinational, MEM stage.  Turns the load/store held in the EX/MEM
// register into one bus transaction (Section 8.2) and returns the loaded value
// to wb_mux.
//
//   bus_req    = mem_valid & (mem_rd | mem_wr) & ~misaligned
//   misaligned = halfword access (SZ_H) at an odd address, only for a valid
//                load/store (so a non-memory instruction can never raise it)
//   mem_stall  = bus_req & ~bus_ready  (freezes the pipeline, see Section 7.5)
//
//   size  | be                     | bus_wdata          | load_data
//   ------+------------------------+--------------------+----------------------
//   SZ_H  | 11                     | store_data         | bus_rdata
//   SZ_B  | addr[0] ? 10 : 01      | {sd[7:0], sd[7:0]} | selected byte, sign-
//         |                        |                    | or zero-extended
//
// The bus always returns the full aligned halfword; the byte lane is chosen
// with addr[0] (little-endian: lane 0 = even address = rdata[7:0]).
// mem_size encodings other than SZ_B are handled exactly like SZ_H (control
// never produces them; this keeps be=11 and the alignment check consistent).
// =============================================================================
module lsu (
  input  wire        mem_valid, mem_rd, mem_wr,
  input  wire [1:0]  mem_size,
  input  wire        mem_uns,
  input  wire [15:0] addr, store_data,
  output wire        bus_req, bus_we,
  output wire [15:0] bus_addr,
  output reg  [15:0] bus_wdata,
  output reg  [1:0]  bus_be,
  input  wire [15:0] bus_rdata,
  input  wire        bus_ready,
  output reg  [15:0] load_data,
  output wire        misaligned,
  output wire        mem_stall
);
  // ---------------------------------------------------------------- decode
  wire is_byte = (mem_size == `SZ_B);
  wire is_mem  = mem_valid & (mem_rd | mem_wr);   // a real load or store

  // ---------------------------------------------------------- bus control
  assign misaligned = is_mem & ~is_byte & addr[0];
  assign bus_req    = mem_valid & (mem_rd | mem_wr) & ~misaligned;
  assign bus_we     = mem_wr;
  assign bus_addr   = addr;
  assign mem_stall  = bus_req & ~bus_ready;

  // -------------------------------------- byte lanes, replication, extension
  reg [7:0] rd_byte;                             // byte selected from rdata

  always @* begin
    // defaults (halfword access) -- every output assigned, no latches
    bus_be    = 2'b11;
    bus_wdata = store_data;
    rd_byte   = addr[0] ? bus_rdata[15:8] : bus_rdata[7:0];
    load_data = bus_rdata;

    if (is_byte) begin
      bus_be    = addr[0] ? 2'b10 : 2'b01;
      bus_wdata = {store_data[7:0], store_data[7:0]};
      load_data = mem_uns ? {8'h00, rd_byte}
                          : {{8{rd_byte[7]}}, rd_byte};
    end
  end

endmodule
`default_nettype wire
