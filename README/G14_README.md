# G14 -- T14 Load/store unit and bus protocol checker

Members:<B.Shreya Paul 250102025>
        <B.Charan Saai 250102029>
        <K.Koushik Naidu 250102045>
        <K.Ashmitha Reddy 250102053>
        <K.Anish Reddy 250102054>
## 1. Files

```
rtl/lsu.v                      load/store unit, combinational, MEM stage
rtl/bus_checker.v              bus protocol monitor, simulation only, used by every group with a bus port
tb/tb_lsu.v                    self-checking testbench for lsu: T14-1 .. T14-5 (+ T14-TD, T14-R)
tb/tb_bus_checker.v            self-checking testbench for bus_checker: T14-6
include/rv16_defs.vh           coordinator's shared header, unmodified copy of Appendix A
Makefile                       make test / lint / mutate / wave / synth / vivado / zip
README/G14_README.md           this file
docs/G14_LSU_Load_Wait.png      Vivado waveform of tb_lsu: loads with wait states
docs/G14_LSU_Store.png          Vivado waveform of tb_lsu: stores (SB/SH) and byte-lane handling
docs/G14_LSU_Misaligned.png     Vivado waveform of tb_lsu: misaligned halfword accesses
docs/G14_buschecker rule1.png   Vivado waveform of tb_bus_checker: rule 1 fault injection
docs/G14_buschecker rule 2.png  ... rule 2 (ready = X during a request)
docs/G14_buschecker rule 3.png  ... rule 3 (ready on an idle bus)
docs/G14_buschecker rule 4.png  ... rule 4 (back-to-back / held request)
docs/G14_buschecker rule 5.png  ... rule 5 (be / addr / wdata consistency)
docs/G14_buschcker rue 6.png    ... rule 6 (err checks)
docs/G14_LSU_GDS_layout.jpg     OpenLane / SKY130 layout view of lsu.gds
docs/*report*.png               Vivado utilisation / timing report screenshots
doc/logs/                      tb_lsu.log, tb_bus_checker.log, lint.log, mutation.log
syn/G14_synthesis_report.txt   synthesis summary (Yosys + Vivado numbers)
syn/yosys_lsu_xcup.ys          Yosys script for xcup
syn/yosys_lsu_xc7.ys           Yosys script for xc7
syn/*.log, syn/lsu_*_stat.txt  Yosys run logs and statistics
syn/lsu_*_ltp.txt              Yosys longest-path reports
syn/vivado_ooc.tcl             Vivado out-of-context synthesis + implementation at 50 MHz
syn/vivado_lsu_xczu7ev_*.rpt   Vivado place-and-route reports (utilisation, timing, 10 worst paths)
scripts/mutation_test.py       injects 25 bugs into the RTL and checks that the testbenches catch every one
scripts/gtkwave_shot.sh        GTKWave screenshot on a virtual display
scripts/gtkwave_lsu.tcl        GTKWave signal configuration for tb_lsu
```

## 2. Ports

All ports exactly as in the task sheet. Nothing is missing or added.

### lsu

| Port | Dir | Width | Description | Status |
|---|---|---|---|---|
| mem_valid | in | 1 | instruction in MEM is real (not a bubble) | done |
| mem_rd, mem_wr | in | 1 each | from mem_ctrl[`C_MEM_RD] / [`C_MEM_WR] | done |
| mem_size | in | 2 | `SZ_B / `SZ_H | done |
| mem_uns | in | 1 | zero-extend (LBU) | done |
| addr | in | 16 | mem_result | done |
| store_data | in | 16 | mem_store_data | done |
| bus_req, bus_we | out | 1 each | to mmu | done |
| bus_addr | out | 16 | virtual address | done |
| bus_wdata | out | 16 | | done |
| bus_be | out | 2 | | done |
| bus_rdata | in | 16 | from mmu | done |
| bus_ready | in | 1 | from mmu | done |
| load_data | out | 16 | to wb_mux | done |
| misaligned | out | 1 | to trap_ctrl (lsu_misaligned) | done |
| mem_stall | out | 1 | to hazard_unit | done |

### bus_checker

Parameters: `NAME` (string, default "bus"), `MAX_WAIT` (default 1000).

| Port | Dir | Width | Description | Status |
|---|---|---|---|---|
| clk, rst | in | 1 | | done |
| req, we, addr, wdata, be | in | 1, 1, 16, 16, 2 | observed master signals | done |
| rdata, ready, err | in | 16, 1, 1 | observed slave signals (tie err to 0 on a slave port) | done |
| error_count | out | 32 | number of violations | done |

## 3. Design

### 3.1 lsu

```
                   +---------------------------------------------------------------+
mem_valid -------->| is_mem = mem_valid & (mem_rd | mem_wr)                        |
mem_rd, mem_wr --->|                                                               |
mem_size --------->| is_byte = (mem_size == `SZ_B)                                 |
addr[0] ---------->| misaligned = is_mem & ~is_byte & addr[0] -------------------->|---> misaligned
                   | bus_req    = mem_valid & (mem_rd|mem_wr) & ~misaligned ------>|---> bus_req
bus_ready -------->| mem_stall  = bus_req & ~bus_ready --------------------------->|---> mem_stall
                   |                                                               |
addr ------------->|-------------------------------------------------------------->|---> bus_addr
mem_wr ----------->|-------------------------------------------------------------->|---> bus_we
                   |            byte: addr[0] ? 10 : 01      half: 11 ------------>|---> bus_be
store_data ------->| byte: {sd[7:0], sd[7:0]}   half: sd ------------------------->|---> bus_wdata
                   |                                                               |
bus_rdata -------->| rd_byte = addr[0] ? rdata[15:8] : rdata[7:0]                  |
mem_uns ---------->| byte: uns ? {00, rd_byte} : {8{rd_byte[7]}, rd_byte}          |
                   | half: rdata ------------------------------------------------->|---> load_data
                   +---------------------------------------------------------------+
```

The lsu has no state. It follows the formulas of the task sheet; the choices below are the ones the sheet leaves open.

**misaligned is only raised for a valid load or store.** The sheet says "halfword: misaligned = addr[0]". If that were taken literally, an ADD in MEM whose mem_ctrl[`C_MEM_SIZE] field happened to be SZ_H and whose result was odd would raise misaligned. trap_ctrl (T19) qualifies it with mem_valid but not with mem_rd/mem_wr, so it would take a bogus misaligned trap. Gating with `mem_valid & (mem_rd | mem_wr)` costs nothing (the same terms are already in bus_req) and removes that dependency on how control fills the unused fields. For every real LH/SH the result is identical to the sheet.

**Reserved mem_size encodings (2, 3) behave like SZ_H.** Control never produces them. Treating everything that is not SZ_B as a halfword keeps be=11 and the alignment check consistent, so even a corrupted size can never put an illegal be/addr combination on the bus (rule 5).

**bus_be, bus_wdata and load_data are not gated.** They are defined for every input combination exactly as in the sheet, and only bus_req says whether they matter. This keeps every output at most one LUT plus one MUXF7 deep. Because the EX/MEM register is frozen while mem_stall=1 (Section 7.5), all bus outputs stay stable during a wait, which is what rule 1 needs.

**No err input.** Faults come back through the MMU (T16): it answers bus_ready=1 at once when it blocks an access, so a fault never stalls, and it reports mmu_fault / bus_err straight to trap_ctrl.

**Timing.** mem_stall is a combinational function of bus_ready, and it feeds the hazard unit, which drives every pipeline enable. In the lsu it depends on 7 inputs (mem_valid, mem_rd, mem_wr, mem_size[1:0], addr[0], bus_ready), so it is at most a LUT6 plus a MUXF7; Yosys finds no path deeper than that. The deepest path in the lsu is the byte select plus sign extension into load_data[15:8] (one LUT6 + one MUXF7).

### 3.2 bus_checker

All signals are sampled at the rising edge of clk, so a check sees the values of the cycle that is ending, the same way a slave does (rule 2). Each rule is a combinational flag in an `always @*` block; the clocked block only prints and updates counters with non-blocking assignments (Section 5.1 style even though the module is simulation-only). Every violation prints

```
BUSCHK <NAME> t=<time> rule <n>: <message>
```

and adds one to error_count. Two different rules broken in the same cycle count as two.

| Rule | What the checker flags | Notes |
|---|---|---|
| 1 | (a) req dropped before ready was seen; (b) we, addr, be or wdata changed while waiting (req=1 and ready!=1 in the previous cycle); (c) req is X/Z; (d) we/addr/be has X/Z at the start of a transfer, or wdata has X/Z at the start of a write | "Valid" in rule 1 is read as "known". wdata is compared on reads too, because the rule says all of them stay stable; X on wdata is only flagged for writes, since nobody samples it on a read. |
| 2 | ready is X/Z while req=1 | The completion edge (req=1 and ready=1) is undefined otherwise. |
| 3 | ready=1, or ready X/Z, while req=0 | |
| 4 | nothing to violate | Implemented as the definition: after a completion edge, req=1 starts a new transfer, so the rule 1 tracking restarts and rule 5 is checked again. Back-to-back transfers are counted (n_b2b). |
| 5 | be=00; be=11 with addr[0]=1; be=01 with addr[0]=1; be=10 with addr[0]=0; a byte write whose wdata[15:8] != wdata[7:0] | Checked once, in the first cycle of each transfer. Rule 1 keeps the fields stable after that, so a bad transfer with 5 wait states is one violation, not six. |
| 6 | err=1 (or X) unless req=1, ready=1 and the address is unmapped | Unmapped = 0x8500-0xFFFF. The map comes from Section 8.1 through `SLV_GPIO..`SLV_MMU (pages 0x80-0x84), not a hard-coded table. |
| timeout | MAX_WAIT consecutive cycles with req=1 and ready=0 in one transfer | Printed as `rule 7: timeout`. Fires at the MAX_WAIT-th waiting cycle, once per transfer, however long the slave stays stuck. A transfer with MAX_WAIT-1 wait states is fine. |

Other decisions:

- **Reset.** While rst is not 0 (1, X or Z) nothing is checked and the previous-cycle state is cleared. error_count is not cleared by rst: a violation is never lost if a testbench resets the design again.
- **Not checked: "an unmapped access must get err".** The checker is also attached to slave ports and to the lsu-mmu link, where err does not exist and is tied to 0. On those links, and on virtual addresses before the MMU, the reverse check would give false errors. T15's own tests cover that the decoder raises err.
- **Not checked: rdata contents.** Reading a RAM word that was never written gives X in simulation; that is not a protocol error. rdata is an input only so that the port list matches the sheet (Verilator UNUSEDSIGNAL waived for it).
- **Extra visibility.** Per-rule counters (n_rule1, n_rule2, n_rule3, n_rule5, n_rule6, n_timeout), last_rule, and statistics (n_xfer, n_rd, n_wr, n_b2b, n_err_resp, max_wait) are plain regs that a testbench can read hierarchically. The task `report` prints them.

## 4. Verification

```
make test  ->  tb_lsu: PASS    tb_bus_checker: PASS
make lint  ->  clean (iverilog -g2005 -Wall, verilator --lint-only -Wall: no warnings)
make mutate -> MUTATION SCORE 25/25
```

Simulator: Icarus Verilog 12.0. Both testbenches dump a VCD (`tb_lsu.vcd`, `tb_bus_checker.vcd`) and end with exactly one line `PASS` or `FAIL: <n> errors`.

### tb_lsu

The MEM-stage inputs come from a model of the EX/MEM register that only loads a new operation when mem_stall=0, the same way the hazard unit freezes the pipeline. A 64 KB slave model answers with a programmable number of wait states and writes byte lanes at the completion edge. An independent reference model predicts every lsu output in every cycle, and a shadow memory predicts what the slave memory should contain. bus_checker is attached to the lsu bus.

| Test ID | What it checks | Ops | Result |
|---|---|---|---|
| T14-TD | The task-sheet timing diagram: LB 0x0101 with one wait state (rdata AB80, load_data FFAB, mem_stall in cycle 1 only), SB 0x34 to 0x0103 (be=10, wdata 3434), LH 0x0105 misaligned | 5 | pass |
| T14-1 | Loads: every byte value 0x00-0xFF (so all of 0x80-0xFF) in both lanes with LB and LBU; LH at random even addresses; 1000 random LB/LBU/LH over random memory; 0-3 wait states | 2324 | pass |
| T14-2 | Stores: SB at even/odd addresses (be, replicated wdata, only one byte lane changes in memory), SH; directed read-back (two SB then LH = 3C5A; SH BEEF then LB = FFBE, LBU = 00EF); 800 random SB/SH | 806 | pass |
| T14-3 | Misaligned LH and SH at odd addresses incl. 0x0001, 0x7FFF, 0x8001, 0xFFFF: misaligned=1, bus_req=0, mem_stall=0, one cycle in MEM, memory unchanged even with a 5-wait slave; LB/SB at the same odd addresses are not misaligned | 256 | pass |
| T14-4 | Wait states 0, 1 and 5 for LB, LBU, LH, SB, SH at even/odd addresses: mem_stall=1 for exactly n cycles, op stays n+1 cycles in MEM, all bus outputs identical in every waiting cycle | 30 | pass |
| T14-5 | mem_valid=0 with mem_rd or mem_wr, and mem_valid=1 with neither (incl. SZ_H at odd address): no request, no stall, misaligned=0, memory unchanged | 400 | pass |
| T14-R | Constrained-random regression: all op kinds, bubbles, ALU ops, 20 % misaligned halfwords, 0-5 wait states; full memory image compared with the shadow at the end | 5000 | pass |
| (checker) | bus_checker on the lsu bus over the whole run: 7298 transfers, 6434 back-to-back, error_count=0 | | pass |

Total: 8822 operations, 17304 cycles.

### tb_bus_checker (T14-6)

| Test ID | What it checks | Result |
|---|---|---|
| T14-6 (a) | 10 000 correct random transfers from independent master and slave models: reads and writes, bytes and halfwords, RAM / MMIO / unmapped addresses (unmapped answered with ready+err like the decoder), 0 to MAX_WAIT-1 wait states, 40 % back-to-back, idle cycles with random or X fields, X wdata on some reads. error_count=0 for MAX_WAIT=8 and for a second instance with default parameters. (4976 rd, 5024 wr, 3960 back-to-back, 1539 err responses, max wait 7) | pass |
| T14-6 rule 1a-1g | addr / wdata / be / we changed while waiting, req dropped before ready, X addr at start, X req: each +1, rule 1 only | pass |
| T14-6 rule 2 | ready X during a request: +1 | pass |
| T14-6 rule 3a, 3b | ready held one cycle after completion; ready on an idle bus: +1 each | pass |
| T14-6 rule 5a-5e | halfword at odd address (with 2 waits, still +1), be=01 at odd, be=10 at even, byte write not replicated, be=00: +1 each | pass |
| T14-6 rule 6a-6e | err for RAM address, err before ready, err without req, err X, err at 0x84FE (last mapped halfword): +1 each; err at 0x8500 and 0xFFFE: +0 | pass |
| T14-6 timeout | MAX_WAIT-1 waits: +0; MAX_WAIT waits: +1; slave stuck 3*MAX_WAIT cycles: +1 (reported at the MAX_WAIT-th cycle, once) | pass |
| T14-6 rule 4 | back-to-back transfers incl. req held after completion with the same fields: +0, counted as 4 transfers / 3 back-to-back | pass |
| T14-6 extra | rules 3 and 6 in the same cycle: +2; violations while rst=1: +0 and count kept; 500 more correct transfers after the faults: +0; default-parameter instance counts the same violations minus timeouts (22 vs 24) | pass |

### Mutation test

`scripts/mutation_test.py` copies an RTL file, injects one bug, and runs the matching testbench. A mutant is killed when the testbench prints FAIL.

| lsu mutant | tests that failed |
|---|---|
| misaligned not gated by valid/rd/wr | T14-5, T14-R |
| misaligned also for byte accesses | T14-TD, T14-1, T14-2, T14-3, T14-4, T14-5, T14-R |
| bus_req not blocked by misaligned | T14-TD, T14-3, T14-4, T14-R |
| bus_req ignores mem_valid | T14-5, T14-R |
| mem_stall not gated by bus_req | T14-TD, T14-3, T14-5, T14-R |
| byte lanes swapped on load | T14-TD, T14-1, T14-2, T14-3, T14-4, T14-R |
| byte enables swapped | all |
| byte store data not replicated | all |
| LB zero-extends | T14-TD, T14-1, T14-2, T14-3, T14-4, T14-R |
| LBU sign-extends (mem_uns ignored) | T14-1, T14-2, T14-4, T14-R |
| sign bit taken from bit 6 | T14-TD, T14-1, T14-2, T14-3, T14-4, T14-R |
| bus_we driven from mem_rd | T14-TD, T14-5, T14-R |

| bus_checker mutant | tests that failed |
|---|---|
| rule 1 does not compare wdata | T14-6 rule 1b |
| withdrawn req not detected | T14-6 rule 1e |
| X fields ignored | T14-6 rule 1f |
| rule 2 not checked | T14-6 rule 2 |
| rule 3 not checked | T14-6 rule 3a, 3b, rules 3+6 |
| rule 4 broken (held req after completion treated as the same transfer) | T14-6 (a) (10 000 false errors on the correct stream) and 19 fault sub-tests |
| rule 5 checked every cycle instead of once per transfer | T14-6 rule 5a, 5b, 5d (the multi-cycle ones) |
| rule 5 replication check missing | T14-6 rule 5d |
| rule 6 map off by one page (0x84xx unmapped) | T14-6 rule 6e |
| rule 6 allows err without ready | T14-6 rule 6b |
| timeout repeats every cycle after MAX_WAIT | T14-6 timeout (stuck slave) |
| timeout one cycle early | T14-6 (a) (427 false errors), timeout boundary, recovery |
| checks active during reset | T14-6 reset test |

Result: 25 / 25 killed.

### Waveform

All screenshots are Vivado behavioural simulations (`sim_1`, top = `tb_lsu` or `tb_bus_checker`) and are stored in `docs/`. In every picture `errors` stays at 00000000, i.e. the lsu run is clean.

**tb_lsu (lsu + bus_checker on the bus)**

1. Loads with wait states: `docs/G14_LSU_Load_Wait.png`

   ![LSU load with wait states](../docs/G14_LSU_Load_Wait.png)

   - `mem_rd=1`, `mem_valid=1`, `bus_req=1`, `bus_we=0`; the address steps 10AF, 10B0, 10B1, ... 10B6.
   - `bus_be` follows addr[0]: 1 (01) for even and 2 (10) for odd addresses.
   - `mem_stall` is high exactly while `bus_ready=0`, for `wait_cfg` = 1 or 2 cycles per access, and `stalls` counts it.
   - `load_data` is the selected byte of `bus_rdata`, extended by `mem_uns`: at 10B0 `bus_rdata=9B58` gives `load_data=0058`.

2. Stores: `docs/G14_LSU_Store.png`

   ![LSU stores](../docs/G14_LSU_Store.png)

   - `mem_wr=1`; with `mem_size=0` (byte) at 0500 / 0501, `bus_be` is 01 / 10 and `bus_wdata` carries the store byte in both lanes (`store_data=5678` at 0501 gives `bus_wdata=7878`).
   - `mem_stall=1` for the `wait_cfg` wait states (0, 1 or 5), then the op completes and the next one starts.
   - On the left, halfword accesses (`mem_size=1`) at odd addresses 0321, 0323, ... show `misaligned=1`, `bus_req=0`, no stall.

3. Misaligned halfword: `docs/G14_LSU_Misaligned.png`

   ![LSU misaligned](../docs/G14_LSU_Misaligned.png)

   - `mem_size=1` (halfword) with odd `addr` (0301, 0303, ... 0315): `misaligned=1`, `bus_req=0`, `mem_stall=0`.
   - No stall even though `wait_cfg=5`, because no bus request is made. `bus_be` stays 3 and `bus_wdata` equals `store_data` (unused, since `bus_req=0`).

**tb_bus_checker (fault injection)**

Signals: `m_*` = master side, `s_ready/s_err/s_rdata` = slave side (`slv_manual=1`, driven by `man_ready/man_err`). `err_cnt` is the number of rule violations counted so far and must step by one at the clock edge where the fault is seen.

| Screenshot | What the waveform shows | err_cnt step |
|---|---|---|
| `docs/G14_buschecker rule1.png` | `m_req=1` held, `s_ready=0`, `m_addr` changes from 0100 to 0102 while the request is waiting (rule 1: stable until ready) | 0 -> 1 |
| `docs/G14_buschecker rule 2.png` | `s_ready=X` while `m_req=1` (rule 2: ready must be known); ready returns to 1 after the fault | 1 -> 2 |
| `docs/G14_buschecker rule 3.png` | `m_req=0` while `s_ready=1` (rule 3: no ready on an idle bus) | 2 -> 3 |
| `docs/G14_buschecker rule 4.png` | `m_req` held high over consecutive cycles with `s_ready=0`, same fields (`0100`, `be=3`) | 4 -> 5 |
| `docs/G14_buschecker rule 5.png` | `m_be=00` / `m_addr=0000` cycles between requests, and the 0100 request with `be=3` | 3 -> 4, then 4 -> 5 |
| `docs/G14_buschcker rue 6.png` | `m_addr=0110`, `m_be=3`, `s_err=0`, `s_ready` rising (rule 6 err/ready check) | 5 -> 6 |

**Rule 1**

![bus_checker rule 1](../docs/G14_buschecker%20rule1.png)

**Rule 2**

![bus_checker rule 2](../docs/G14_buschecker%20rule%202.png)

**Rule 3**

![bus_checker rule 3](../docs/G14_buschecker%20rule%203.png)

**Rule 4**

![bus_checker rule 4](../docs/G14_buschecker%20rule%204.png)

**Rule 5**

![bus_checker rule 5](../docs/G14_buschecker%20rule%205.png)

**Rule 6**

![bus_checker rule 6](../docs/G14_buschcker%20rue%206.png)

The checker prints `BUSCHK <NAME> t=<time> rule <n>: <message>` for every step shown. The final error count of the clean 10 000-transfer run is 0 (`errors=00000000`, `n=00002710` transfers in every screenshot).

## 5. Synthesis (out of context, 50 MHz)

lsu only; bus_checker is simulation-only.

| Tool / part | LUT | FF | LUTRAM | BRAM | DSP | worst path (ns) | path description |
|---|---|---|---|---|---|---|---|
| Yosys 0.33, xcup (ZCU104, XCZU7EV) | 29 logic + 7 route-through LUT1, 8 MUXF7 | 0 | 0 | 0 | 0 | est. 1-2 (slack ~18) | mem_uns / addr[0] / bus_rdata[15:8] -> byte select + sign extension (LUT6) -> MUXF7 -> load_data[15:8] |
| Yosys 0.33, xc7 (Basys 3, XC7A35T) | same as above | 0 | 0 | 0 | 0 | est. 1-2 | same |
| Vivado 2025.2, xczu7ev-ffvc1156-2-e | 28 (LUT6×11, LUT5×8, LUT4×8, LUT3×2, LUT2×1; 0 MUXF7) | 0 | 0 | 0 | 0 | 0.317 (slack 19.658) | mem_size[1] -> is_byte (LUT2) -> load_data[8] (LUT6) |

Latches: 0 — confirmed by both Yosys (`PROC_DLATCH: No latch inferred` on every `always @*` output) and Vivado (0 LD* cells after implementation).

The Yosys worst-path figures are estimates; Yosys does not time Xilinx parts. The Vivado row is from a post-place-and-route run using `syn/vivado_ooc.tcl` with Vivado 2025.2 on the ZCU104 target (xczu7ev-ffvc1156-2-e). Note that Vivado absorbed the MUXF7s into LUT inputs, reducing the primitive count from Yosys's 36 to 28.

## 5.2 OpenLane 2 / SKY130 Physical Design (ASIC Layout)

The ASIC physical-design flow uses the SkyWater SKY130 PDK with the
`sky130_fd_sc_hd` standard-cell library and OpenLane 2 / OpenROAD.
This is a separate ASIC implementation; its metrics must not be mixed
with the Vivado FPGA figures above.

**Flow configuration**
- Clock target: 50 MHz (20 ns period); `clk` port added via thin wrapper `lsu_wrap`.
- SDC: `create_clock -name clk -period 20.0 [get_ports clk]`; input/output delay 4 ns.
- Floorplan: relative sizing, `FP_CORE_UTIL = 40`, `PL_TARGET_DENSITY = 0.45`.
- PDK: `sky130A`, library: `sky130_fd_sc_hd`.

**Layout metrics (LSU — `lsu.gds`)**

| Metric | Value |
|---|---|
| Standard cells placed | 314 |
| Die area | 14 400 µm² (120 × 120 µm) |
| Core area | 10 630 µm² (108.56 × 97.92 µm) |
| Cell utilisation | 9.76 % |
| Worst setup slack | +9.75 ns (timing clean) |
| Hold violations | 0 |
| Routing DRC errors | 0 (converged in 4 iterations) |
| Magic DRC violations | **0** |
| KLayout DRC violations | **0** |
| LVS result | **Clean** (0 net / device / pin differences) |
| Antenna violations | 0 |
| Power-grid violations | 0 |

**GDS deliverable**

| Module | Path in this archive |
|---|---|
| LSU | `OpenLane_GDS/lsu.gds` |

The GDS is the Magic stream-out product from `final/gds/` of the OpenLane run.
Full run metrics are in `OpenLane_GDS/lsu_metrics.json`.

**GDS layout view**

![LSU GDS layout (OpenLane, SKY130)](../docs/G14_LSU_GDS_layout.jpg)

Layout of `lsu.gds` (placed and routed, scale bar 10 / 20 µm): standard-cell rows with the power stripes (red/pink) and routed signal nets (green); input pins on the left and top, output pins on the right and bottom.

## 6. Task-specific items

### 6.1 bus_checker release (for G15, G16, G17, G20, G21, G22, G24)

Copy `rtl/bus_checker.v` next to your testbench and add it to your iverilog command line. It needs `rv16_defs.vh` on the include path (`-I include`).

Master side of a link (for example the core bus in tb_soc, or the m_* port of bus.v in tb_bus):

```verilog
wire [31:0] chk_errors;
bus_checker #(.NAME("core"), .MAX_WAIT(1000)) u_chk_core (
  .clk(clk), .rst(rst),
  .req(m_req), .we(m_we), .addr(m_addr), .wdata(m_wdata), .be(m_be),
  .rdata(m_rdata), .ready(m_ready), .err(m_err),
  .error_count(chk_errors)
);
```

Slave port (no err, tie it to 0):

```verilog
wire [31:0] chk_ram_errors;
bus_checker #(.NAME("ram")) u_chk_ram (
  .clk(clk), .rst(rst),
  .req(s_req), .we(s_we), .addr(s_addr), .wdata(s_wdata), .be(s_be),
  .rdata(s_rdata), .ready(s_ready), .err(1'b0),
  .error_count(chk_ram_errors)
);
```

At the end of your test:

```verilog
u_chk_ram.report;                                   // optional summary lines
if (chk_ram_errors != 0) errors = errors + chk_ram_errors;
```

Things to know when you use it:

- Drive your testbench stimulus away from the rising edge (on the falling edge, or with non-blocking assignments at the rising edge). The checker samples at the rising edge.
- Keep wdata stable during a read wait too; rule 1 covers all fields. The lsu does this already.
- Unmapped addresses (0x8500 and up) must be answered with ready=1 and err=1 together. err with any mapped address is a rule 6 violation.
- `grep BUSCHK sim.log` lists every violation with its time and rule number. The timeout is printed as `rule 7`.
- For a deliberately faulty test, read `u_chk.n_rule1`, `u_chk.n_rule5`, `u_chk.n_timeout`, `u_chk.last_rule` and so on to check which rule fired.
- Choose MAX_WAIT above the longest legal wait of the slave (RAM has 1 wait state; the default 1000 is fine for everything in the SoC).

### 6.2 Integration notes for G24

- lsu inputs: `mem_ctrl[`C_MEM_RD]`, `[`C_MEM_WR]`, `[`C_MEM_SIZE]`, `[`C_MEM_UNS]`, `addr = mem_result`, `store_data = mem_store_data` (glue table of T24).
- bus_* outputs go to the c_* port of mmu (T16); bus_rdata / bus_ready come back from c_rdata / c_ready.
- misaligned goes to trap_ctrl.lsu_misaligned, mem_stall to hazard_unit.mem_stall, load_data to wb_mux.
- The lsu adds no register stage, so a zero-wait slave completes in the same cycle (no mem_stall).

## 7. Known issues

- bus_checker does not check that an unmapped access gets err (see 3.2). This is covered by T15's tests.
- Verilator waivers in bus_checker.v: `rdata` (kept for the fixed port list; no rule constrains read data) and `last_rule` (read hierarchically by testbenches). Both are annotated with `/* verilator lint_off/on UNUSEDSIGNAL */` in the source.
