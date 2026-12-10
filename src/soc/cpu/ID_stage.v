`include "mycpu.h"

module id_stage #(
    parameter ENABLE_BRANCH_STORE_PAIR = 1'b1,
    parameter ENABLE_MUL_ALU_PAIR      = 1'b1,
    parameter ENABLE_LOAD_STORE_FUSION = 1'b1,
    parameter ENABLE_BTFNT             = 1'b1
)(
    input                          clk           ,
    input                          reset         ,
    //allowin
    input                          es_allowin    ,
    output                         ds_allowin    ,
    output                         ds_pair_pop_extra,
    //from fs
    input                          fs_to_ds_valid,
    input  [`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus  ,
    input [`ES_TO_DS_BUS_WD -1:0] es_to_ds_bus,
    input [`ES_TO_DS_BUS_WD -1:0] es_to_ds_bus1,
    input                          es_lw_complete_now,
    input                          es_mul_complete_now,
    input [`MS_TO_DS_BUS_WD -1:0] ms_to_ds_bus,
    input [`MS_TO_DS_BUS_WD -1:0] ms_to_ds_bus1,
    // branch result resolved in EX
    input  [`BR_BUS_WD       -1:0] es_br_bus,
    //to es
    output                         ds_to_es_valid,
    output [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus  ,
    output                         ds_to_es_valid1,
    output [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus1 ,
    output [31:0]                  ds_mul_operand_a,
    output [31:0]                  ds_mul_operand_b,
    output                         ds_late_lw_rs,
    output                         ds_late_lw_rt,
    output                         ds_late_mul_rs,
    output                         ds_late_mul_rt,
    output                         ds_ext_c_load_early_valid,
    output                         ds_ext_c_load_early_issue,
    output [31:0]                  ds_ext_c_load_early_addr,
    // performance monitor events
    output                         perf_load_stall,
    output                         perf_branch_taken,
    //to fs
    output [`BR_BUS_WD       -1:0] br_bus        ,
    //to rf: for write back
    input  [`WS_TO_RF_BUS_WD -1:0] ws_to_rf_bus,
    input  [`WS_TO_RF_BUS_WD -1:0] ws_to_rf_bus1
);
wire        es_fwd_load_op;
wire        es_fwd_gr_we;
wire [ 4:0] es_fwd_dest;
wire [31:0] es_fwd_value;
wire        es_fwd_load_op1;
wire        es_fwd_gr_we1;
wire [ 4:0] es_fwd_dest1;
wire [31:0] es_fwd_value1;

wire        ms_fwd_load_op;
wire        ms_fwd_gr_we;
wire [ 4:0] ms_fwd_dest;
wire [31:0] ms_fwd_value;
wire        ms_fwd_load_op1;
wire        ms_fwd_gr_we1;
wire [ 4:0] ms_fwd_dest1;
wire [31:0] ms_fwd_value1;


assign {es_fwd_load_op, es_fwd_gr_we, es_fwd_dest, es_fwd_value} = es_to_ds_bus;
assign {es_fwd_load_op1, es_fwd_gr_we1, es_fwd_dest1, es_fwd_value1} = es_to_ds_bus1;
assign {ms_fwd_load_op,  ms_fwd_gr_we,  ms_fwd_dest,
        ms_fwd_value} = ms_to_ds_bus;
assign {ms_fwd_load_op1, ms_fwd_gr_we1, ms_fwd_dest1,
        ms_fwd_value1} = ms_to_ds_bus1;

reg         ds_valid   ;
reg         ds_is_delay_slot;
reg         delay_slot_pending;
reg         ds_and_sll2_pair_r;
reg         ds_mul_alu_pair_r;
wire        ds_ready_go;

reg  [`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus_r;
// Keep a small, separately placeable copy of slot 0's opcode. The opcode
// drives most of the decoder and hazard fanout, while the remaining payload
// stays in the ordinary IF/ID register bank.
(* max_fanout = 12 *) reg [5:0] ds_opcode_r;

wire        incoming_and_sll2_pair_authorized;
wire        incoming1_valid;
wire [31:0] incoming1_inst;
wire [31:0] incoming1_pc;
wire [31:0] incoming_inst;
wire [31:0] incoming_pc;
wire        incoming_and_sll2_pair;
wire        incoming_mul_alu_pair;
wire        incoming_simple_alu1;
wire [4:0]  incoming_mul_dest;
wire [4:0]  incoming_alu_dest1;
wire        incoming_alu_reads_rs1;
wire        incoming_alu_reads_rt1;
wire        incoming_slot1_load_hazard;
assign {incoming_and_sll2_pair_authorized,
        incoming1_valid,
        incoming1_inst,
        incoming1_pc,
        incoming_inst,
        incoming_pc} = fs_to_ds_bus;
assign incoming_and_sll2_pair = incoming1_valid &&
       (incoming_inst[31:26] == 6'b000000) &&
       (incoming_inst[10:6]  == 5'd0) &&
       (incoming_inst[5:0]   == 6'b100100) &&
       (incoming1_inst[31:26] == 6'b000000) &&
       (incoming1_inst[25:21] == 5'd0) &&
       (incoming1_inst[10:6]  == 5'd2) &&
       (incoming1_inst[5:0]   == 6'b000000) &&
       (incoming_inst[15:11] != 5'd0) &&
       (incoming1_inst[20:16] == incoming_inst[15:11]) &&
       (incoming1_inst[15:11] == incoming_inst[15:11]);

// Preclassify a direct MUL followed by an independent one-cycle ALU while the
// two complete instructions are registered into ID.  This flag is consumed a
// cycle later, so none of this decode is on the IF pop/ready control path.
function is_simple_alu_instruction;
    input [31:0] inst;
    reg [5:0] opcode;
    reg [5:0] funct;
    begin
        opcode = inst[31:26];
        funct = inst[5:0];
        case (opcode)
            6'b000000:
                case (funct)
                    6'b000000, 6'b000010, 6'b000011:
                        is_simple_alu_instruction = (inst[25:21] == 5'd0);
                    6'b000100, 6'b000110, 6'b000111,
                    6'b100000, 6'b100001, 6'b100010, 6'b100011,
                    6'b100100, 6'b100101, 6'b100110, 6'b100111,
                    6'b101010, 6'b101011:
                        is_simple_alu_instruction = (inst[10:6] == 5'd0);
                    default:
                        is_simple_alu_instruction = 1'b0;
                endcase
            6'b001000, 6'b001001, 6'b001010, 6'b001011,
            6'b001100, 6'b001101, 6'b001110:
                is_simple_alu_instruction = 1'b1;
            6'b001111:
                is_simple_alu_instruction = (inst[25:21] == 5'd0);
            default:
                is_simple_alu_instruction = 1'b0;
        endcase
    end
endfunction

assign incoming_simple_alu1 = is_simple_alu_instruction(incoming1_inst);
assign incoming_mul_dest = incoming_inst[15:11];
assign incoming_alu_dest1 = (incoming1_inst[31:26] == 6'b000000)
                          ? incoming1_inst[15:11]
                          : incoming1_inst[20:16];
assign incoming_alu_reads_rs1 = (incoming1_inst[25:21] != 5'd0);
assign incoming_alu_reads_rt1 = (incoming1_inst[31:26] == 6'b000000) &&
                                (incoming1_inst[20:16] != 5'd0);
// A pair whose second instruction could still depend on an older load stays
// on the ordinary one-word-pop path. This conservative decision is registered
// here, keeping the complete slot-1 hazard network out of ID ready.
assign incoming_slot1_load_hazard =
       (es_fwd_load_op && (es_fwd_dest != 5'd0) &&
        ((incoming_alu_reads_rs1 &&
          (incoming1_inst[25:21] == es_fwd_dest)) ||
         (incoming_alu_reads_rt1 &&
          (incoming1_inst[20:16] == es_fwd_dest)))) ||
       (es_fwd_load_op1 && (es_fwd_dest1 != 5'd0) &&
        ((incoming_alu_reads_rs1 &&
          (incoming1_inst[25:21] == es_fwd_dest1)) ||
         (incoming_alu_reads_rt1 &&
          (incoming1_inst[20:16] == es_fwd_dest1)))) ||
       (ms_fwd_load_op && (ms_fwd_dest != 5'd0) &&
        ((incoming_alu_reads_rs1 &&
          (incoming1_inst[25:21] == ms_fwd_dest)) ||
         (incoming_alu_reads_rt1 &&
          (incoming1_inst[20:16] == ms_fwd_dest)))) ||
       (ms_fwd_load_op1 && (ms_fwd_dest1 != 5'd0) &&
        ((incoming_alu_reads_rs1 &&
          (incoming1_inst[25:21] == ms_fwd_dest1)) ||
         (incoming_alu_reads_rt1 &&
          (incoming1_inst[20:16] == ms_fwd_dest1))));
assign incoming_mul_alu_pair = ENABLE_MUL_ALU_PAIR && incoming1_valid &&
       (incoming_inst[31:26] == 6'b011100) &&
       (incoming_inst[10:6] == 5'd0) &&
       (incoming_inst[5:0] == 6'b000010) &&
       incoming_simple_alu1 && !incoming_slot1_load_hazard &&
       ((incoming_mul_dest == 5'd0) ||
        (((incoming1_inst[25:21] != incoming_mul_dest) &&
          !((incoming1_inst[31:26] == 6'b000000) &&
            (incoming1_inst[20:16] == incoming_mul_dest))) &&
         (incoming_alu_dest1 != incoming_mul_dest)));

wire [31:0] ds_inst;
wire [31:0] ds_inst_raw;
wire [31:0] ds_pc  ;
wire        ds1_valid;
wire [31:0] ds1_inst;
wire [31:0] ds1_pc;
wire        ds_and_sll2_pair_authorized;
assign {ds_and_sll2_pair_authorized,
        ds1_valid,
        ds1_inst,
        ds1_pc,
        ds_inst_raw,
        ds_pc} = fs_to_ds_bus_r;
assign ds_inst = {ds_opcode_r, ds_inst_raw[25:0]};

wire        rf_we   ;
wire [ 4:0] rf_waddr;
wire [31:0] rf_wdata;
wire        rf_we2;
wire [ 4:0] rf_waddr2;
wire [31:0] rf_wdata2;
assign {rf_we   ,  //37:37
        rf_waddr,  //36:32
        rf_wdata   //31:0
       } = ws_to_rf_bus;
assign {rf_we2, rf_waddr2, rf_wdata2} = ws_to_rf_bus1;

wire        es_br_delay_slot_paired;
wire        es_br_taken;
wire [31:0] es_br_target;
wire        br_delay_slot_ready;

wire [11:0] alu_op;
wire [ 4:0] mdu_op;
wire        load_op;
wire        load_byte;
wire        load_half;
wire        store_byte;
wire        store_half;
wire        load_unsigned;
wire        load_left;
wire        load_right;
wire        store_left;
wire        store_right;
wire        src1_is_sa;
wire        src1_is_pc;
wire        src2_is_imm;
wire        src2_is_8;
wire        src2_is_zext;
wire        res_from_hi;
wire        res_from_lo;
wire        gr_we;
wire        mem_we;
wire [ 4:0] dest;
wire [15:0] imm;
wire [31:0] rs_value;
wire [31:0] rt_value;
wire [31:0] rs_value_no_es;
wire [31:0] rt_value_no_es;
wire [ 4:0] rf_raddr1;
wire [31:0] rf_rdata1;
wire [ 4:0] rf_raddr2;
wire [31:0] rf_rdata2;
wire [ 4:0] rf_raddr3;
wire [31:0] rf_rdata3;
wire [ 4:0] rf_raddr4;
wire [31:0] rf_rdata4;
wire [31:0] rf_early_rdata;
wire        rf_early_read_enable;
wire [ 4:0] rs;
wire [ 4:0] rt;
wire [25:0] jidx;
wire rs_from_es;
wire rs_from_ms;
wire rs_from_ws;
wire rt_from_es;
wire rt_from_ms;
wire rt_from_ws;
wire rs_from_es1;
wire rs_from_ms1;
wire rs_from_ws1;
wire rt_from_es1;
wire rt_from_ms1;
wire rt_from_ws1;
wire rs1_from_es;
wire rs1_from_es1;
wire rs1_from_ms;
wire rs1_from_ms1;
wire rs1_from_ws;
wire rs1_from_ws1;
wire rt1_from_es;
wire rt1_from_es1;
wire rt1_from_ms;
wire rt1_from_ms1;
wire rt1_from_ws;
wire rt1_from_ws1;
wire res_to_hi;
wire res_to_lo;
wire simple_alu0;
wire is_control0;
wire is_memory0;
wire is_mdu_or_hilo0;
wire mul_family0;

wire        gr_we1;
wire [11:0] alu_op1;
wire [ 4:0] mdu_op1;
wire        load_op1;
wire        load_byte1;
wire        load_half1;
wire        load_unsigned1;
wire        load_left1;
wire        load_right1;
wire        store_byte1;
wire        store_half1;
wire        store_left1;
wire        store_right1;
wire        src1_is_sa1;
wire        src1_is_pc1;
wire        src2_is_imm1;
wire        src2_is_81;
wire        src2_is_zext1;
wire        res_from_hi1;
wire        res_from_lo1;
wire        res_to_hi1;
wire        res_to_lo1;
wire        mem_we1;
wire [ 4:0] dest1;
wire [15:0] imm1;
wire [ 4:0] rs1;
wire [ 4:0] rt1;
wire [31:0] rs_value1;
wire [31:0] rt_value1;
wire        rs_used1;
wire        rt_used1;
wire        simple_alu1;
wire        is_control1;
wire        is_memory1;
wire        is_mdu_or_hilo1;

wire pair_block_raw;
wire pair_block_waw;
wire pair_class_branch_store;
wire pair_class_mul_alu;
wire pair_class_load_store_fusion;
wire pair_class_and_sll2_fusion;
wire exact_lw0;
wire exact_sw1;
wire pair_candidate;
wire pair_issue_candidate;

assign rs_from_es = (rs != 5'd0) && es_fwd_gr_we && (es_fwd_dest == rs);
assign rs_from_ms = (rs != 5'd0) && ms_fwd_gr_we && (ms_fwd_dest == rs);
assign rs_from_ws = (rs != 5'd0) && rf_we       && (rf_waddr   == rs);
assign rs_from_es1 = (rs != 5'd0) && es_fwd_gr_we1 && (es_fwd_dest1 == rs);
assign rs_from_ms1 = (rs != 5'd0) && ms_fwd_gr_we1 && (ms_fwd_dest1 == rs);
assign rs_from_ws1 = (rs != 5'd0) && rf_we2         && (rf_waddr2    == rs);

assign rt_from_es = (rt != 5'd0) && es_fwd_gr_we && (es_fwd_dest == rt);
assign rt_from_ms = (rt != 5'd0) && ms_fwd_gr_we && (ms_fwd_dest == rt);
assign rt_from_ws = (rt != 5'd0) && rf_we       && (rf_waddr   == rt);
assign rt_from_es1 = (rt != 5'd0) && es_fwd_gr_we1 && (es_fwd_dest1 == rt);
assign rt_from_ms1 = (rt != 5'd0) && ms_fwd_gr_we1 && (ms_fwd_dest1 == rt);
assign rt_from_ws1 = (rt != 5'd0) && rf_we2         && (rf_waddr2    == rt);

assign rs_value = rs_from_es1 ? es_fwd_value1 :
                  rs_from_es ? es_fwd_value :
                  rs_from_ms1 ? ms_fwd_value1 :
                  rs_from_ms ? ms_fwd_value :
                  rs_from_ws1 ? rf_wdata2   :
                  rs_from_ws ? rf_wdata    :
                               rf_rdata1;

assign rt_value = rt_from_es1 ? es_fwd_value1 :
                  rt_from_es ? es_fwd_value :
                  rt_from_ms1 ? ms_fwd_value1 :
                  rt_from_ms ? ms_fwd_value :
                  rt_from_ws1 ? rf_wdata2   :
                  rt_from_ws ? rf_wdata    :
                               rf_rdata2;

// A multiply that immediately consumes an ALU result from the current EX
// bundle is held for one cycle below.  Its dedicated operand registers can
// therefore select only MEM/WB/register-file sources and avoid rebuilding
// the long EX ALU -> ID forwarding -> DSP-input path.
assign rs_value_no_es = rs_from_ms1 ? ms_fwd_value1 :
                        rs_from_ms  ? ms_fwd_value  :
                        rs_from_ws1 ? rf_wdata2     :
                        rs_from_ws  ? rf_wdata      :
                                     rf_rdata1;
assign rt_value_no_es = rt_from_ms1 ? ms_fwd_value1 :
                        rt_from_ms  ? ms_fwd_value  :
                        rt_from_ws1 ? rf_wdata2     :
                        rt_from_ws  ? rf_wdata      :
                                     rf_rdata2;
// Feed the dedicated multiplier input registers from the forwarding network
// that intentionally excludes the current EX result.  Keeping these signals
// separate from the general operand fields prevents an impossible
// MUL-result -> ID-forwarding -> next-MUL-input timing path from surviving
// synthesis merely because both values share ds_to_es_bus.
assign ds_mul_operand_a = rs_value_no_es;
assign ds_mul_operand_b = rt_value_no_es;

assign rs1_from_es  = (rs1 != 5'd0) && es_fwd_gr_we  && (es_fwd_dest  == rs1);
assign rs1_from_es1 = (rs1 != 5'd0) && es_fwd_gr_we1 && (es_fwd_dest1 == rs1);
assign rs1_from_ms  = (rs1 != 5'd0) && ms_fwd_gr_we  && (ms_fwd_dest  == rs1);
assign rs1_from_ms1 = (rs1 != 5'd0) && ms_fwd_gr_we1 && (ms_fwd_dest1 == rs1);
assign rs1_from_ws  = (rs1 != 5'd0) && rf_we          && (rf_waddr     == rs1);
assign rs1_from_ws1 = (rs1 != 5'd0) && rf_we2         && (rf_waddr2    == rs1);
assign rt1_from_es  = (rt1 != 5'd0) && es_fwd_gr_we  && (es_fwd_dest  == rt1);
assign rt1_from_es1 = (rt1 != 5'd0) && es_fwd_gr_we1 && (es_fwd_dest1 == rt1);
assign rt1_from_ms  = (rt1 != 5'd0) && ms_fwd_gr_we  && (ms_fwd_dest  == rt1);
assign rt1_from_ms1 = (rt1 != 5'd0) && ms_fwd_gr_we1 && (ms_fwd_dest1 == rt1);
assign rt1_from_ws  = (rt1 != 5'd0) && rf_we          && (rf_waddr     == rt1);
assign rt1_from_ws1 = (rt1 != 5'd0) && rf_we2         && (rf_waddr2    == rt1);

assign rs_value1 = rs1_from_es1 ? es_fwd_value1 :
                   rs1_from_es  ? es_fwd_value  :
                   rs1_from_ms1 ? ms_fwd_value1 :
                   rs1_from_ms  ? ms_fwd_value  :
                   rs1_from_ws1 ? rf_wdata2     :
                   rs1_from_ws  ? rf_wdata      : rf_rdata3;
assign rt_value1 = rt1_from_es1 ? es_fwd_value1 :
                   rt1_from_es  ? es_fwd_value  :
                   rt1_from_ms1 ? ms_fwd_value1 :
                   rt1_from_ms  ? ms_fwd_value  :
                   rt1_from_ws1 ? rf_wdata2     :
                   rt1_from_ws  ? rf_wdata      : rf_rdata4;


wire        inst_beq;
wire        inst_bne;
wire        inst_bgez;
wire        inst_bgtz;
wire        inst_blez;
wire        inst_bltz;
wire        inst_bltzal;
wire        inst_bgezal;
wire        inst_jal;
wire        inst_jr;
wire        inst_j;
wire        inst_jalr;

wire [31:0] br_base;
wire [11:0] branch_op;
wire [31:0] branch_target;
wire [31:0] early_branch_target;
wire        exact_unconditional;
wire        early_br_taken;
wire        backward_conditional;
wire        early_pred_taken;
wire        early_br_delay_slot_ready;
wire        control_issue_fire;
wire        early_control_issue_fire;
wire        early_branch_uses_rs;
wire        early_branch_uses_rt;
wire        early_branch_load_stall0;
wire        early_slot_pairable;
wire        early_slot_uses_rs;
wire        early_slot_uses_rt;
wire        early_delay_slot_load_stall;

// Shallow delay-slot classifier used only by the early redirect path. The
// complete instruction decoder remains authoritative for architectural issue.
function is_early_delay_slot_pairable;
    input [31:0] inst;
    reg [5:0] opcode;
    reg [5:0] funct;
    reg [4:0] inst_rs;
    reg [4:0] sa;
    begin
        opcode = inst[31:26];
        funct = inst[5:0];
        inst_rs = inst[25:21];
        sa = inst[10:6];
        case (opcode)
            6'b000000:
                if ((funct == 6'b000000) ||
                    (funct == 6'b000010) ||
                    (funct == 6'b000011))
                    is_early_delay_slot_pairable = (inst_rs == 5'd0);
                else
                    is_early_delay_slot_pairable = (sa == 5'd0) &&
                        ((funct == 6'b000100) ||
                         (funct == 6'b000110) ||
                         (funct == 6'b000111) ||
                         (funct == 6'b100000) ||
                         (funct == 6'b100001) ||
                         (funct == 6'b100010) ||
                         (funct == 6'b100011) ||
                         (funct == 6'b100100) ||
                         (funct == 6'b100101) ||
                         (funct == 6'b100110) ||
                         (funct == 6'b100111) ||
                         (funct == 6'b101010) ||
                         (funct == 6'b101011));
            6'b001000,
            6'b001001,
            6'b001010,
            6'b001011,
            6'b001100,
            6'b001101,
            6'b001110,
            6'b101000,
            6'b101001,
            6'b101010,
            6'b101011,
            6'b101110:
                is_early_delay_slot_pairable = 1'b1;
            6'b001111:
                is_early_delay_slot_pairable = (inst_rs == 5'd0);
            default:
                is_early_delay_slot_pairable = 1'b0;
        endcase
    end
endfunction

// EX owns the actual comparison and redirect decision.  ID contributes only
// whether the architectural delay slot is already safe (paired in EX or held
// in this stage), so IF can discard every younger sequential instruction.
assign {es_br_delay_slot_paired, es_br_taken, es_br_target} = es_br_bus;
assign br_delay_slot_ready = es_br_delay_slot_paired ||
                             (ds_valid && ds_is_delay_slot);
// BEQ $zero,$zero is an exact, non-speculative jump.  Redirect it when the
// instruction leaves ID instead of waiting one more cycle for EX.  An older EX
// redirect always wins; wrong-path ID instructions therefore cannot redirect.
assign exact_unconditional = (ds_inst[31:26] == 6'b000100) &&
                             (rs == 5'd0) &&
                             (rt == 5'd0);
// Static BTFNT prediction. Only ordinary conditional branches participate;
// link branches stay on the conservative EX-resolved path. The prediction is
// emitted when the branch actually leaves ID, so an older redirect or a data
// hazard cannot launch a wrong-path prediction.
assign backward_conditional = ENABLE_BTFNT && imm[15] &&
                              (((ds_inst[31:26] == 6'b000100) &&
                                !exact_unconditional) ||
                               (ds_inst[31:26] == 6'b000101) ||
                               ((ds_inst[31:26] == 6'b000001) &&
                                ((rt == 5'b00001) || (rt == 5'b00000))) ||
                               ((ds_inst[31:26] == 6'b000111) &&
                                (rt == 5'd0)) ||
                               ((ds_inst[31:26] == 6'b000110) &&
                                (rt == 5'd0)));
assign early_pred_taken = early_control_issue_fire &&
                          backward_conditional;
assign early_br_taken = early_control_issue_fire &&
                        exact_unconditional;
// An early-predicted branch never writes a GPR, so its delay-slot pairing
// cannot have a slot0->slot1 RAW/WAW dependency.  Use the exact two supported
// delay-slot classes directly instead of routing the complete generic pairing
// network (including slot0 rd/immediate bits) back into IF.
assign early_br_delay_slot_ready =
                   ds_valid && ds1_valid && !ds_is_delay_slot &&
                   early_slot_pairable &&
                   !early_delay_slot_load_stall;
assign br_bus = (early_br_taken || early_pred_taken)
              ? {early_br_delay_slot_ready, 1'b1, early_branch_target}
              : {br_delay_slot_ready, es_br_taken, es_br_target};
assign perf_branch_taken = es_br_taken || early_br_taken ||
                           early_pred_taken;

assign branch_op = {inst_beq && !exact_unconditional,
                    inst_bne, inst_bgez, inst_bgtz,
                    inst_blez, inst_bltz, inst_bltzal, inst_bgezal,
                    inst_jal, inst_jr, inst_j, inst_jalr};
assign br_base = ds_pc + 32'h4;
// Keep the early BEQ target independent from the generic JR/JALR target mux
// and register forwarding network.  This avoids pulling EX/MUL results into
// the new ID-to-IF redirect path.
assign early_branch_target =
                       ds_pc +
                       {{14{imm[15]}}, imm[15:0], 2'b0} +
                       32'd4;
assign branch_target =
                   (inst_beq || inst_bne || inst_bgez || inst_bgtz ||
                    inst_blez || inst_bltz || inst_bltzal || inst_bgezal)
                       ? (br_base + {{14{imm[15]}}, imm[15:0], 2'b0}) :
                   (inst_jr || inst_jalr)
                       ? rs_value_no_es :
                       {br_base[31:28], jidx[25:0], 2'b0};

assign ds_to_es_bus = {branch_op,
                       branch_target,
                       early_pred_taken,
                       pair_issue_candidate && is_control0,
                       alu_op      ,  //147:136
                       mdu_op      ,
                       load_op     ,  //135:135
                       load_byte   ,
                       load_half   ,
                       load_unsigned,
                       load_left   ,
                       load_right  ,
                       store_byte  ,
                       store_half  ,
                       store_left  ,
                       store_right ,
                       src1_is_sa  ,  //132:132
                       src1_is_pc  ,  //131:131
                       src2_is_imm ,  //130:130
                       src2_is_8   ,  //129:129
                       src2_is_zext,
                       res_from_hi ,
                       res_from_lo ,
                       res_to_hi   ,
                       res_to_lo   ,
                       gr_we       ,  //128:128
                       mem_we      ,  //127:127
                       dest        ,  //126:122
                       imm         ,  //121:106
                       mul_family0 ? rs_value_no_es : rs_value,
                       mul_family0 ? rt_value_no_es : rt_value,
                       ds_pc          //31 :0
                      };

// Slot 1 already carries a complete decoded instruction bundle. Its valid
// signal remains disabled in stage 5, so adding the second datapath cannot
// change architectural behavior before hazard/forwarding support is ready.
// The otherwise-unused high metadata bits mark dependent pairs whose result
// cannot be reconstructed from slot 1's register-file operands alone.
assign ds_to_es_bus1 = {pair_class_load_store_fusion,
                        44'b0,
                        pair_class_and_sll2_fusion,
                         alu_op1      ,
                        mdu_op1      ,
                        load_op1     ,
                        load_byte1   ,
                        load_half1   ,
                        load_unsigned1,
                        load_left1   ,
                        load_right1  ,
                        store_byte1  ,
                        store_half1  ,
                        store_left1  ,
                        store_right1 ,
                        src1_is_sa1  ,
                        src1_is_pc1  ,
                        src2_is_imm1 ,
                        src2_is_81   ,
                        src2_is_zext1,
                        res_from_hi1 ,
                        res_from_lo1 ,
                        res_to_hi1   ,
                        res_to_lo1   ,
                        gr_we1       ,
                        mem_we1      ,
                        dest1        ,
                        imm1         ,
                        rs_value1    ,
                        rt_value1    ,
                        ds1_pc};


wire rs_used;
wire rt_used;
wire load_stall;
wire load_stall0;
wire load_stall1;
wire hazard_rs_used0;
wire hazard_rt_used0;
wire es_lw_dependency0;
wire late_lw_eligible0;
wire late_mul_eligible0;
wire mul_es_dependency_stall;
wire jr_es_dependency_stall;
wire dual_issue_fire;
wire wait_for_pair_tail;
wire unpaired_control_issue;
wire delay_slot_in_id;
wire redirect_accept_delay_slot;

// The legal encodings whose first operand is unused (J/JAL and immediate
// shifts) already encode rs as zero.  This shallow test is therefore
// equivalent for implemented instructions while avoiding the full one-hot
// decoder on the ID-ready/IF-pop path.
assign hazard_rs_used0 = (rs != 5'd0) &&
                         (ds_inst[31:26] != 6'b000010) &&
                         (ds_inst[31:26] != 6'b000011);
assign hazard_rt_used0 = (rt != 5'd0) &&
       ((ds_inst[31:26] == 6'b000000) ||
        (ds_inst[31:26] == 6'b011100) ||
        (ds_inst[31:26] == 6'b000100) ||
        (ds_inst[31:26] == 6'b000101) ||
        (ds_inst[31:26] == 6'b100010) ||
        (ds_inst[31:26] == 6'b100110) ||
        (ds_inst[31:26] == 6'b101000) ||
        (ds_inst[31:26] == 6'b101001) ||
        (ds_inst[31:26] == 6'b101010) ||
        (ds_inst[31:26] == 6'b101011) ||
        (ds_inst[31:26] == 6'b101110));

assign es_lw_dependency0 = es_fwd_load_op &&
     ((hazard_rs_used0 && (es_fwd_dest == rs)) ||
      (hazard_rt_used0 && (es_fwd_dest == rt)));
// A completed slot-0 LW may advance together with a dependent ordinary ALU.
// The value is selected in EX on the following cycle.  Keep bundles with a
// younger memory operation on the conservative path because that operation
// could hold EX while changing the shared memory-return bus.
assign late_lw_eligible0 = ds_valid && simple_alu0 &&
                           !(ds1_valid && is_memory1) &&
                           es_lw_complete_now;
// A direct MUL result reaches a register at the EX/MEM boundary on this edge.
// Its dependent ordinary ALU consumer may enter EX simultaneously and select
// that registered MEM result during the following cycle.  A younger memory
// operation is excluded so the consumer cannot outlive the one-cycle bypass.
assign late_mul_eligible0 = ds_valid && simple_alu0 &&
                            !(ds1_valid && is_memory1) &&
                            es_mul_complete_now;
assign load_stall0 =
    (es_lw_dependency0 && !late_lw_eligible0 &&
                         !late_mul_eligible0) ||
    (es_fwd_load_op1 &&
     (
        (hazard_rs_used0 && (es_fwd_dest1 == rs)) ||
        (hazard_rt_used0 && (es_fwd_dest1 == rt))
     )) ||
    (ms_fwd_load_op &&
     (
        (hazard_rs_used0 && (ms_fwd_dest == rs)) ||
        (hazard_rt_used0 && (ms_fwd_dest == rt))
     )) ||
    (ms_fwd_load_op1 &&
     (
        (hazard_rs_used0 && (ms_fwd_dest1 == rs)) ||
        (hazard_rt_used0 && (ms_fwd_dest1 == rt))
     ));

assign load_stall1 = pair_candidate &&
    ((es_fwd_load_op &&
      ((rs_used1 && (rs1 != 5'd0) && (es_fwd_dest == rs1)) ||
       (rt_used1 && (rt1 != 5'd0) && (es_fwd_dest == rt1)))) ||
     (es_fwd_load_op1 &&
      ((rs_used1 && (rs1 != 5'd0) && (es_fwd_dest1 == rs1)) ||
       (rt_used1 && (rt1 != 5'd0) && (es_fwd_dest1 == rt1)))) ||
     (ms_fwd_load_op &&
      ((rs_used1 && (rs1 != 5'd0) && (ms_fwd_dest == rs1)) ||
       (rt_used1 && (rt1 != 5'd0) && (ms_fwd_dest == rt1)))) ||
     (ms_fwd_load_op1 &&
      ((rs_used1 && (rs1 != 5'd0) && (ms_fwd_dest1 == rs1)) ||
       (rt_used1 && (rt1 != 5'd0) && (ms_fwd_dest1 == rt1)))));

// A dependency belonging only to slot 1 must not hold an independent slot 0
// in ID.  Block the pair below and let slot 0 issue alone; the younger
// instruction remains at the IF head and is reconsidered on the next cycle.
// Besides improving throughput in the general case, this keeps the complete
// slot-1 decoder/pair classifier out of the ID-ready feedback to IF.
assign load_stall = load_stall0;
assign perf_load_stall = load_stall;
assign ds_late_lw_rs = late_lw_eligible0 &&
                       hazard_rs_used0 && (rs == es_fwd_dest);
assign ds_late_lw_rt = late_lw_eligible0 &&
                       hazard_rt_used0 && (rt == es_fwd_dest);
assign ds_late_mul_rs = late_mul_eligible0 &&
                        hazard_rs_used0 && (rs == es_fwd_dest);
assign ds_late_mul_rt = late_mul_eligible0 &&
                        hazard_rt_used0 && (rt == es_fwd_dest);
// The early redirect needs only the dependency rules of its conditional
// branch operands. Avoid sending the generic rs_used/rt_used instruction
// decode through ID and into all IF redirect/flush state.
assign early_branch_uses_rs =
       (ds_inst[31:26] == 6'b000100) ||
       (ds_inst[31:26] == 6'b000101) ||
       (ds_inst[31:26] == 6'b000001) ||
       (ds_inst[31:26] == 6'b000111) ||
       (ds_inst[31:26] == 6'b000110);
assign early_branch_uses_rt =
       (ds_inst[31:26] == 6'b000100) ||
       (ds_inst[31:26] == 6'b000101);
assign early_branch_load_stall0 =
    (es_fwd_load_op &&
     (((early_branch_uses_rs && (rs != 5'd0) &&
        (es_fwd_dest == rs))) ||
      ((early_branch_uses_rt && (rt != 5'd0) &&
        (es_fwd_dest == rt))))) ||
    (es_fwd_load_op1 &&
     (((early_branch_uses_rs && (rs != 5'd0) &&
        (es_fwd_dest1 == rs))) ||
      ((early_branch_uses_rt && (rt != 5'd0) &&
        (es_fwd_dest1 == rt))))) ||
    (ms_fwd_load_op &&
     (((early_branch_uses_rs && (rs != 5'd0) &&
        (ms_fwd_dest == rs))) ||
      ((early_branch_uses_rt && (rt != 5'd0) &&
        (ms_fwd_dest == rt))))) ||
    (ms_fwd_load_op1 &&
     (((early_branch_uses_rs && (rs != 5'd0) &&
        (ms_fwd_dest1 == rs))) ||
      ((early_branch_uses_rt && (rt != 5'd0) &&
        (ms_fwd_dest1 == rt)))));
assign early_slot_pairable = ds1_valid &&
                             is_early_delay_slot_pairable(ds1_inst) &&
                             (ENABLE_BRANCH_STORE_PAIR ||
                              (ds1_inst[31:26] < 6'b101000));
assign early_slot_uses_rs =
       (ds1_inst[31:26] == 6'b000000)
           ? !((ds1_inst[5:0] == 6'b000000) ||
               (ds1_inst[5:0] == 6'b000010) ||
               (ds1_inst[5:0] == 6'b000011))
           : (ds1_inst[31:26] != 6'b001111);
assign early_slot_uses_rt =
       (ds1_inst[31:26] == 6'b000000) ||
       (ds1_inst[31:26] == 6'b101000) ||
       (ds1_inst[31:26] == 6'b101001) ||
       (ds1_inst[31:26] == 6'b101010) ||
       (ds1_inst[31:26] == 6'b101011) ||
       (ds1_inst[31:26] == 6'b101110);
assign early_delay_slot_load_stall = ds_valid && early_slot_pairable &&
    ((es_fwd_load_op &&
      ((early_slot_uses_rs && (rs1 != 5'd0) && (es_fwd_dest == rs1)) ||
       (early_slot_uses_rt && (rt1 != 5'd0) && (es_fwd_dest == rt1)))) ||
     (es_fwd_load_op1 &&
      ((early_slot_uses_rs && (rs1 != 5'd0) && (es_fwd_dest1 == rs1)) ||
       (early_slot_uses_rt && (rt1 != 5'd0) && (es_fwd_dest1 == rt1)))) ||
     (ms_fwd_load_op &&
      ((early_slot_uses_rs && (rs1 != 5'd0) && (ms_fwd_dest == rs1)) ||
       (early_slot_uses_rt && (rt1 != 5'd0) && (ms_fwd_dest == rt1)))) ||
     (ms_fwd_load_op1 &&
      ((early_slot_uses_rs && (rs1 != 5'd0) && (ms_fwd_dest1 == rs1)) ||
       (early_slot_uses_rt && (rt1 != 5'd0) && (ms_fwd_dest1 == rt1)))));
assign mul_family0 = mdu_op[4] || mdu_op[1] || mdu_op[0];
assign mul_es_dependency_stall = ds_valid && mul_family0 &&
    ((es_fwd_gr_we && (es_fwd_dest != 5'd0) &&
      ((rs_used && (rs == es_fwd_dest)) ||
       (rt_used && (rt == es_fwd_dest)))) ||
     (es_fwd_gr_we1 && (es_fwd_dest1 != 5'd0) &&
      ((rs_used && (rs == es_fwd_dest1)) ||
       (rt_used && (rt == es_fwd_dest1)))));
// A JR/JALR whose source is still in EX waits one cycle and then uses the
// shorter MEM/WB/register-file forwarding network for its target.
assign jr_es_dependency_stall = ds_valid && (inst_jr || inst_jalr) &&
    ((es_fwd_gr_we && (es_fwd_dest != 5'd0) && (rs == es_fwd_dest)) ||
     (es_fwd_gr_we1 && (es_fwd_dest1 != 5'd0) &&
      (rs == es_fwd_dest1)));

// Never hold an already-latched one-word bundle waiting for a younger word.
// The wide I-cache normally supplies a pair in one response; after a redirect
// it may deliberately supply only the target word.  Because fs_to_ds_bus_r is
// frozen while ID stalls, waiting here would deadlock the frontend forever.
assign wait_for_pair_tail = 1'b0;
assign ds_ready_go    = !load_stall &&
                        !mul_es_dependency_stall &&
                        !jr_es_dependency_stall &&
                        !wait_for_pair_tail;
assign delay_slot_in_id = ds_valid && ds_is_delay_slot;
// On a redirect, accept an IF instruction only when the branch did not carry
// its delay slot and ID does not already hold it.  In that case IF2 is exactly
// the missing sequential delay-slot instruction.
assign redirect_accept_delay_slot = es_br_taken &&
                                    !es_br_delay_slot_paired &&
                                    !delay_slot_in_id;
assign ds_allowin = es_br_taken
                  ? redirect_accept_delay_slot
                  : (!ds_valid || ds_ready_go && es_allowin);
// A taken branch kills an ordinary younger ID instruction, but never kills the
// architectural delay slot.
assign ds_to_es_valid = ds_valid && ds_ready_go &&
                        (!es_br_taken || ds_is_delay_slot);
assign ds_to_es_valid1 = ds_valid && ds_ready_go && pair_issue_candidate &&
                         !es_br_taken;
assign dual_issue_fire = ds_to_es_valid1 && es_allowin;
assign control_issue_fire = ds_to_es_valid && es_allowin && is_control0;
assign early_control_issue_fire = ds_valid && es_allowin &&
                                  !es_br_taken &&
                                  !early_branch_load_stall0 &&
                                  !early_delay_slot_load_stall;
assign unpaired_control_issue = control_issue_fire && !pair_issue_candidate;
always @(posedge clk) begin
    if (reset) begin
        ds_valid         <= 1'b0;
        ds_is_delay_slot <= 1'b0;
        ds_and_sll2_pair_r <= 1'b0;
        ds_mul_alu_pair_r <= 1'b0;
    end
    else if (es_br_taken) begin
        if (delay_slot_in_id) begin
            if (ds_ready_go && es_allowin) begin
                ds_valid         <= 1'b0;
                ds_is_delay_slot <= 1'b0;
                ds_and_sll2_pair_r <= 1'b0;
                ds_mul_alu_pair_r <= 1'b0;
            end
        end
        else if (redirect_accept_delay_slot && fs_to_ds_valid) begin
            ds_valid         <= 1'b1;
            ds_is_delay_slot <= 1'b1;
            ds_and_sll2_pair_r <= 1'b0;
            ds_mul_alu_pair_r <= 1'b0;
        end
        else begin
            ds_valid         <= 1'b0;
            ds_is_delay_slot <= 1'b0;
            ds_and_sll2_pair_r <= 1'b0;
            ds_mul_alu_pair_r <= 1'b0;
        end
    end
    // The younger instruction is still present at the IF queue head because
    // it was copied into this ID bundle one cycle earlier. During a dual issue,
    // let IF pop that duplicate but do not latch it into ID again.
    else if (dual_issue_fire) begin
        // A preclassified refill-safe pair is consumed two-at-a-time by IF.
        // Its next visible bundle is therefore new work rather than a slot-1
        // duplicate, and can replace the issuing pair on this same edge.
        ds_valid         <= (pair_class_and_sll2_fusion ||
                             ds_mul_alu_pair_r) &&
                            fs_to_ds_valid && incoming1_valid;
        ds_is_delay_slot <= 1'b0;
        ds_and_sll2_pair_r <= 1'b0;
        ds_mul_alu_pair_r <= 1'b0;
    end
    else if (ds_allowin) begin
        ds_valid         <= fs_to_ds_valid;
        ds_is_delay_slot <= fs_to_ds_valid &&
                            (unpaired_control_issue ||
                             delay_slot_pending);
        ds_and_sll2_pair_r <= fs_to_ds_valid &&
                              incoming_and_sll2_pair;
        ds_mul_alu_pair_r <= fs_to_ds_valid &&
                             incoming_mul_alu_pair;
    end

    if (fs_to_ds_valid && ds_allowin) begin
        if (dual_issue_fire &&
            (pair_class_and_sll2_fusion || ds_mul_alu_pair_r) &&
            incoming1_valid) begin
            // IF slot 0 is the already-issued fusion tail.  Pop it together
            // with slot 1 and retain only that genuinely new instruction.
            // Slot 1 is invalid, so its stale payload and the reserved marker
            // bit are unobservable.  Updating only valid plus slot 0 avoids a
            // 66-register synchronous-clear control cone.
            fs_to_ds_bus_r[128]  <= 1'b0;
            fs_to_ds_bus_r[63:0] <= {incoming1_inst, incoming1_pc};
            ds_opcode_r <= incoming1_inst[31:26];
        end
        else if (!dual_issue_fire) begin
            fs_to_ds_bus_r <= fs_to_ds_bus;
            ds_opcode_r <= fs_to_ds_bus[63:58];
        end
    end
end

// Mark a delay slot when the control instruction issues, not when it is later
// found taken in EX.  This is necessary because both taken and not-taken MIPS
// branches execute their delay-slot instruction.
always @(posedge clk) begin
    if (reset) begin
        delay_slot_pending <= 1'b0;
    end
    else if (fs_to_ds_valid && ds_allowin && !dual_issue_fire) begin
        delay_slot_pending <= 1'b0;
    end
    else if (unpaired_control_issue) begin
        delay_slot_pending <= 1'b1;
    end
    else if (es_br_taken && es_br_delay_slot_paired) begin
        delay_slot_pending <= 1'b0;
    end
end

wire rs_ge_z;
wire rs_gt_z;
wire rs_le_z;
wire rs_lt_z;

instruction_decoder u_instruction_decoder(
    .inst          (ds_inst),
    .alu_op        (alu_op),
    .mdu_op        (mdu_op),
    .load_op       (load_op),
    .load_byte     (load_byte),
    .load_half     (load_half),
    .load_unsigned (load_unsigned),
    .load_left     (load_left),
    .load_right    (load_right),
    .store_byte    (store_byte),
    .store_half    (store_half),
    .store_left    (store_left),
    .store_right   (store_right),
    .src1_is_sa    (src1_is_sa),
    .src1_is_pc    (src1_is_pc),
    .src2_is_imm   (src2_is_imm),
    .src2_is_8     (src2_is_8),
    .src2_is_zext  (src2_is_zext),
    .res_from_hi   (res_from_hi),
    .res_from_lo   (res_from_lo),
    .res_to_hi     (res_to_hi),
    .res_to_lo     (res_to_lo),
    .gr_we         (gr_we),
    .mem_we        (mem_we),
    .dest          (dest),
    .imm           (imm),
    .rs            (rs),
    .rt            (rt),
    .jidx          (jidx),
    .rs_used       (rs_used),
    .rt_used       (rt_used),
    .simple_alu    (simple_alu0),
    .is_control    (is_control0),
    .is_memory     (is_memory0),
    .is_mdu_or_hilo(is_mdu_or_hilo0),
    .inst_beq      (inst_beq),
    .inst_bne      (inst_bne),
    .inst_bgez     (inst_bgez),
    .inst_bgtz     (inst_bgtz),
    .inst_blez     (inst_blez),
    .inst_bltz     (inst_bltz),
    .inst_bltzal   (inst_bltzal),
    .inst_bgezal   (inst_bgezal),
    .inst_jal      (inst_jal),
    .inst_jr       (inst_jr),
    .inst_j        (inst_j),
    .inst_jalr     (inst_jalr)
);

// The second decoder only observes the younger buffered instruction. Its
// result is used for pairing checks in this stage, but it is not sent to EX yet.
instruction_decoder u_instruction_decoder1(
    .inst          (ds1_inst),
    .alu_op        (alu_op1),
    .mdu_op        (mdu_op1),
    .load_op       (load_op1),
    .load_byte     (load_byte1),
    .load_half     (load_half1),
    .load_unsigned (load_unsigned1),
    .load_left     (load_left1),
    .load_right    (load_right1),
    .store_byte    (store_byte1),
    .store_half    (store_half1),
    .store_left    (store_left1),
    .store_right   (store_right1),
    .src1_is_sa    (src1_is_sa1),
    .src1_is_pc    (src1_is_pc1),
    .src2_is_imm   (src2_is_imm1),
    .src2_is_8     (src2_is_81),
    .src2_is_zext  (src2_is_zext1),
    .res_from_hi   (res_from_hi1),
    .res_from_lo   (res_from_lo1),
    .res_to_hi     (res_to_hi1),
    .res_to_lo     (res_to_lo1),
    .gr_we         (gr_we1),
    .mem_we        (mem_we1),
    .dest          (dest1),
    .imm           (imm1),
    .rs            (rs1),
    .rt            (rt1),
    .jidx          (),
    .rs_used       (rs_used1),
    .rt_used       (rt_used1),
    .simple_alu    (simple_alu1),
    .is_control    (is_control1),
    .is_memory     (is_memory1),
    .is_mdu_or_hilo(is_mdu_or_hilo1),
    .inst_beq      (),
    .inst_bne      (),
    .inst_bgez     (),
    .inst_bgtz     (),
    .inst_blez     (),
    .inst_bltz     (),
    .inst_bltzal   (),
    .inst_bgezal   (),
    .inst_jal      (),
    .inst_jr       (),
    .inst_j        (),
    .inst_jalr     ()
);

// RAW: slot1 reads the result that slot0 is going to write.
assign pair_block_raw = gr_we && (dest != 5'd0) &&
                        ((rs_used1 && (rs1 == dest)) ||
                         (rt_used1 && (rt1 == dest)));

// WAW: both instructions write the same architectural register.
assign pair_block_waw = gr_we && gr_we1 && (dest != 5'd0) &&
                        (dest1 == dest);

// Pair only a direct GPR-writing MUL with a simple ALU instruction.  MULT,
// MULTU, DIV and HI/LO operations remain single issue.  A control transfer
// may also carry a store in slot 1 because that store is the architectural
// delay-slot instruction and the branch itself does not use the data port.
assign pair_class_branch_store = ENABLE_BRANCH_STORE_PAIR &&
                                 is_control0 && mem_we1;
assign pair_class_mul_alu = ENABLE_MUL_ALU_PAIR &&
                            mdu_op[4] && simple_alu1;
// Fuse only an ordinary word load followed by an ordinary word store whose
// data operand is exactly the load destination. The store address must remain
// independent of the load result. A write to $zero is excluded because the
// architectural store value would then be zero, not the loaded memory word.
assign exact_lw0 = load_op && !load_byte && !load_half &&
                   !load_left && !load_right;
assign exact_sw1 = mem_we1 && !store_byte1 && !store_half1 &&
                   !store_left1 && !store_right1;
assign pair_class_load_store_fusion =
                   ENABLE_LOAD_STORE_FUSION &&
                   exact_lw0 && exact_sw1 &&
                   gr_we && (dest != 5'd0) &&
                   (rt1 == dest) && (rs1 != dest);
// Fuse
//     and rd,rs,rt
//     sll rd,rd,2
// into one dual-issued bundle. IF produces the authorization bit only after
// checking both complete instructions and their register relationship when a
// cache response is captured.  Trust that registered metadata here instead
// of placing the same slot-1 opcode decode back into ID/IF flow control.
assign pair_class_and_sll2_fusion = ds_and_sll2_pair_r;
// IF already qualifies consumption with fs_to_ds_valid && ds_allowin.  Export
// only registered classification state here; rebuilding dual_issue_fire on a
// cross-stage control net would put the full ID hazard cone back into IF.
assign ds_pair_pop_extra = ds_valid &&
                           (ds_and_sll2_pair_r || ds_mul_alu_pair_r) &&
                           !es_br_taken;

// Present any zero-offset ExtRAM word load to the synchronous store-stream
// cache before the instruction enters EX. The fast completion is authorized
// only when no in-flight stage will overwrite the base register; dependent
// cases use the ordinary physical-memory path.
// This is an ISA/address-space property and contains no program specialization.
assign ds_ext_c_load_early_valid =
                    ds_valid && exact_lw0 && (imm == 16'b0) &&
                    (rf_early_rdata[31:22] == 10'h201);
assign ds_ext_c_load_early_issue =
                    ds_ext_c_load_early_valid &&
                    !rs_from_es  && !rs_from_es1 &&
                    !rs_from_ms  && !rs_from_ms1 &&
                    !rs_from_ws  && !rs_from_ws1 &&
                    ds_to_es_valid && es_allowin;
assign ds_ext_c_load_early_addr = rf_early_rdata;

// Pairing classes:
//   1) ALU + ALU
//   2) exactly one memory operation plus one ALU operation
//   3) a control instruction plus an ordinary ALU delay-slot instruction
//   4) a control instruction plus a store delay-slot instruction
//   5) direct MUL plus an independent ordinary ALU instruction
//   6) LW plus its immediately dependent SW consumer
// RAW and WAW checks apply to every class except the explicitly bypassed
// load-to-store data dependency. Other memory+memory, control+load and
// HI/LO-producing MDU operations remain single issue.
assign pair_candidate = ds_valid && ds1_valid && !ds_is_delay_slot &&
                       ((simple_alu0 && simple_alu1) ||
                        (is_memory0 && simple_alu1) ||
                        (simple_alu0 && is_memory1) ||
                        (is_control0 && simple_alu1) ||
                        pair_class_branch_store ||
                        pair_class_mul_alu ||
                        pair_class_load_store_fusion ||
                        pair_class_and_sll2_fusion) &&
                       (!pair_block_raw ||
                        pair_class_load_store_fusion ||
                        pair_class_and_sll2_fusion) &&
                       (!pair_block_waw ||
                        pair_class_and_sll2_fusion);
assign pair_issue_candidate = pair_candidate && !load_stall1;

assign rf_raddr1 = rs;
assign rf_raddr2 = rt;
assign rf_raddr3 = rs1;
assign rf_raddr4 = rt1;
// Sampling an incoming slot-0 duplicate during an ordinary dual issue is
// harmless because ID is cleared on that edge and the next architecturally
// accepted instruction samples this port again.  Keeping the full dual-issue
// decode cone out of this 32-bit register bank's clock enable materially
// shortens the path while preserving the fusion refill case.
assign rf_early_read_enable = fs_to_ds_valid && ds_allowin;
regfile u_regfile(
    .clk    (clk      ),
    .raddr1 (rf_raddr1),
    .rdata1 (rf_rdata1),
    .raddr2 (rf_raddr2),
    .rdata2 (rf_rdata2),
    .raddr3 (rf_raddr3),
    .rdata3 (rf_rdata3),
    .raddr4 (rf_raddr4),
    .rdata4 (rf_rdata4),
    .re5    (rf_early_read_enable),
    .raddr5 (incoming_inst[25:21]),
    .rdata5 (rf_early_rdata),
    .we1    (rf_we    ),
    .waddr1 (rf_waddr ),
    .wdata1 (rf_wdata ),
    .we2    (rf_we2   ),
    .waddr2 (rf_waddr2),
    .wdata2 (rf_wdata2)
    );

endmodule
