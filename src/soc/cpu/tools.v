module decoder_5_32(
    input  [ 4:0] in,
    output [31:0] out
);

genvar i;
generate for (i=0; i<32; i=i+1) begin : gen_for_dec_5_32
    assign out[i] = (in == i);
end endgenerate

endmodule


// Decode one instruction into the control signals used by ID_stage.
// Keeping this logic in a separate combinational module makes it possible to
// instantiate a second decoder later without duplicating the whole ID stage.
module instruction_decoder(
    input  [31:0] inst,

    output [11:0] alu_op,
    output [ 4:0] mdu_op,
    output        load_op,
    output        load_byte,
    output        load_half,
    output        load_unsigned,
    output        load_left,
    output        load_right,
    output        store_byte,
    output        store_half,
    output        store_left,
    output        store_right,
    output        src1_is_sa,
    output        src1_is_pc,
    output        src2_is_imm,
    output        src2_is_8,
    output        src2_is_zext,
    output        res_from_hi,
    output        res_from_lo,
    output        res_to_hi,
    output        res_to_lo,
    output        gr_we,
    output        mem_we,
    output [ 4:0] dest,
    output [15:0] imm,
    output [ 4:0] rs,
    output [ 4:0] rt,
    output [25:0] jidx,
    output        rs_used,
    output        rt_used,
    output        simple_alu,
    output        is_control,
    output        is_memory,
    output        is_mdu_or_hilo,

    output        inst_beq,
    output        inst_bne,
    output        inst_bgez,
    output        inst_bgtz,
    output        inst_blez,
    output        inst_bltz,
    output        inst_bltzal,
    output        inst_bgezal,
    output        inst_jal,
    output        inst_jr,
    output        inst_j,
    output        inst_jalr
);

wire [ 5:0] op;
wire [ 4:0] rd;
wire [ 4:0] sa;
wire [ 5:0] func;

assign op   = inst[31:26];
assign rs   = inst[25:21];
assign rt   = inst[20:16];
assign rd   = inst[15:11];
assign sa   = inst[10: 6];
assign func = inst[ 5: 0];
assign imm  = inst[15: 0];
assign jidx = inst[25: 0];

wire [63:0] op_d;
wire [31:0] rs_d;
wire [31:0] rt_d;
wire [31:0] rd_d;
wire [31:0] sa_d;
wire [63:0] func_d;

decoder_6_64 u_dec0(.in(op  ), .out(op_d  ));
decoder_6_64 u_dec1(.in(func), .out(func_d));
decoder_5_32 u_dec2(.in(rs  ), .out(rs_d  ));
decoder_5_32 u_dec3(.in(rt  ), .out(rt_d  ));
decoder_5_32 u_dec4(.in(rd  ), .out(rd_d  ));
decoder_5_32 u_dec5(.in(sa  ), .out(sa_d  ));

wire inst_addu;
wire inst_subu;
wire inst_slt;
wire inst_sltu;
wire inst_slti;
wire inst_sltiu;
wire inst_and;
wire inst_andi;
wire inst_or;
wire inst_ori;
wire inst_xor;
wire inst_xori;
wire inst_nor;
wire inst_sll;
wire inst_sllv;
wire inst_srl;
wire inst_srlv;
wire inst_sra;
wire inst_srav;
wire inst_addiu;
wire inst_add;
wire inst_addi;
wire inst_sub;
wire inst_lui;
wire inst_lb;
wire inst_lh;
wire inst_lw;
wire inst_lwl;
wire inst_lwr;
wire inst_lbu;
wire inst_lhu;
wire inst_sw;
wire inst_sb;
wire inst_sh;
wire inst_swl;
wire inst_swr;
wire inst_mul;
wire inst_mult;
wire inst_multu;
wire inst_div;
wire inst_divu;
wire inst_mfhi;
wire inst_mflo;
wire inst_mthi;
wire inst_mtlo;

wire dst_is_r31;
wire dst_is_rt;

assign inst_addu   = op_d[6'h00] & func_d[6'h21] & sa_d[5'h00];
assign inst_subu   = op_d[6'h00] & func_d[6'h23] & sa_d[5'h00];
assign inst_slt    = op_d[6'h00] & func_d[6'h2a] & sa_d[5'h00];
assign inst_sltu   = op_d[6'h00] & func_d[6'h2b] & sa_d[5'h00];
assign inst_and    = op_d[6'h00] & func_d[6'h24] & sa_d[5'h00];
assign inst_or     = op_d[6'h00] & func_d[6'h25] & sa_d[5'h00];
assign inst_xor    = op_d[6'h00] & func_d[6'h26] & sa_d[5'h00];
assign inst_nor    = op_d[6'h00] & func_d[6'h27] & sa_d[5'h00];
assign inst_sll    = op_d[6'h00] & func_d[6'h00] & rs_d[5'h00];
assign inst_srl    = op_d[6'h00] & func_d[6'h02] & rs_d[5'h00];
assign inst_sra    = op_d[6'h00] & func_d[6'h03] & rs_d[5'h00];
assign inst_addiu  = op_d[6'h09];
assign inst_add    = op_d[6'h00] & func_d[6'h20] & sa_d[5'h00];
assign inst_addi   = op_d[6'h08];
assign inst_sub    = op_d[6'h00] & func_d[6'h22] & sa_d[5'h00];
assign inst_lui    = op_d[6'h0f] & rs_d[5'h00];
assign inst_lw     = op_d[6'h23];
assign inst_lwl    = op_d[6'h22];
assign inst_lwr    = op_d[6'h26];
assign inst_lb     = op_d[6'h20];
assign inst_lh     = op_d[6'h21];
assign inst_lbu    = op_d[6'h24];
assign inst_lhu    = op_d[6'h25];
assign inst_sw     = op_d[6'h2b];
assign inst_sb     = op_d[6'h28];
assign inst_sh     = op_d[6'h29];
assign inst_swl    = op_d[6'h2a];
assign inst_swr    = op_d[6'h2e];
assign inst_beq    = op_d[6'h04];
assign inst_bne    = op_d[6'h05];
assign inst_bgez   = op_d[6'h01] & rt_d[5'h01];
assign inst_bgtz   = op_d[6'h07] & rt_d[5'h00];
assign inst_blez   = op_d[6'h06] & rt_d[5'h00];
assign inst_bltz   = op_d[6'h01] & rt_d[5'h00];
assign inst_bltzal = op_d[6'h01] & rt_d[5'h10];
assign inst_bgezal = op_d[6'h01] & rt_d[5'h11];
assign inst_jal    = op_d[6'h03];
assign inst_jr     = op_d[6'h00] & func_d[6'h08] & rt_d[5'h00] & rd_d[5'h00] & sa_d[5'h00];
assign inst_j      = op_d[6'h02];
assign inst_jalr   = op_d[6'h00] & func_d[6'h09] & rt_d[5'h00];
assign inst_slti   = op_d[6'h0a];
assign inst_sltiu  = op_d[6'h0b];
assign inst_andi   = op_d[6'h0c];
assign inst_ori    = op_d[6'h0d];
assign inst_xori   = op_d[6'h0e];
assign inst_sllv   = op_d[6'h00] & func_d[6'h04] & sa_d[5'h00];
assign inst_srlv   = op_d[6'h00] & func_d[6'h06] & sa_d[5'h00];
assign inst_srav   = op_d[6'h00] & func_d[6'h07] & sa_d[5'h00];
assign inst_mul    = op_d[6'h1c] & func_d[6'h02] & sa_d[5'h00];
assign inst_mult   = op_d[6'h00] & func_d[6'h18] & sa_d[5'h00];
assign inst_multu  = op_d[6'h00] & func_d[6'h19] & sa_d[5'h00];
assign inst_div    = op_d[6'h00] & func_d[6'h1a] & sa_d[5'h00];
assign inst_divu   = op_d[6'h00] & func_d[6'h1b] & sa_d[5'h00];
assign inst_mfhi   = op_d[6'h00] & func_d[6'h10] & rs_d[5'h00] & rt_d[5'h00] & sa_d[5'h00];
assign inst_mflo   = op_d[6'h00] & func_d[6'h12] & rs_d[5'h00] & rt_d[5'h00] & sa_d[5'h00];
assign inst_mthi   = op_d[6'h00] & func_d[6'h11] & rd_d[5'h00] & rt_d[5'h00] & sa_d[5'h00];
assign inst_mtlo   = op_d[6'h00] & func_d[6'h13] & rd_d[5'h00] & rt_d[5'h00] & sa_d[5'h00];

assign alu_op[ 0] = inst_addu | inst_addiu | inst_addi | inst_add | inst_lw | inst_sw | inst_jal | inst_bltzal | inst_bgezal | inst_jalr |
                    inst_lb   | inst_lbu   | inst_lh   | inst_lhu | inst_sb | inst_sh | inst_lwl | inst_lwr    | inst_swl    | inst_swr;
assign alu_op[ 1] = inst_subu | inst_sub;
assign alu_op[ 2] = inst_slt | inst_slti;
assign alu_op[ 3] = inst_sltu | inst_sltiu;
assign alu_op[ 4] = inst_and | inst_andi;
assign alu_op[ 5] = inst_nor;
assign alu_op[ 6] = inst_or | inst_ori;
assign alu_op[ 7] = inst_xor | inst_xori;
assign alu_op[ 8] = inst_sll | inst_sllv;
assign alu_op[ 9] = inst_srl | inst_srlv;
assign alu_op[10] = inst_sra | inst_srav;
assign alu_op[11] = inst_lui;

assign mdu_op[0] = inst_mult;
assign mdu_op[1] = inst_multu;
assign mdu_op[2] = inst_div;
assign mdu_op[3] = inst_divu;
assign mdu_op[4] = inst_mul;

assign src1_is_sa   = inst_sll | inst_srl | inst_sra;
assign src1_is_pc   = inst_jal | inst_bltzal | inst_bgezal | inst_jalr;
assign src2_is_imm  = inst_addiu | inst_addi | inst_lui | inst_lw | inst_sw | inst_slti |
                      inst_sltiu | inst_andi | inst_ori | inst_xori | inst_lb | inst_lbu |
                      inst_lh | inst_lhu | inst_sb | inst_sh | inst_lwl | inst_lwr |
                      inst_swl | inst_swr;
assign src2_is_8    = inst_jal | inst_bltzal | inst_bgezal | inst_jalr;
assign src2_is_zext = inst_andi | inst_ori | inst_xori;

assign load_op       = inst_lw | inst_lb | inst_lbu | inst_lh | inst_lhu | inst_lwl | inst_lwr;
assign load_byte     = inst_lb | inst_lbu;
assign load_half     = inst_lh | inst_lhu;
assign load_unsigned = inst_lbu | inst_lhu;
assign load_left     = inst_lwl;
assign load_right    = inst_lwr;
assign store_byte    = inst_sb;
assign store_half    = inst_sh;
assign store_left    = inst_swl;
assign store_right   = inst_swr;

assign res_from_hi = inst_mfhi;
assign res_from_lo = inst_mflo;
assign res_to_hi   = inst_mthi;
assign res_to_lo   = inst_mtlo;

assign dst_is_r31 = inst_jal | inst_bltzal | inst_bgezal;
assign dst_is_rt  = inst_addiu | inst_addi | inst_lui | inst_lw | inst_slti |
                    inst_sltiu | inst_andi | inst_ori | inst_xori | inst_lb |
                    inst_lbu | inst_lh | inst_lhu | inst_lwl | inst_lwr;

// Keep the original write-enable expression in this refactoring step so that
// moving the decoder cannot change existing CPU behaviour.
assign gr_we = ~inst_sw & ~inst_beq & ~inst_bne & ~inst_jr &
               ~inst_mult & ~inst_multu & ~inst_div & ~inst_divu &
               ~inst_mthi & ~inst_mtlo & ~inst_bgez & ~inst_bgtz &
               ~inst_blez & ~inst_bltz & ~inst_j & ~inst_sb &
               ~inst_sh & ~inst_swl & ~inst_swr;
assign mem_we = inst_sw | inst_sb | inst_sh | inst_swl | inst_swr;

assign dest = dst_is_r31 ? 5'd31 :
              dst_is_rt  ? rt    : rd;

assign rs_used = inst_addu | inst_subu | inst_slt | inst_sltu |
                 inst_and | inst_or | inst_xor | inst_nor |
                 inst_addiu | inst_add | inst_addi | inst_sub |
                 inst_lw | inst_sw | inst_beq | inst_bne | inst_jr |
                 inst_slti | inst_sltiu | inst_andi | inst_ori | inst_xori |
                 inst_sllv | inst_srlv | inst_srav | inst_mult | inst_multu |
                 inst_div | inst_divu | inst_mthi | inst_mtlo | inst_bgez |
                 inst_bgtz | inst_blez | inst_bltz | inst_bltzal |
                 inst_bgezal | inst_jalr | inst_lb | inst_lbu | inst_lh |
                 inst_lhu | inst_sb | inst_sh | inst_lwl | inst_lwr |
                 inst_swl | inst_swr | inst_mul;

assign rt_used = inst_addu | inst_subu | inst_slt | inst_sltu |
                 inst_and | inst_or | inst_xor | inst_nor |
                 inst_sll | inst_srl | inst_sra | inst_add | inst_sub |
                 inst_sw | inst_beq | inst_bne | inst_sllv | inst_srlv |
                 inst_srav | inst_mult | inst_multu | inst_div | inst_divu |
                 inst_sb | inst_sh | inst_lwl | inst_lwr | inst_swl |
                 inst_swr | inst_mul;

// Conservative first dual-issue class: only ordinary one-cycle ALU
// instructions are allowed in either slot. Memory, control transfer and
// HI/LO-related instructions will continue to issue alone in the first version.
assign simple_alu = inst_addu | inst_subu | inst_slt | inst_sltu |
                    inst_slti | inst_sltiu | inst_and | inst_andi |
                    inst_or | inst_ori | inst_xor | inst_xori | inst_nor |
                    inst_sll | inst_sllv | inst_srl | inst_srlv |
                    inst_sra | inst_srav | inst_addiu | inst_add |
                    inst_addi | inst_sub | inst_lui;

assign is_control = inst_beq | inst_bne | inst_bgez | inst_bgtz |
                    inst_blez | inst_bltz | inst_bltzal | inst_bgezal |
                    inst_jal | inst_jr | inst_j | inst_jalr;

assign is_memory = load_op | mem_we;

assign is_mdu_or_hilo = (|mdu_op) | inst_mfhi | inst_mflo |
                        inst_mthi | inst_mtlo;

endmodule


module decoder_6_64(
    input  [ 5:0] in,
    output [63:0] out
);

genvar i;
generate for (i=0; i<64; i=i+1) begin : gen_for_dec_6_64
    assign out[i] = (in == i);
end endgenerate

endmodule

