// 这份文件是 CPU 内核的“总装配图”：它本身几乎不计算指令，
// 而是把 IF → ID → EX → MEM → WB 五级流水、旁路、分支反馈、
// 指令/数据存储器接口和性能计数器连接起来。
`include "mycpu.h"

module mycpu_top #(
    // 0：只保留基础计数，节省 FPGA 资源；1：启用全部性能计数器。
    // 该参数不改变程序执行结果，只影响 perf_* 输出是否累加。
    parameter FULL_PERF_COUNTERS = 1'b0
)(
    // 全内核使用同一个同步时钟。
    input         clk,
    // 顶层提供低有效复位；各流水级模块内部使用高有效 reset，
    // 所以本文件会在下面把它转换为 reset。
    input         resetn,

    // ==================== 指令侧请求/响应接口（IF ↔ I-Cache） ====================
    // IF 请求一条指令地址；I-Cache 接收地址和返回数据可以相隔多个周期。
    // 这套握手与数据侧接口独立，因此取指和数据访存可并行进行。
    // 请求成立：inst_req_valid && inst_addr_ok
    // 响应到达：inst_data_ok
    output        inst_req_valid,
    output [31:0] inst_req_addr,
    input         inst_addr_ok,
    input         inst_data_ok,
    // 当前请求地址处的第一条指令。
    input  [31:0] inst_rdata,
    // I-Cache 命中或行填充时可额外返回同一 16-byte line 中后续 1~3 条指令；
    // IF 将这些指令一起写入自己的 8 项 FIFO，为前端缓存和双发射提供候选指令。
    input         inst_rdata1_valid,
    input  [31:0] inst_rdata1,
    input         inst_rdata2_valid,
    input  [31:0] inst_rdata2,
    input         inst_rdata3_valid,
    input  [31:0] inst_rdata3,
    input         inst_cache_miss,
    // CPU 数据写入 BaseRAM 时，顶层可能使对应 I-Cache 行失效。
    // IF 的 loop cache 也观察这对信号，避免回放已被修改的旧指令。
    input         inst_invalidate_valid,
    input  [31:0] inst_invalidate_addr,

    // ==================== 数据侧接口（EX ↔ 顶层存储系统） ====================
    // EX 中的 load/store 驱动地址、写使能和写数据。顶层根据地址选择
    // BaseRAM、ExtRAM 或 UART，并在操作完成时以 data_sram_data_ok 应答。
    output        data_sram_en,
    // 每一位为 1 表示写对应 byte lane；4'b0000 表示读请求。
    output [ 3:0] data_sram_wen,
    output [31:0] data_sram_addr,
    output [31:0] data_sram_wdata,
    // 下面三个信号是“已证明安全的快速路径”提示，不是额外的访存指令：
    // 它们只使顶层能更早接受仍由 CPU load/store 发出的请求。
    // ExtRAM full-word store 可进入一项写缓冲后提前结束。
    output        data_sram_ext_store_fast,
    // BaseRAM 普通 load 可走顺序读缓冲的快速查询路径。
    output        data_sram_base_load_fast,
    // ID 预先暴露零偏移 ExtRAM word load 的地址，以便顶层同步读缓存
    // 在该 load 真正进入 EX 前完成查找。early_issue 仍要求这条 load 已获发射许可。
    output        data_sram_ext_c_load_early_valid,
    output        data_sram_ext_c_load_early_issue,
    output [31:0] data_sram_ext_c_load_early_addr,
    // 顶层告知 EX：ExtRAM 写缓冲是否有空位；若无，store 必须留在 EX 等待。
    input         data_sram_ext_store_ready,
    // `lw → sw` 融合时，BaseRAM 顺序读缓冲可能已经拥有 load 数据；
    // 这对信号把该数据作为随后的 store 写数据来源。
    input         data_sram_fusion_fast_valid,
    input  [31:0] data_sram_fusion_fast_rdata,
    // 已完成的 load/MMIO read 返回数据，以及该数据在本周期是否有效。
    input  [31:0] data_sram_rdata,
    input         data_sram_data_ok,

    // ==================== 提交跟踪与性能统计输出 ====================
    // debug_wb_* 是 slot 0 的体系结构提交信息；评测/仿真可据此逐条比对参考模型。
    output [31:0] debug_wb_pc,
    output [ 3:0] debug_wb_rf_wen,
    output [ 4:0] debug_wb_rf_wnum,
    output [31:0] debug_wb_rf_wdata,
    // slot 1 的提交信息。单发射时 wb1 的写使能为 0。
    output [31:0] debug_wb1_pc,
    output [ 3:0] debug_wb1_rf_wen,
    output [ 4:0] debug_wb1_rf_wnum,
    output [31:0] debug_wb1_rf_wdata,
    output [63:0] perf_cycle_count,
    output [63:0] perf_retired_inst_count,
    output [63:0] perf_single_issue_count,
    output [63:0] perf_dual_issue_count,
    output [63:0] perf_frontend_starve_count,
    output [63:0] perf_load_stall_count,
    output [63:0] perf_divide_busy_count,
    output [63:0] perf_branch_taken_count,
    output [63:0] perf_icache_access_count,
    output [63:0] perf_icache_miss_count
);

// 外部 resetn 为低有效；流水级模块采用高有效 reset。
// 这里故意先寄存一拍再分发：所有级在同一个时钟沿看到一致的复位状态。
reg reset;
always @(posedge clk) reset <= ~resetn;

// ==================== 反压（back-pressure）控制线 ====================
// allowin 从后级向前级传播：本级有空间且本级工作完成时，才允许上级送入新 bundle。
// ID 例外地还要处理分支重定向和延迟槽，因此它的 ds_allowin 会反馈给 IF。
wire ds_allowin;
// ID 决定当前 bundle 是特殊融合/双发射并需要 IF 额外弹出一条时置 1。
wire ds_pair_pop_extra;
wire es_allowin;
wire ms_allowin;
wire ws_allowin;

// ==================== 向前推进的有效位 ====================
// valid=1 表示对应总线中的比特是一条真正的指令；valid=0 则是流水气泡。
// 后缀 1 代表第二发射槽 slot 1。
wire fs_to_ds_valid;
wire ds_to_es_valid;
wire ds_to_es_valid1;
wire es_to_ms_valid;
wire es_to_ms_valid1;
wire ms_to_ws_valid;
wire ms_to_ws_valid1;

// ==================== 向前推进的宽总线 ====================
// 总线宽度和字段布局在 mycpu.h 中统一定义。顶层不拆字段，
// 每个 stage 在接收端才拆开自己所需的字段。
wire [`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus;
wire [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus;
wire [`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus1;
// MUL 的输入单独走窄总线：它刻意排除了当前 EX 的旁路结果，
// 避免形成“EX ALU → ID → 下一条 MUL DSP 输入”的过长组合路径。
wire [31:0] ds_mul_operand_a;
wire [31:0] ds_mul_operand_b;
// 当前周期刚完成的 LW/MUL 可让一个依赖的简单 ALU 指令提前进入 EX；
// 这四个标记说明 EX 下周期应从 late bypass 而非常规寄存器操作数取值。
wire ds_late_lw_rs;
wire ds_late_lw_rt;
wire ds_late_mul_rs;
wire ds_late_mul_rt;
wire [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus;
wire [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus1;
wire [`MS_TO_WS_BUS_WD -1:0] ms_to_ws_bus;
wire [`MS_TO_WS_BUS_WD -1:0] ms_to_ws_bus1;
wire [`WS_TO_RF_BUS_WD -1:0] ws_to_rf_bus;
wire [`WS_TO_RF_BUS_WD -1:0] ws_to_rf_bus1;
// br_bus：ID 的早跳转/BTFNT 预测结果送 IF；
// es_br_bus：EX 的真实判断与预测纠正送回 ID，再由 ID 统一交给 IF。
wire [`BR_BUS_WD       -1:0] br_bus;
wire [`BR_BUS_WD       -1:0] es_br_bus;
// EX/MEM 到 ID 的结果旁路总线。除 load-like 结果外，EX 结果可直接给 ID；
// load 与 MUL 用 pending 位要求 ID 采取停顿或 late bypass。
wire [`ES_TO_DS_BUS_WD -1:0] es_to_ds_bus;
wire [`ES_TO_DS_BUS_WD -1:0] es_to_ds_bus1;
wire es_lw_complete_now;
wire es_mul_complete_now;
// MEM 到 ID 的旁路总线。到 MEM 时 load 数据已有效，因此可作为正常旁路源。
wire [`MS_TO_DS_BUS_WD -1:0] ms_to_ds_bus;
wire [`MS_TO_DS_BUS_WD -1:0] ms_to_ds_bus1;
// 直接写 GPR 的 MUL 结果在 MEM 寄存器中保留；EX 的 late MUL 消费者由此读取。
wire [31:0] ms_mul_bypass_value;

// ==================== 性能事件（均为单周期脉冲） ====================
wire perf_load_stall;
wire perf_divide_busy;
wire perf_branch_taken;
wire perf_retire0;
wire perf_retire1;
wire perf_issue0;
wire perf_issue1;
wire perf_frontend_starve;
wire perf_icache_access;

// “发射”定义为 ID 有有效指令且 EX 在本周期能够接收。
// slot 1 有效则本拍是双发射；只有 slot 0 有效则是单发射。
assign perf_issue0 = ds_to_es_valid && es_allowin;
assign perf_issue1 = ds_to_es_valid1 && es_allowin;
// 后端/ID 本可接收新指令，却没有任何 IF 指令可交付，称为前端饥饿。
assign perf_frontend_starve = ds_allowin && !fs_to_ds_valid;
// I-Cache 实际接收了一次 IF 地址请求，计为一次访问；
// miss 信号由顶层 I-Cache 另行提供给计数器。
assign perf_icache_access = inst_req_valid && inst_addr_ok;

// ==================== IF：取指与前端缓冲 ====================
// IF 是唯一接触指令接口的流水级。它向 ID 交付 FIFO 队头的一条/两条候选指令，
// 并接受 ID 发来的跳转、预测和“额外弹出 slot 1”控制。
if_stage if_stage(
    .clk            (clk),
    .reset          (reset),
    .ds_allowin     (ds_allowin),
    .ds_pair_pop_extra(ds_pair_pop_extra),
    .br_bus         (br_bus),
    .fs_to_ds_valid (fs_to_ds_valid),
    .fs_to_ds_bus   (fs_to_ds_bus),
    .inst_req_valid (inst_req_valid),
    .inst_req_addr  (inst_req_addr),
    .inst_addr_ok   (inst_addr_ok),
    .inst_data_ok   (inst_data_ok),
    .inst_rdata     (inst_rdata),
    .inst_rdata1_valid(inst_rdata1_valid),
    .inst_rdata1    (inst_rdata1),
    .inst_rdata2_valid(inst_rdata2_valid),
    .inst_rdata2    (inst_rdata2),
    .inst_rdata3_valid(inst_rdata3_valid),
    .inst_rdata3    (inst_rdata3),
    .inst_invalidate_valid(inst_invalidate_valid),
    .inst_invalidate_addr(inst_invalidate_addr)
);

// ==================== ID：译码、旁路、冒险与发射 ====================
// ID 接收 IF 的两条候选指令，读取 regfile（实例在 ID 内），从 EX/MEM/WB 旁路
// 选择最新操作数，并决定：停顿、单发射，还是将两条指令同时送到 EX。
id_stage id_stage(
    .clk             (clk),
    .reset           (reset),
    .es_allowin      (es_allowin),
    .ds_allowin      (ds_allowin),
    .ds_pair_pop_extra(ds_pair_pop_extra),
    .fs_to_ds_valid  (fs_to_ds_valid),
    .fs_to_ds_bus    (fs_to_ds_bus),
    .ds_to_es_valid  (ds_to_es_valid),
    .ds_to_es_bus    (ds_to_es_bus),
    .ds_to_es_valid1 (ds_to_es_valid1),
    .ds_to_es_bus1   (ds_to_es_bus1),
    // MUL 专用操作数和 load/MUL late bypass 标记。
    .ds_mul_operand_a(ds_mul_operand_a),
    .ds_mul_operand_b(ds_mul_operand_b),
    .ds_late_lw_rs   (ds_late_lw_rs),
    .ds_late_lw_rt   (ds_late_lw_rt),
    .ds_late_mul_rs  (ds_late_mul_rs),
    .ds_late_mul_rt  (ds_late_mul_rt),
    // 提前把满足条件的 ExtRAM load 送到顶层读缓存查询；这不绕过 EX 发射。
    .ds_ext_c_load_early_valid(data_sram_ext_c_load_early_valid),
    .ds_ext_c_load_early_issue(data_sram_ext_c_load_early_issue),
    .ds_ext_c_load_early_addr(data_sram_ext_c_load_early_addr),
    .perf_load_stall (perf_load_stall),
    .perf_branch_taken(perf_branch_taken),
    // ID 产生早跳转或静态预测；若 EX 发来纠正，ID 负责让旧预测失效。
    .br_bus          (br_bus),
    // EX 与 MEM 的前递结果，以及“本拍刚完成 load/MUL”的特殊时机信息。
    .es_to_ds_bus    (es_to_ds_bus),
    .es_to_ds_bus1   (es_to_ds_bus1),
    .es_lw_complete_now(es_lw_complete_now),
    .es_mul_complete_now(es_mul_complete_now),
    .ms_to_ds_bus    (ms_to_ds_bus),
    .ms_to_ds_bus1   (ms_to_ds_bus1),
    .es_br_bus       (es_br_bus),
    // WB 写回信息既会写入 regfile，也用于同周期写回到 ID 的旁路。
    .ws_to_rf_bus    (ws_to_rf_bus),
    .ws_to_rf_bus1   (ws_to_rf_bus1)
);

// ==================== EX：执行、分支裁决、发起数据访问 ====================
// EX 接收最多两条已译码指令。两个 slot 各有 ALU 通路，但共享一个数据存储器端口；
// 因而普通双发射最多一条访存。EX 也会等待多周期 load/store、乘法或除法完成。
exe_stage exe_stage(
    .clk             (clk),
    .reset           (reset),
    .ms_allowin      (ms_allowin),
    .es_allowin      (es_allowin),
    .ds_to_es_valid  (ds_to_es_valid),
    .ds_to_es_bus    (ds_to_es_bus),
    .ds_to_es_valid1 (ds_to_es_valid1),
    .ds_to_es_bus1   (ds_to_es_bus1),
    .ds_mul_operand_a(ds_mul_operand_a),
    .ds_mul_operand_b(ds_mul_operand_b),
    .ds_late_lw_rs   (ds_late_lw_rs),
    .ds_late_lw_rt   (ds_late_lw_rt),
    .ds_late_mul_rs  (ds_late_mul_rs),
    .ds_late_mul_rt  (ds_late_mul_rt),
    // MEM 中已经寄存的直接 MUL 结果，供一个紧随其后的简单 ALU 使用。
    .ms_mul_bypass_value(ms_mul_bypass_value),
    .es_to_ms_valid  (es_to_ms_valid),
    .es_to_ms_bus    (es_to_ms_bus),
    .es_to_ms_valid1 (es_to_ms_valid1),
    .es_to_ms_bus1   (es_to_ms_bus1),
    // 送回 ID 的 EX 旁路和“是否已完成”的提示。
    .es_to_ds_bus    (es_to_ds_bus),
    .es_to_ds_bus1   (es_to_ds_bus1),
    .es_lw_complete_now(es_lw_complete_now),
    .es_mul_complete_now(es_mul_complete_now),
    .perf_divide_busy(perf_divide_busy),
    // 真实分支条件与 ID 预测不同时，EX 在这里发出纠正事件。
    .es_br_bus       (es_br_bus),
    // 以下是唯一的 CPU 数据请求出口；顶层仅负责执行/加速这一请求。
    .data_sram_en    (data_sram_en),
    .data_sram_wen   (data_sram_wen),
    .data_sram_addr  (data_sram_addr),
    .data_sram_wdata (data_sram_wdata),
    .data_sram_ext_store_fast(data_sram_ext_store_fast),
    .data_sram_base_load_fast(data_sram_base_load_fast),
    .data_sram_ext_store_ready(data_sram_ext_store_ready),
    .data_sram_fusion_fast_valid(data_sram_fusion_fast_valid),
    .data_sram_fusion_fast_rdata(data_sram_fusion_fast_rdata),
    .data_sram_rdata (data_sram_rdata),
    .data_sram_data_ok(data_sram_data_ok)
);

// ==================== MEM：格式化 load 结果 ====================
// EX 已在 data_ok 前停住，所以 MEM 不再发请求或等待，只按 load 类型处理
// byte/half 的扩展、LWL/LWR 合并，并把结果同时送 WB 和 ID 的旁路。
mem_stage mem_stage(
    .clk             (clk),
    .reset           (reset),
    .ws_allowin      (ws_allowin),
    .ms_allowin      (ms_allowin),
    .es_to_ms_valid  (es_to_ms_valid),
    .es_to_ms_bus    (es_to_ms_bus),
    .es_to_ms_valid1 (es_to_ms_valid1),
    .es_to_ms_bus1   (es_to_ms_bus1),
    .ms_to_ws_valid  (ms_to_ws_valid),
    .ms_to_ws_bus    (ms_to_ws_bus),
    .ms_to_ws_valid1 (ms_to_ws_valid1),
    .ms_to_ws_bus1   (ms_to_ws_bus1),
    .ms_to_ds_bus    (ms_to_ds_bus),
    .ms_to_ds_bus1   (ms_to_ds_bus1),
    .ms_mul_bypass_value(ms_mul_bypass_value),
    .data_sram_rdata (data_sram_rdata)
);

// ==================== WB：体系结构提交点 ====================
// WB 将 slot 0/slot 1 的最终结果写回 ID 内部的 regfile，并输出调试提交记录。
// 对外可见的寄存器状态只在此处发生改变。
wb_stage wb_stage(
    .clk              (clk),
    .reset            (reset),
    .ws_allowin       (ws_allowin),
    .ms_to_ws_valid   (ms_to_ws_valid),
    .ms_to_ws_bus     (ms_to_ws_bus),
    .ms_to_ws_valid1  (ms_to_ws_valid1),
    .ms_to_ws_bus1    (ms_to_ws_bus1),
    .ws_to_rf_bus     (ws_to_rf_bus),
    .ws_to_rf_bus1    (ws_to_rf_bus1),
    .debug_wb_pc      (debug_wb_pc),
    .debug_wb_rf_wen  (debug_wb_rf_wen),
    .debug_wb_rf_wnum (debug_wb_rf_wnum),
    .debug_wb_rf_wdata(debug_wb_rf_wdata),
    .debug_wb1_pc      (debug_wb1_pc),
    .debug_wb1_rf_wen  (debug_wb1_rf_wen),
    .debug_wb1_rf_wnum (debug_wb1_rf_wnum),
    .debug_wb1_rf_wdata(debug_wb1_rf_wdata),
    .perf_retire0      (perf_retire0),
    .perf_retire1      (perf_retire1)
);

// ==================== 性能计数器：只观察，不参与控制 ====================
// 所有输入事件来自前面的流水级；计数器不会反向影响任何 valid/allowin/数据路径。
performance_counters #(
    .FULL_COUNTERS(FULL_PERF_COUNTERS)
) performance_counters(
    .clk                  (clk),
    .reset                (reset),
    .retire0              (perf_retire0),
    .retire1              (perf_retire1),
    .issue0               (perf_issue0),
    .issue1               (perf_issue1),
    .frontend_starve      (perf_frontend_starve),
    .load_stall           (perf_load_stall),
    .divide_busy          (perf_divide_busy),
    .branch_taken         (perf_branch_taken),
    .icache_access        (perf_icache_access),
    .icache_miss          (inst_cache_miss),
    .cycle_count          (perf_cycle_count),
    .retired_inst_count   (perf_retired_inst_count),
    .single_issue_count   (perf_single_issue_count),
    .dual_issue_count     (perf_dual_issue_count),
    .frontend_starve_count(perf_frontend_starve_count),
    .load_stall_count     (perf_load_stall_count),
    .divide_busy_count    (perf_divide_busy_count),
    .branch_taken_count   (perf_branch_taken_count),
    .icache_access_count  (perf_icache_access_count),
    .icache_miss_count    (perf_icache_miss_count)
);

endmodule
