`include "mycpu.h"

module exe_stage(
    input                          clk           ,
    input                          reset         ,
    //allowin
    input                          ms_allowin    ,
    output                         es_allowin    ,
    //from ds
    input                          ds_to_es_valid,
    input  [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus  ,
    input                          ds_to_es_valid1,
    input  [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus1 ,
    input  [31:0]                  ds_mul_operand_a,
    input  [31:0]                  ds_mul_operand_b,
    input                          ds_late_lw_rs,
    input                          ds_late_lw_rt,
    input                          ds_late_mul_rs,
    input                          ds_late_mul_rt,
    input  [31:0]                  ms_mul_bypass_value,
    //to ms
    output                         es_to_ms_valid,
    output [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus  ,
    output                         es_to_ms_valid1,
    output [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus1 ,
    output [`ES_TO_DS_BUS_WD -1:0] es_to_ds_bus,
    output [`ES_TO_DS_BUS_WD -1:0] es_to_ds_bus1,
    output                         es_lw_complete_now,
    output                         es_mul_complete_now,
    output                         perf_divide_busy,
    // branch redirect resolved from registered ID/EX operands
    output [`BR_BUS_WD       -1:0] es_br_bus,
    // data sram interface
    output        data_sram_en   ,
    output [ 3:0] data_sram_wen  ,
    output [31:0] data_sram_addr ,
    output [31:0] data_sram_wdata,
    output        data_sram_ext_store_fast,
    output        data_sram_base_load_fast,
    input         data_sram_ext_store_ready,
    input         data_sram_fusion_fast_valid,
    input  [31:0] data_sram_fusion_fast_rdata,
    input  [31:0] data_sram_rdata,
    input         data_sram_data_ok
);

reg         es_valid      ;
reg         es_valid1     ;
reg         es_branch_redirected;
reg         es0_memory_pending;
reg         es1_memory_pending;
reg         fusion_load_done;
reg         es_late_lw_rs;
reg         es_late_lw_rt;
reg         es_late_mul_rs;
reg         es_late_mul_rt;
wire        es_ready_go   ;
wire        es_fire       ;

reg  [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus_r;
reg  [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus1_r;
wire [11:0] es_branch_op;
wire [31:0] es_branch_target;
wire        es_predicted_taken;
wire        es_delay_slot_paired;
wire [11:0] es_alu_op     ;
wire [ 4:0] es_mdu_op     ;
wire        es_inst_mul   ;
wire        es_load_op    ;
wire        es_load_byte  ;
wire        es_load_half  ;
wire        es_load_unsigned;
wire        es_load_left  ;
wire        es_load_right ;
wire        es_store_byte ;
wire        es_store_half ;
wire        es_store_left ;
wire        es_store_right;
wire        es_src1_is_sa ;  
wire        es_src1_is_pc ;
wire        es_src2_is_imm; 
wire        es_src2_is_8  ;
wire        es_src2_is_zext;
wire        es_res_from_hi;
wire        es_res_from_lo;
wire        es_res_to_hi;
wire        es_res_to_lo;
wire        es_gr_we      ;
wire        es_mem_we     ;
wire [ 4:0] es_dest       ;
wire [15:0] es_imm        ;
wire [31:0] es_rs_value   ;
wire [31:0] es_rt_value   ;
wire [31:0] es_pc         ;
assign {es_branch_op,
        es_branch_target,
        es_predicted_taken,
        es_delay_slot_paired,
        es_alu_op      ,  //147:136
        es_mdu_op      ,
        es_load_op     ,  //135:135
        es_load_byte   ,
        es_load_half   ,
        es_load_unsigned,
        es_load_left   ,
        es_load_right  ,
        es_store_byte  ,
        es_store_half  ,
        es_store_left  ,
        es_store_right ,
        es_src1_is_sa  ,  //132:132
        es_src1_is_pc  ,  //131:131
        es_src2_is_imm ,  //130:130
        es_src2_is_8   ,  //129:129
        es_src2_is_zext,
        es_res_from_hi ,
        es_res_from_lo ,
        es_res_to_hi,
        es_res_to_lo,
        es_gr_we       ,  //128:128
        es_mem_we      ,  //127:127
        es_dest        ,  //126:122
        es_imm         ,  //121:106
        es_rs_value    ,  //105:74
        es_rt_value    ,  //73 :42
        es_pc             //31 :0
       } = ds_to_es_bus_r;

wire [31:0] es_alu_src1   ;
wire [31:0] es_alu_src2   ;
wire [31:0] es_alu_result ;
wire [ 3:0] sb_wen;
wire [ 3:0] sh_wen;
wire [ 3:0] swl_wen;
wire [ 3:0] swr_wen;
wire [31:0] swl_wdata;
wire [31:0] swr_wdata;
wire [ 3:0] es1_sb_wen;
wire [ 3:0] es1_sh_wen;
wire [ 3:0] es1_swl_wen;
wire [ 3:0] es1_swr_wen;
wire [31:0] es1_swl_wdata;
wire [31:0] es1_swr_wdata;
wire [ 3:0] es1_store_wen;
wire [31:0] es1_store_wdata;
wire        es0_memory;
wire        es1_memory;
wire        es_load_store_fused;
wire        fusion_load_phase;
wire        fusion_store_phase;
wire        fusion_fast_store_phase;
wire        mem_ready_go;
wire        es1_ext_store_fast;
wire [63:0] es_mdu_result ;
reg  [31:0] hi;
reg  [31:0] lo;
wire        es_is_div;
wire        es_is_signed_div;
wire        es_is_mult_hilo;
wire        es_is_multiply;
wire        es_is_signed_multiply;
wire        div_start;
wire        div_busy;
wire        div_result_valid;
wire        div_result_accept;
wire [31:0] div_quotient;
wire [31:0] div_remainder;
wire        mul_start;
reg         mul_busy;
reg         mul_combine_busy;
reg         mul_result_valid;
wire        mul_result_accept;
reg  [63:0] mul_result;
reg  [63:0] mul_unsigned_product_r;
reg  [35:0] mul_ll_r;
reg  [31:0] mul_lh_r;
reg  [31:0] mul_hl_r;
reg  [27:0] mul_hh_r;
reg  [31:0] mul_operand_a_r;
reg  [31:0] mul_operand_b_r;
reg         mul_signed_r;
wire [31:0] mul_signed_high;
(* keep = "true" *) reg [31:0] es_mul_operand_a;
(* keep = "true" *) reg [31:0] es_mul_operand_b;
(* use_dsp = "yes", keep = "true" *) wire [35:0] es_mul_ll;
(* use_dsp = "yes", keep = "true" *) wire [31:0] es_mul_lh;
(* use_dsp = "yes", keep = "true" *) wire [31:0] es_mul_hl;
(* use_dsp = "yes", keep = "true" *) wire [27:0] es_mul_hh;
wire [13:0] es_mul_csa_sum;
wire [13:0] es_mul_csa_carry;
(* use_dsp = "no" *) wire [13:0] es_mul_mid;
wire [31:0] es_mul_low_result;
wire [32:0] mul_cross_r;
wire [18:0] mul_mid_r;
wire [27:0] mul_unsigned_upper_r;
wire [31:0] mul_unsigned_low_r;
wire [31:0] mul_unsigned_high_r;

// These bit positions are in the unchanged low portion of DS_TO_ES_BUS:
// {..., load_op, ..., mem_we, dest, imm, rs, rt, pc}.  Capture the combined
// valid+memory classification on the same edge as the ID/EX bundle.  EX ready
// control then starts from one local register instead of re-decoding valid,
// load and store bits on the global pipeline-allow path.
localparam integer DS_LOAD_OP_BIT = 137;
localparam integer DS_MEM_WE_BIT  = 117;
wire ds0_memory_pending;
wire ds1_memory_pending;
assign ds0_memory_pending = ds_to_es_valid &&
                            (ds_to_es_bus[DS_LOAD_OP_BIT] ||
                             ds_to_es_bus[DS_MEM_WE_BIT]);
assign ds1_memory_pending = ds_to_es_valid1 &&
                            (ds_to_es_bus1[DS_LOAD_OP_BIT] ||
                             ds_to_es_bus1[DS_MEM_WE_BIT]);

wire        es_res_from_mem;
wire [31:0] es_final_result;
wire [31:0] es_mem_addr;
assign es_inst_mul = es_mdu_op[4];
// Build the product from four independent base-2^18 partial products. Direct
// MUL needs only the low 32 bits, so it no longer crosses the two-DSP 32x32
// cascade required by a full 64-bit result.  MULT/MULTU register the partial
// products and assemble the full unsigned result over later cycles.
assign es_mul_ll = es_mul_operand_a[17:0]  * es_mul_operand_b[17:0];
assign es_mul_lh = es_mul_operand_a[17:0]  * es_mul_operand_b[31:18];
assign es_mul_hl = es_mul_operand_a[31:18] * es_mul_operand_b[17:0];
assign es_mul_hh = es_mul_operand_a[31:18] * es_mul_operand_b[31:18];
// Only bits [13:0] of the three aligned terms contribute to MUL's low
// 32 bits. Compress them with a carry-save stage, then use one carry chain
// instead of two cascaded 14-bit additions.
assign es_mul_csa_sum = es_mul_ll[31:18] ^
                        es_mul_lh[13:0] ^
                        es_mul_hl[13:0];
assign es_mul_csa_carry =
       (es_mul_ll[31:18] & es_mul_lh[13:0]) |
       (es_mul_ll[31:18] & es_mul_hl[13:0]) |
       (es_mul_lh[13:0] & es_mul_hl[13:0]);
assign es_mul_mid = es_mul_csa_sum + {es_mul_csa_carry[12:0], 1'b0};
assign es_mul_low_result = {es_mul_mid, es_mul_ll[17:0]};

assign mul_cross_r = {1'b0, mul_lh_r} + {1'b0, mul_hl_r};
assign mul_mid_r = {1'b0, mul_ll_r[35:18]} +
                   {1'b0, mul_cross_r[17:0]};
assign mul_unsigned_upper_r =
       mul_hh_r + {13'b0, mul_cross_r[32:18]} + mul_mid_r[18];
assign mul_unsigned_low_r = {mul_mid_r[13:0], mul_ll_r[17:0]};
assign mul_unsigned_high_r = {mul_unsigned_upper_r, mul_mid_r[17:14]};
assign mul_signed_high =
       mul_unsigned_product_r[63:32]
       - (mul_operand_a_r[31] ? mul_operand_b_r : 32'b0)
       - (mul_operand_b_r[31] ? mul_operand_a_r : 32'b0);
// Loads and stores always use base + sign-extended immediate.  Keep this
// dedicated AGU independent of the general ALU's source/opcode muxes so the
// external-memory request path does not inherit their timing depth.
assign es_mem_addr = es_rs_value + {{16{es_imm[15]}}, es_imm};
assign es_res_from_mem = es_load_op;
assign es_final_result = es_res_from_hi ? hi :
                         es_res_from_lo ? lo :
                         (es_load_op || es_mem_we)
                                        ? es_mem_addr :
                                          es_alu_result;
// Carry MUL's direct DSP result in its own EX/MEM field.  Selecting it in
// MEM, after both values have been registered, removes the ordinary result
// mux from the single-cycle DSP path without adding an execution cycle.
assign es_to_ms_bus = {es_inst_mul,
                       es_mul_low_result,
                       es_res_from_mem,  //73:73
                       es_load_byte   ,
                       es_load_half   ,
                       es_load_unsigned,
                       es_load_left   ,
                       es_load_right  ,
                       es_gr_we       ,  //69:69
                       es_dest        ,  //68:64
                       es_rt_value    ,
                       es_final_result  ,  //63:32
                       es_pc             //31:0
                      };

// Slot 1 normally shares the single data-memory port with slot 0. The one
// exception is the tagged fused LW->SW pair, which the phase logic below
// serializes while retaining both instructions in the same backend bundle.
wire        es1_load_store_fusion;
wire [11:0] es1_branch_op_unused;
wire [31:0] es1_branch_target_unused;
wire        es1_and_sll2_fusion;
wire [11:0] es1_alu_op;
wire [ 4:0] es1_mdu_op;
wire        es1_load_op;
wire        es1_load_byte;
wire        es1_load_half;
wire        es1_load_unsigned;
wire        es1_load_left;
wire        es1_load_right;
wire        es1_store_byte;
wire        es1_store_half;
wire        es1_store_left;
wire        es1_store_right;
wire        es1_src1_is_sa;
wire        es1_src1_is_pc;
wire        es1_src2_is_imm;
wire        es1_src2_is_8;
wire        es1_src2_is_zext;
wire        es1_res_from_hi;
wire        es1_res_from_lo;
wire        es1_res_to_hi;
wire        es1_res_to_lo;
wire        es1_gr_we;
wire        es1_mem_we;
wire [ 4:0] es1_dest;
wire [15:0] es1_imm;
wire [31:0] es1_rs_value;
wire [31:0] es1_rt_value;
wire [31:0] es1_pc;

assign {es1_load_store_fusion,
        es1_branch_op_unused,
        es1_branch_target_unused,
        es1_and_sll2_fusion,
        es1_alu_op,
        es1_mdu_op,
        es1_load_op,
        es1_load_byte,
        es1_load_half,
        es1_load_unsigned,
        es1_load_left,
        es1_load_right,
        es1_store_byte,
        es1_store_half,
        es1_store_left,
        es1_store_right,
        es1_src1_is_sa,
        es1_src1_is_pc,
        es1_src2_is_imm,
        es1_src2_is_8,
        es1_src2_is_zext,
        es1_res_from_hi,
        es1_res_from_lo,
        es1_res_to_hi,
        es1_res_to_lo,
        es1_gr_we,
        es1_mem_we,
        es1_dest,
        es1_imm,
        es1_rs_value,
        es1_rt_value,
        es1_pc} = ds_to_es_bus1_r;

wire [31:0] es1_alu_src1;
wire [31:0] es1_alu_src2;
wire [31:0] es1_alu_result;
wire [31:0] es1_mem_addr;
wire [31:0] es1_final_result;
wire [63:0] es1_mdu_result_unused;

assign es1_alu_src1 = es1_src1_is_sa ? {27'b0, es1_imm[10:6]} :
                      es1_src1_is_pc ? es1_pc : es1_rs_value;
assign es1_alu_src2 = es1_src2_is_imm ?
                      (es1_src2_is_zext ? {16'b0, es1_imm} :
                                           {{16{es1_imm[15]}}, es1_imm}) :
                      es1_src2_is_8 ? 32'd8 : es1_rt_value;
assign es1_mem_addr = es1_rs_value + {{16{es1_imm[15]}}, es1_imm};
assign es1_final_result = es1_and_sll2_fusion
                        ? {es_alu_result[29:0], 2'b0}
                        : (es1_load_op || es1_mem_we)
                        ? es1_mem_addr : es1_alu_result;

alu u_alu1(
    .alu_op     (es1_alu_op),
    .mdu_op     (5'b0),
    .alu_src1   (es1_alu_src1),
    .alu_src2   (es1_alu_src2),
    .alu_result (es1_alu_result),
    .mdu_result (es1_mdu_result_unused)
);

assign es_to_ms_bus1 = {1'b0,
                        32'b0,
                        es1_load_op,
                        es1_load_byte,
                        es1_load_half,
                        es1_load_unsigned,
                        es1_load_left,
                        es1_load_right,
                         es1_gr_we,
                         es1_dest,
                         es1_rt_value,
                         es1_final_result,
                         es1_pc};

wire es_inst_beq;
wire es_inst_bne;
wire es_inst_bgez;
wire es_inst_bgtz;
wire es_inst_blez;
wire es_inst_bltz;
wire es_inst_bltzal;
wire es_inst_bgezal;
wire es_inst_jal;
wire es_inst_jr;
wire es_inst_j;
wire es_inst_jalr;
wire es_rs_eq_rt;
wire es_rs_ge_z;
wire es_rs_gt_z;
wire es_rs_le_z;
wire es_rs_lt_z;
wire es_branch_condition;
wire es_is_branch;
wire es_br_taken;
wire [31:0] es_redirect_target;

assign {es_inst_beq, es_inst_bne, es_inst_bgez, es_inst_bgtz,
        es_inst_blez, es_inst_bltz, es_inst_bltzal, es_inst_bgezal,
        es_inst_jal, es_inst_jr, es_inst_j, es_inst_jalr} = es_branch_op;
assign es_rs_eq_rt = (es_rs_value == es_rt_value);
assign es_rs_ge_z = ~es_rs_value[31];
assign es_rs_gt_z = ~es_rs_value[31] && (es_rs_value != 32'b0);
assign es_rs_le_z = ~es_rs_gt_z;
assign es_rs_lt_z = es_rs_value[31];
assign es_branch_condition =
       (es_inst_beq    &&  es_rs_eq_rt) ||
       (es_inst_bne    && !es_rs_eq_rt) ||
       (es_inst_bgez   &&  es_rs_ge_z)  ||
       (es_inst_bgtz   &&  es_rs_gt_z)  ||
       (es_inst_blez   &&  es_rs_le_z)  ||
       (es_inst_bltz   &&  es_rs_lt_z)  ||
       (es_inst_bltzal &&  es_rs_lt_z)  ||
       (es_inst_bgezal &&  es_rs_ge_z)  ||
        es_inst_jal || es_inst_jr || es_inst_j || es_inst_jalr;
assign es_is_branch = |es_branch_op;
// A predicted-taken branch redirects in ID. EX redirects only on a
// misprediction: to PC+8 when the prediction should have fallen through, or
// to the branch target for an unpredicted taken branch. A paired store may
// remain here waiting for data_ok, so remember the correction pulse.
assign es_br_taken = es_valid && es_is_branch &&
                     (es_predicted_taken != es_branch_condition) &&
                     !es_branch_redirected;
assign es_redirect_target = es_predicted_taken
                          ? es_pc + 32'd8
                          : es_branch_target;
assign es_br_bus = {es_delay_slot_paired, es_br_taken,
                    es_redirect_target};

assign es_is_signed_div = es_mdu_op[2];
assign es_is_div = es_valid && (es_mdu_op[2] || es_mdu_op[3]);
assign es_is_mult_hilo = es_mdu_op[0] || es_mdu_op[1];
// MULT/MULTU still use the registered multiplier because they update HI/LO.
// The GPR-writing MUL is captured directly by the EX/MEM register and no
// longer occupies EX for an extra result-valid cycle.
assign es_is_multiply = es_valid && es_is_mult_hilo;
assign es_is_signed_multiply = es_mdu_op[0];
assign div_start = es_is_div && !div_busy && !div_result_valid;
assign div_result_accept = es_is_div && div_result_valid && ms_allowin;
assign mul_start = es_is_multiply && !mul_busy &&
                   !mul_combine_busy && !mul_result_valid;
assign mul_result_accept = es_is_multiply && mul_result_valid && ms_allowin;
// The lab3 CPU assumed a single-cycle data RAM.  ThinPAD BaseRAM/ExtRAM and
// UART are multi-cycle slaves, so keep both issue slots in EXE until the one
// permitted memory operation has completed.
// A proven ExtRAM store completes when the registered posted-write entry can
// accept it. Use that registered ready bit directly instead of sending the
// request through top-level decoding, the generic data_ok merge, and back
// into EX. The accept condition is unchanged, but the long EX -> top -> EX
// ready loop is removed.
// A fused pair stays in EX across two registered phases. First the normal
// load handshake completes and top-level captures its return data. In the
// following phase that registered data is offered to the existing Store
// buffer. This removes the separate load-use issue bubble without creating a
// combinational BaseRAM-data-to-ExtRAM-write path.
assign es_load_store_fused = es_valid && es_valid1 &&
                             es1_load_store_fusion;
assign fusion_load_phase  = es_load_store_fused && !fusion_load_done;
assign fusion_store_phase = es_load_store_fused &&  fusion_load_done;
assign fusion_fast_store_phase = fusion_load_phase &&
                                 data_sram_fusion_fast_valid &&
                                 es1_ext_store_fast;
assign mem_ready_go = es_load_store_fused
                    ? (fusion_fast_store_phase
                       ? data_sram_ext_store_ready
                       : fusion_store_phase &&
                       (data_sram_ext_store_fast
                        ? data_sram_ext_store_ready
                        : data_sram_data_ok))
                    : (!(es0_memory || es1_memory) ||
                       (data_sram_ext_store_fast
                        ? data_sram_ext_store_ready
                        : data_sram_data_ok));
assign es_ready_go = mem_ready_go &&
                     (!es_is_div || div_result_valid) &&
                     (!es_is_multiply || mul_result_valid);
assign es_fire = es_valid && es_ready_go && ms_allowin;
assign perf_divide_busy = es_is_div && !div_result_valid;
assign es_allowin     = !(es_valid || es_valid1) || es_ready_go && ms_allowin;
assign es_to_ms_valid =  es_valid && es_ready_go;
assign es_to_ms_valid1 = es_valid1 && es_ready_go;
assign es_lw_complete_now = es_valid && es_load_op &&
                            !es_load_byte && !es_load_half &&
                            !es_load_left && !es_load_right &&
                            es_ready_go && ms_allowin;
assign es_mul_complete_now = es_valid && es_inst_mul &&
                             es_ready_go && ms_allowin;
always @(posedge clk) begin
    if (reset) begin
        es_valid <= 1'b0;
        es_valid1 <= 1'b0;
        es0_memory_pending <= 1'b0;
        es1_memory_pending <= 1'b0;
        fusion_load_done <= 1'b0;
        es_branch_redirected <= 1'b0;
        es_late_lw_rs <= 1'b0;
        es_late_lw_rt <= 1'b0;
        es_late_mul_rs <= 1'b0;
        es_late_mul_rt <= 1'b0;
    end
    else if (es_allowin) begin
        es_valid <= ds_to_es_valid;
        es_valid1 <= ds_to_es_valid1;
        es0_memory_pending <= ds0_memory_pending;
        es1_memory_pending <= ds1_memory_pending;
        fusion_load_done <= 1'b0;
        es_branch_redirected <= 1'b0;
        es_late_lw_rs <= ds_to_es_valid && ds_late_lw_rs;
        es_late_lw_rt <= ds_to_es_valid && ds_late_lw_rt;
        es_late_mul_rs <= ds_to_es_valid && ds_late_mul_rs;
        es_late_mul_rt <= ds_to_es_valid && ds_late_mul_rt;
    end
    else if (fusion_load_phase && data_sram_data_ok) begin
        fusion_load_done <= 1'b1;
    end
    else if (es_br_taken) begin
        es_branch_redirected <= 1'b1;
    end

    if (ds_to_es_valid && es_allowin) begin
        ds_to_es_bus_r <= ds_to_es_bus;
        if (ds_to_es_bus[142] || (|ds_to_es_bus[139:138])) begin
            es_mul_operand_a <= ds_mul_operand_a;
            es_mul_operand_b <= ds_mul_operand_b;
        end
    end
    if (ds_to_es_valid1 && es_allowin) begin
        ds_to_es_bus1_r <= ds_to_es_bus1;
    end
end

assign es_alu_src1 = es_src1_is_sa  ? {27'b0, es_imm[10:6]} : 
                     es_src1_is_pc  ? es_pc[31:0] :
                     es_late_lw_rs ? data_sram_rdata :
                     es_late_mul_rs ? ms_mul_bypass_value :
                                     es_rs_value;
assign es_alu_src2 = es_src2_is_imm ?
                     es_src2_is_zext?{16'b0, es_imm[15:0]}:{{16{es_imm[15]}}, es_imm[15:0]} :
                     es_src2_is_8   ? 32'd8 :
                     es_late_lw_rt ? data_sram_rdata :
                     es_late_mul_rt ? ms_mul_bypass_value :
                                     es_rt_value;

alu u_alu(
    .alu_op     (es_alu_op    ),
    .mdu_op     (es_mdu_op    ),
    .alu_src1   (es_alu_src1  ),
    .alu_src2   (es_alu_src2  ),
    .alu_result (es_alu_result),
    .mdu_result (es_mdu_result)
    );

iterative_divider u_iterative_divider(
    .clk          (clk),
    .reset        (reset),
    .start        (div_start),
    .signed_mode  (es_is_signed_div),
    .dividend     (es_rs_value),
    .divisor      (es_rt_value),
    .result_accept(div_result_accept),
    .busy         (div_busy),
    .result_valid (div_result_valid),
    .quotient     (div_quotient),
    .remainder    (div_remainder)
);

// MULT/MULTU keep the existing held-result handshake.  Their operands and the
// shared unsigned product are captured first; signed-high correction is
// registered on the following cycle.  This extra cycle affects only HI/LO
// instructions while removing the duplicate multiplier that previously
// polluted the direct-MUL path.
always @(posedge clk) begin
    if (reset) begin
        mul_busy               <= 1'b0;
        mul_combine_busy       <= 1'b0;
        mul_result_valid       <= 1'b0;
        mul_result             <= 64'b0;
        mul_unsigned_product_r <= 64'b0;
        mul_ll_r                <= 36'b0;
        mul_lh_r                <= 32'b0;
        mul_hl_r                <= 32'b0;
        mul_hh_r                <= 28'b0;
        mul_operand_a_r        <= 32'b0;
        mul_operand_b_r        <= 32'b0;
        mul_signed_r           <= 1'b0;
    end
    else begin
        if (mul_result_valid && mul_result_accept)
            mul_result_valid <= 1'b0;

        if (mul_start) begin
            mul_busy        <= 1'b1;
            mul_ll_r        <= es_mul_ll;
            mul_lh_r        <= es_mul_lh;
            mul_hl_r        <= es_mul_hl;
            mul_hh_r        <= es_mul_hh;
            mul_operand_a_r <= es_rs_value;
            mul_operand_b_r <= es_rt_value;
            mul_signed_r    <= es_is_signed_multiply;
        end
        else if (mul_busy) begin
            mul_busy               <= 1'b0;
            mul_combine_busy       <= 1'b1;
            mul_unsigned_product_r <=
                {mul_unsigned_high_r, mul_unsigned_low_r};
        end
        else if (mul_combine_busy) begin
            mul_combine_busy <= 1'b0;
            mul_result_valid <= 1'b1;
            mul_result       <= mul_signed_r
                              ? {mul_signed_high,
                                 mul_unsigned_product_r[31:0]}
                              : mul_unsigned_product_r;
        end
    end
end

assign sb_wen = 4'b0001 << es_mem_addr[1:0];
assign sh_wen = es_mem_addr[1]?4'b1100:4'b0011;
assign swl_wen =
    es_mem_addr[1:0] == 2'b00 ? 4'b0001 :
    es_mem_addr[1:0] == 2'b01 ? 4'b0011 :
    es_mem_addr[1:0] == 2'b10 ? 4'b0111 :
                                  4'b1111;
assign swl_wdata =
    es_mem_addr[1:0] == 2'b00 ? {24'b0, es_rt_value[31:24]} :
    es_mem_addr[1:0] == 2'b01 ? {16'b0, es_rt_value[31:16]} :
    es_mem_addr[1:0] == 2'b10 ? { 8'b0, es_rt_value[31:8]}  :
                                          es_rt_value;
assign swr_wen =
    es_mem_addr[1:0] == 2'b00 ? 4'b1111 :
    es_mem_addr[1:0] == 2'b01 ? 4'b1110 :
    es_mem_addr[1:0] == 2'b10 ? 4'b1100 :
                                  4'b1000;
assign swr_wdata =
    es_mem_addr[1:0] == 2'b00 ? es_rt_value       :
    es_mem_addr[1:0] == 2'b01 ? es_rt_value << 8  :
    es_mem_addr[1:0] == 2'b10 ? es_rt_value << 16 :
                                  es_rt_value << 24;

assign es1_sb_wen = 4'b0001 << es1_mem_addr[1:0];
assign es1_sh_wen = es1_mem_addr[1] ? 4'b1100 : 4'b0011;
assign es1_swl_wen =
    es1_mem_addr[1:0] == 2'b00 ? 4'b0001 :
    es1_mem_addr[1:0] == 2'b01 ? 4'b0011 :
    es1_mem_addr[1:0] == 2'b10 ? 4'b0111 : 4'b1111;
assign es1_swl_wdata =
    es1_mem_addr[1:0] == 2'b00 ? {24'b0, es1_rt_value[31:24]} :
    es1_mem_addr[1:0] == 2'b01 ? {16'b0, es1_rt_value[31:16]} :
    es1_mem_addr[1:0] == 2'b10 ? { 8'b0, es1_rt_value[31:8]}  :
                                   es1_rt_value;
assign es1_swr_wen =
    es1_mem_addr[1:0] == 2'b00 ? 4'b1111 :
    es1_mem_addr[1:0] == 2'b01 ? 4'b1110 :
    es1_mem_addr[1:0] == 2'b10 ? 4'b1100 : 4'b1000;
assign es1_swr_wdata =
    es1_mem_addr[1:0] == 2'b00 ? es1_rt_value       :
    es1_mem_addr[1:0] == 2'b01 ? es1_rt_value << 8  :
    es1_mem_addr[1:0] == 2'b10 ? es1_rt_value << 16 :
                                   es1_rt_value << 24;
assign es1_store_wen =
    !es1_mem_we      ? 4'b0000 :
    es1_store_byte   ? es1_sb_wen  :
    es1_store_half   ? es1_sh_wen  :
    es1_store_left   ? es1_swl_wen :
    es1_store_right  ? es1_swr_wen : 4'b1111;
assign es1_store_wdata =
    es1_store_byte  ? {4{es1_rt_value[7:0]}}  :
    es1_store_half  ? {2{es1_rt_value[15:0]}} :
    es1_store_left  ? es1_swl_wdata           :
    es1_store_right ? es1_swr_wdata           :
                      es1_rt_value;

assign es0_memory = es0_memory_pending;
assign es1_memory = es1_memory_pending;
assign data_sram_en = es0_memory || es1_memory;
assign data_sram_wen =
    fusion_fast_store_phase   ? 4'b1111 :
    fusion_load_phase         ? 4'b0000 :
    fusion_store_phase        ? 4'b1111 :
    es1_memory                ? es1_store_wen :
    !(es_valid && es_mem_we)  ? 4'b0000 :
    es_store_byte            ? sb_wen  :
    es_store_half            ? sh_wen  :
    es_store_left            ? swl_wen :
    es_store_right           ? swr_wen :
                               4'b1111;

assign data_sram_addr  = fusion_fast_store_phase
                                           ? es1_mem_addr :
                         fusion_load_phase  ? es_mem_addr  :
                         fusion_store_phase ? es1_mem_addr :
                         es1_memory         ? es1_mem_addr :
                                              es_mem_addr;
assign data_sram_wdata =
    fusion_fast_store_phase ? data_sram_fusion_fast_rdata :
    fusion_store_phase ? data_sram_rdata     :
    es1_memory     ? es1_store_wdata         :
    es_store_byte  ? {4{es_rt_value[7:0]}}  :
    es_store_half  ? {2{es_rt_value[15:0]}} :
    es_store_left  ? swl_wdata              :
    es_store_right ? swr_wdata              :
                     es_rt_value;

// Prove that a store remains in the ExtRAM 4 MiB region without putting the
// full effective-address adder on the posted-completion path.  Positive
// immediates are safe outside the top 64 KiB and negative immediates outside
// the bottom 64 KiB.  Boundary cases use the ordinary SRAM handshake.
wire es0_ext_store_fast;
wire es0_base_load_fast;
wire es1_base_load_fast;
wire [31:0] es_forward_result;
assign es0_ext_store_fast =
    es0_memory && es_mem_we &&
    (es_rs_value[31:22] == 10'h201) &&
    (es_imm[15] ? (es_rs_value[21:16] != 6'h00)
                : (es_rs_value[21:16] != 6'h3f));
assign es1_ext_store_fast =
    es1_memory && es1_mem_we &&
    (es1_rs_value[31:22] == 10'h201) &&
    (es1_imm[15] ? (es1_rs_value[21:16] != 6'h00)
                 : (es1_rs_value[21:16] != 6'h3f));
assign data_sram_ext_store_fast =
    fusion_fast_store_phase ? es1_ext_store_fast :
    fusion_load_phase  ? 1'b0               :
    fusion_store_phase ? es1_ext_store_fast :
    es1_memory         ? es1_ext_store_fast :
                         es0_ext_store_fast;

// Prove ordinary BaseRAM loads from the registered base operand as well. This
// lets the SoC launch a proven BaseRAM read without putting the full AGU
// carry chain and 32-bit address decoder on the SRAM-controller enable path.
// Loads close enough to either 4 MiB boundary fall back to the registered
// arbiter path, so signed immediate carry/borrow can never misroute a request.
assign es0_base_load_fast =
    es0_memory && !es_mem_we &&
    (es_rs_value[31:22] == 10'h200) &&
    (es_imm[15] ? (es_rs_value[21:16] != 6'h00)
                : (es_rs_value[21:16] != 6'h3f));
assign es1_base_load_fast =
    es1_memory && !es1_mem_we &&
    (es1_rs_value[31:22] == 10'h200) &&
    (es1_imm[15] ? (es1_rs_value[21:16] != 6'h00)
                 : (es1_rs_value[21:16] != 6'h3f));
assign data_sram_base_load_fast =
    fusion_fast_store_phase ? 1'b0          :
    fusion_load_phase  ? es0_base_load_fast :
    fusion_store_phase ? 1'b0               :
    es1_memory         ? es1_base_load_fast :
                         es0_base_load_fast;

// A GPR-writing MUL is deliberately advertised as load-like so dependent ID
// instructions wait for MEM. Build the ordinary EX forwarding value without
// referencing es_final_result, whose MUL arm otherwise leaves a physically
// false DSP -> ID -> EX path in the synthesized netlist.
assign es_forward_result = es_res_from_hi ? hi :
                           es_res_from_lo ? lo :
                           (es_load_op || es_mem_we)
                                           ? es_mem_addr :
                                             es_alu_result;
assign es_to_ds_bus = {
    es_valid && (es_load_op || es_inst_mul),
    es_valid && es_gr_we,
    es_dest,
    es_inst_mul ? 32'b0 : es_forward_result
};
assign es_to_ds_bus1 = {
    es_valid1 && es1_load_op,
    es_valid1 && es1_gr_we,
    es1_dest,
    es1_final_result
};
always @(posedge clk) begin
    if (reset) begin
        hi <= 32'b0;
        lo <= 32'b0;
    end
    else if (es_fire && es_is_div) begin
        hi <= div_remainder;
        lo <= div_quotient;
    end
    else if (es_fire && es_is_mult_hilo) begin
        hi <= mul_result[63:32];
        lo <= mul_result[31:0];
    end
    else if (es_fire && es_res_to_hi) begin
        hi <= es_rs_value;
    end
    else if (es_fire && es_res_to_lo) begin
        lo <= es_rs_value;
    end
end
endmodule
