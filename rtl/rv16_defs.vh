// =====================================================================
// rv16_defs.vh -- shared definitions for the RV16 processor project
// Owned by the coordinator. Do not edit; request changes in writing.
// =====================================================================
// (Copy transcribed verbatim from Appendix A of the handbook, v1.0.
//  Included here only so that the G14 deliverable compiles stand-alone.)
`ifndef RV16_DEFS_VH
`define RV16_DEFS_VH

// ---------------- reset / constants ----------------
`define RESET_PC       16'h0000
`define NOP_INST       32'h00000013  // addi x0,x0,0
`define BAUD_DIV_RESET 16'd434       // 50 MHz / 115200 baud
`define TOHOST_ADDR    16'h80FE      // test pass/fail mailbox (GPIO window)
`define TOHOST_PASS    16'h600D      // fail code: 16'hBAD0 | test number

// ---------------- major opcodes (inst[6:0]) ----------------
`define OP_LUI     7'b0110111
`define OP_AUIPC   7'b0010111
`define OP_JAL     7'b1101111
`define OP_JALR    7'b1100111
`define OP_BRANCH  7'b1100011
`define OP_LOAD    7'b0000011
`define OP_STORE   7'b0100011
`define OP_IMM     7'b0010011
`define OP_OP      7'b0110011
`define OP_FENCE   7'b0001111
`define OP_SYSTEM  7'b1110011

// ---------------- exact SYSTEM words ----------------
`define INST_ECALL  32'h00000073
`define INST_EBREAK 32'h00100073
`define INST_MRET   32'h30200073
`define INST_WFI    32'h10500073

// ---------------- instruction IDs (decoder output inst_id) ----------------
`define I_ILLEGAL 6'd0
`define I_LUI     6'd1
`define I_AUIPC   6'd2
`define I_JAL     6'd3
`define I_JALR    6'd4
`define I_BEQ     6'd5
`define I_BNE     6'd6
`define I_BLT     6'd7
`define I_BGE     6'd8
`define I_BLTU    6'd9
`define I_BGEU    6'd10
`define I_LB      6'd11
`define I_LH      6'd12
`define I_LBU     6'd13
`define I_SB      6'd14
`define I_SH      6'd15
`define I_ADDI    6'd16
`define I_SLTI    6'd17
`define I_SLTIU   6'd18
`define I_XORI    6'd19
`define I_ORI     6'd20
`define I_ANDI    6'd21
`define I_SLLI    6'd22
`define I_SRLI    6'd23
`define I_SRAI    6'd24
`define I_ADD     6'd25
`define I_SUB     6'd26
`define I_SLL     6'd27
`define I_SLT     6'd28
`define I_SLTU    6'd29
`define I_XOR     6'd30
`define I_SRL     6'd31
`define I_SRA     6'd32
`define I_OR      6'd33
`define I_AND     6'd34
`define I_FENCE   6'd35
`define I_ECALL   6'd36
`define I_EBREAK  6'd37
`define I_MRET    6'd38
`define I_WFI     6'd39
`define I_CSRRW   6'd40
`define I_CSRRS   6'd41
`define I_CSRRC   6'd42
`define I_CSRRWI  6'd43
`define I_CSRRSI  6'd44
`define I_CSRRCI  6'd45
`define I_MUL     6'd46
`define I_MULH    6'd47
`define I_MULHSU  6'd48
`define I_MULHU   6'd49
`define I_DIV     6'd50
`define I_DIVU    6'd51
`define I_REM     6'd52
`define I_REMU    6'd53

// ---------------- control bundle id_ctrl / ex_ctrl / mem_ctrl ----------------
`define CTRL_W     30
`define C_RF_WEN   0
`define C_A_SEL    2:1
`define C_B_SEL    4:3
`define C_ALU_OP   8:5
`define C_WB_SEL   10:9
`define C_MEM_RD   11
`define C_MEM_WR   12
`define C_MEM_SIZE 14:13
`define C_MEM_UNS  15
`define C_BR       16
`define C_BR_F3    19:17
`define C_JAL      20
`define C_JALR     21
`define C_MD_EN    22
`define C_MD_OP    25:23
`define C_CSR_EN   26
`define C_CSR_OP   28:27
`define C_MRET     29

// ---------------- field encodings ----------------
`define A_RS1  2'd0
`define A_PC   2'd1
`define A_ZERO 2'd2

`define B_RS2  2'd0
`define B_IMM  2'd1
`define B_FOUR 2'd2
`define B_ZERO 2'd3

`define IMM_I  3'd0
`define IMM_S  3'd1
`define IMM_B  3'd2
`define IMM_U  3'd3
`define IMM_J  3'd4
`define IMM_Z  3'd5

`define ALU_ADD  4'd0
`define ALU_SUB  4'd1
`define ALU_SLL  4'd2
`define ALU_SLT  4'd3
`define ALU_SLTU 4'd4
`define ALU_XOR  4'd5
`define ALU_SRL  4'd6
`define ALU_SRA  4'd7
`define ALU_OR   4'd8
`define ALU_AND  4'd9

`define WB_EX  2'd0
`define WB_MEM 2'd1
`define WB_CSR 2'd2

`define SZ_B 2'd0
`define SZ_H 2'd1

`define MD_MUL    3'd0
`define MD_MULH   3'd1
`define MD_MULHSU 3'd2
`define MD_MULHU  3'd3
`define MD_DIV    3'd4
`define MD_DIVU   3'd5
`define MD_REM    3'd6
`define MD_REMU   3'd7

`define CSR_READ 2'd0
`define CSR_W    2'd1
`define CSR_S    2'd2
`define CSR_C    2'd3

`define BR_EQ  3'b000
`define BR_NE  3'b001
`define BR_LT  3'b100
`define BR_GE  3'b101
`define BR_LTU 3'b110
`define BR_GEU 3'b111

`define FWD_RF  2'd0
`define FWD_WB  2'd1
`define FWD_MEM 2'd2

`define PRIV_U 2'b00
`define PRIV_M 2'b11

// ---------------- CSR addresses ----------------
`define CSR_MSTATUS   12'h300
`define CSR_MISA      12'h301
`define CSR_MIE       12'h304
`define CSR_MTVEC     12'h305
`define CSR_MSCRATCH  12'h340
`define CSR_MEPC      12'h341
`define CSR_MCAUSE    12'h342
`define CSR_MTVAL     12'h343
`define CSR_MIP       12'h344
`define CSR_MCYCLE    12'hB00
`define CSR_MINSTRET  12'hB02
`define CSR_MCYCLEH   12'hB80
`define CSR_MINSTRETH 12'hB82
`define CSR_MHARTID   12'hF14
`define MISA_VALUE    16'h1100
`define MSTATUS_MIE   3
`define MSTATUS_MPIE  7
`define MSTATUS_MPP   12:11
`define MIE_MTIE      7
`define MIE_MEIE      11

// ---------------- exception causes (pipeline exc_cause[3:0]) ----------------
`define CAUSE_MISALIGNED_FETCH 4'd0
`define CAUSE_FETCH_FAULT      4'd1
`define CAUSE_ILLEGAL          4'd2
`define CAUSE_BREAKPOINT       4'd3
`define CAUSE_MISALIGNED_LOAD  4'd4
`define CAUSE_LOAD_FAULT       4'd5
`define CAUSE_MISALIGNED_STORE 4'd6
`define CAUSE_STORE_FAULT      4'd7
`define CAUSE_ECALL_U          4'd8
`define CAUSE_ECALL_M          4'd11
// interrupt causes (full 16-bit mcause values)
`define CAUSE_IRQ_TIMER        16'h8007
`define CAUSE_IRQ_EXT          16'h800B

// ---------------- memory map / bus ----------------
`define IMEM_LIMIT 16'h4000  // fetch addresses >= this fault
`define SLV_RAM    0         // 0x0000-0x7FFF
`define SLV_GPIO   1         // 0x8000-0x80FF
`define SLV_UART   2         // 0x8100-0x81FF
`define SLV_TIMER  3         // 0x8200-0x82FF
`define SLV_INTC   4         // 0x8300-0x83FF
`define SLV_MMU    5         // 0x8400-0x84FF
`define NUM_SLAVES 6

// ---------------- interrupt sources at the INTC ----------------
`define IRQ_UART_RX 0
`define IRQ_UART_TX 1
`define IRQ_GPIO    2

`endif
