# 按文件读懂这颗 CPU：架构图与代码地图

> 使用方式：打开本文件和相应 Verilog 文件并排阅读。每一节只回答四件事：
> **它位于哪里、接收什么、产出什么、先读哪些代码。**
>
> 约定：`slot 0` 是第一发射槽，`slot 1` 是第二发射槽；`valid` 表示有有效指令，
> `ready_go` 表示本级完成，`allowin` 表示本级可以接收上一级数据。

---

## 1. 总架构：先知道所有文件如何合作

```mermaid
flowchart TB
    ASM["asm/*.s\nMIPS 程序"] --> CPU

    subgraph CPU["src/soc/cpu：处理器内核"]
      TOP["mycpu_top.v\n五级流水总装配"]
      IF["IF_stage.v\n取指 FIFO / 跳转"]
      ID["ID_stage.v\n译码 / 旁路 / 冒险 / 配对"]
      EX["EXE_stage.v\nALU / 分支 / 乘除 / 访存"]
      MEM["MEM_stage.v\nload 数据格式化"]
      WB["WB_stage.v\n提交 / 写回"]
      RF["regfile.v\n32 个通用寄存器"]
      DEC["tools.v\n指令译码器"]
      ALU["alu.v\n组合 ALU"]
      DIV["iterative_divider.v\n迭代除法"]
      PERF["performance_counters.v\n性能计数"]

      TOP --> IF --> ID --> EX --> MEM --> WB
      WB --> RF --> ID
      DEC --> ID
      ID --> ALU
      EX --> ALU
      EX --> DIV
      EX -."旁路".-> ID
      MEM -."旁路".-> ID
      WB -."旁路".-> ID
      ID -."预测/跳转".-> IF
      EX -."纠正".-> IF
      TOP --> PERF
    end

    subgraph SOC["src/soc：板级 SoC"]
      SOC_TOP["thinpad_top.v\n缓存、仲裁、外设"]
      ICACHE["cache/cache.v\nI-Cache"]
      IADAPT["cache/icache_sram_adapter.v\nI-Cache 到 BaseRAM"]
      BASE["memory/sram_ctrl_33.v\nBaseRAM 控制器"]
      EXT["memory/sram_ctrl_33.v\nExtRAM 控制器"]
      UART["peripheral/uart_mmio.v\n串口 MMIO"]
    end

    CPU --> SOC_TOP
    SOC_TOP --> ICACHE --> IADAPT --> BASE
    SOC_TOP --> EXT
    SOC_TOP --> UART
```

阅读顺序建议：先读 `mycpu_top.v`，再读 `tools.v`、`ID_stage.v`、`EXE_stage.v`；IF 与顶层存储系统最后读。因为前者解释“指令是什么”，后者才解释“指令怎样跑得更快”。

---

## 2. `mycpu.h`：所有流水级的“包裹尺寸说明书”

```mermaid
flowchart LR
    H["mycpu.h\n定义总线宽度"] --> FS["FS_TO_DS_BUS\nIF → ID"]
    H --> DS["DS_TO_ES_BUS\nID → EX"]
    H --> ES["ES_TO_MS_BUS\nEX → MEM"]
    H --> MS["MS_TO_WS_BUS\nMEM → WB"]
    H --> FWD["ES/MS/WS → ID\n旁路总线"]
    H --> BR["BR_BUS\n跳转信息"]
```

文件：`src/soc/cpu/mycpu.h`

它不实现任何逻辑，只用 `` `define `` 约定总线宽度。例如：

- `FS_TO_DS_BUS_WD = 130`：IF 交给 ID 的内容是两条候选指令及各自 PC；
- `DS_TO_ES_BUS_WD = 201`：ID 已经译码完成，连同操作数、控制位、分支元数据一起交给 EX；
- `BR_BUS_WD = 34`：`{delay_slot_ready, taken, target}`。

**读法：**在某个 stage 文件里搜 `assign { ... } = xxx_bus_r;`。左边花括号就是这条总线的字段解释；沿着同名总线到下一级，就能看到这些字段何时被使用。

---

## 3. `mycpu_top.v`：CPU 内核的总装配图

```mermaid
flowchart LR
    IF["if_stage"] -->|"fs_to_ds_valid/bus"| ID["id_stage"]
    ID -->|"ds_to_es_valid/bus\nslot 0 / slot 1"| EX["exe_stage"]
    EX -->|"es_to_ms_valid/bus\nslot 0 / slot 1"| MEM["mem_stage"]
    MEM -->|"ms_to_ws_valid/bus\nslot 0 / slot 1"| WB["wb_stage"]
    WB -->|"ws_to_rf_bus ×2"| ID

    EX -."es_to_ds_bus ×2\nEX 旁路".-> ID
    MEM -."ms_to_ds_bus ×2\nMEM 旁路".-> ID
    ID -."br_bus\n早跳/预测".-> IF
    EX -."es_br_bus\n预测纠正".-> ID
    EX -->|"data_sram_*"| RAM["顶层数据存储接口"]
    IF -->|"inst_req_*"| IC["顶层 I-Cache 接口"]
```

文件：`src/soc/cpu/mycpu_top.v`

这是第一份应该完整读完的 RTL。它实例化五个 stage，并不做主要运算。

重点看四类连线：

1. **向前的级间总线**：一条已处理的指令从 IF 到 WB；带后缀 `1` 的总线是 slot 1。
2. **向后的旁路总线**：EX、MEM、WB 把尚未写回寄存器堆的结果送回 ID。
3. **控制反向通道**：`allowin` 由后级向前传递；`br_bus` 从 ID/EX 回到 IF。
4. **内核边界**：IF 的 `inst_req_*` 去 I-Cache，EX 的 `data_sram_*` 去数据存储器。

文件底部实例化 `performance_counters`，其输入都是流水线事件，例如发射、提交、load 停顿、除法繁忙与 I-Cache miss。

---

## 4. `IF_stage.v`：取指前端、指令 FIFO 和错误路径清理

```mermaid
flowchart LR
    PC["fetch_pc / req_pc"] --> REQ["inst_req_valid + addr"]
    REQ --> IC["I-Cache"]
    IC --> RESP["1~4 条指令响应"]
    RESP --> FIFO["8 项环形 FIFO\n(queue_inst, queue_pc)"]
    FIFO --> S0["if2：slot 0"]
    FIFO --> S1["if3：slot 1"]
    S0 --> ID["ID"]
    S1 --> ID
    ID -."br_bus".-> REDIR["重定向 / 延迟槽处理"]
    REDIR --> PC
    LOOP["loop cache\n单条 16-byte 行"] --> FIFO
```

文件：`src/soc/cpu/IF_stage.v`

### 它解决的不是“如何读一条指令”，而是三个实际问题

**问题 1：I-Cache 可能一次返回一整行。**

`inst_rdata` 是第一条，`inst_rdata1/2/3` 是同一 16-byte cache line 的后续指令。IF 将它们放入 `queue_inst[0:7]` / `queue_pc[0:7]`，形成 8 项环形 FIFO。`queue_head` 只移动指针，不搬动所有 256 位数据。

**问题 2：ID 可能要两条相邻指令。**

FIFO 的队头 `if2` 是 slot 0；下一个词 `if3` 是 slot 1。ID 根据两条指令是否能够配对，决定 IF 每次弹出一条还是两条。`ds_pair_pop_extra` 就是“这次还要额外弹出 slot 1”的通知。

**问题 3：分支不能误删 MIPS 延迟槽。**

`br_bus` 交来 `taken`、`target` 和 `delay_slot_ready`。若延迟槽尚在 IF，IF 保留它而丢弃后续错误路径；若延迟槽已在 ID/EX，FIFO 中全是更年轻指令，可以清空。

### 先读哪些信号

|信号/状态|意义|
|---|---|
|`req_valid`, `req_pc`|地址请求是否正等待 I-Cache 接收|
|`fetch_outstanding`|一个请求已被接收，正等待数据返回|
|`queue_count`, `queue_head`|FIFO 中有几条指令、队头在哪里|
|`response_word_count`|本次响应实际入队了 1～4 条|
|`redirect_pending`, `redirect_pc`|需要在下一可发请求机会改取分支目标|
|`loop_cache_*`, `replay_*`|后向小循环的本地指令行回放优化|

**读代码路线：**先读 `fs_to_ds_bus` 的打包；接着读 `if2_fire_ctrl` 如何弹出队列；最后才读四个 `always @(posedge clk)`，分别对应 FIFO 指针、FIFO 内容、loop cache、请求状态机。

---

## 5. `tools.v`：把机器码变成控制信号

```mermaid
flowchart LR
    INST["32 位 MIPS 指令"] --> SPLIT["拆字段\nop / rs / rt / rd / sa / func"]
    SPLIT --> D0["decoder_6_64\nop、func one-hot"]
    SPLIT --> D1["decoder_5_32\n寄存器号 one-hot"]
    D0 --> CTRL["instruction_decoder"]
    D1 --> CTRL
    CTRL --> ALU["alu_op"]
    CTRL --> MEM["load/store 控制"]
    CTRL --> REG["gr_we / dest"]
    CTRL --> SRC["源操作数选择"]
    CTRL --> BR["分支类型"]
    CTRL --> MDU["mdu_op / HI-LO"]
```

文件：`src/soc/cpu/tools.v`

`instruction_decoder` 是组合逻辑字典。输入一条指令，输出一组“这条指令该怎样执行”的控制位。

例如 `addiu $t0,$t1,4`：

```text
inst_addiu = 1
  → alu_op[0] = 1       # 加法
  → src2_is_imm = 1     # ALU 第二个输入来自立即数
  → gr_we = 1           # 最终写通用寄存器
  → dest = rt           # 目的寄存器是 t0
```

例如 `lw`：

```text
inst_lw = 1
  → alu_op[0] = 1       # 用 rs + imm 计算地址
  → load_op = 1
  → src2_is_imm = 1
  → gr_we = 1，dest = rt
```

**阅读重点：**不要先背所有指令编码。任选 `addiu`、`lw`、`beq` 三个 `inst_*` 信号，沿着它们寻找所有赋值，就能理解译码器的结构。

---

## 6. `regfile.v`：程序真正可见的通用寄存器

```mermaid
flowchart LR
    WB0["WB slot 0\nwe1, waddr1, wdata1"] --> RF["rf[0:31]\n32 × 32 位"]
    WB1["WB slot 1\nwe2, waddr2, wdata2"] --> RF
    RF --> R0["rdata1：slot 0 rs"]
    RF --> R1["rdata2：slot 0 rt"]
    RF --> R2["rdata3：slot 1 rs"]
    RF --> R3["rdata4：slot 1 rt"]
    RF --> EARLY["rdata5：提前锁存读口\n供 ExtRAM 快速查询"]
```

文件：`src/soc/cpu/regfile.v`

核心数组是 `reg [31:0] rf[31:0]`，即 32 个 32 位通用寄存器。

- 两个写端口对应双发射的两个写回结果；若异常地写同一寄存器，slot 1 有优先级。
- 四个普通读端口使 ID 能同时查看两条候选指令的 `rs` 与 `rt`。
- `rf[0] <= 0` 保证 MIPS 的 `$zero` 永远为 0。
- `rdata5` 是提前锁存读口，仅为顶层 ExtRAM 读缓存的地址准备服务；它不改变指令语义。

注意：寄存器堆的普通读口没有“自动旁路”。ID 自己比较 EX/MEM/WB 目的寄存器并选择旁路值，原因是旁路必须理解流水线中的 load 是否真的已就绪。

---

## 7. `ID_stage.v`：全设计最重要的调度中心

```mermaid
flowchart TB
    IN["IF：slot 0 + slot 1 指令"] --> LATCH["IF/ID 寄存器"]
    LATCH --> DEC0["decoder：slot 0"]
    LATCH --> DEC1["decoder：slot 1"]
    DEC0 --> OPS0["slot 0 操作数选择"]
    DEC1 --> OPS1["slot 1 操作数选择"]
    RF["regfile"] --> OPS0
    RF --> OPS1
    EX["EX 旁路"] --> OPS0
    EX --> OPS1
    MEM["MEM 旁路"] --> OPS0
    MEM --> OPS1
    WB["WB 旁路"] --> OPS0
    WB --> OPS1
    OPS0 --> HAZ["load / MUL / JR 冒险检查"]
    OPS1 --> PAIR["RAW / WAW / 资源检查"]
    DEC0 --> BR["早跳转 / BTFNT"]
    HAZ --> ISSUE["发射 slot 0"]
    PAIR --> ISSUE1["可选发射 slot 1"]
    BR --> IF["br_bus"]
    ISSUE --> EXE["DS → ES bus"]
    ISSUE1 --> EXE
```

文件：`src/soc/cpu/ID_stage.v`

ID 不只是“译码”。它承担四个关键职责。

### 7.1 译码两条候选指令

它实例化 `instruction_decoder` 两次。slot 0 的译码结果会进入 EX；slot 1 的译码结果主要用于决定能否配对，配对成功时也打包进第二条 DS→ES 总线。

### 7.2 旁路：优先使用最新值

对 `rs`、`rt` 和 slot 1 的两个源寄存器，ID 比较其寄存器号与 EX/MEM/WB 的目的寄存器号。匹配时选择旁路值，而非寄存器堆旧值。

```text
优先级（近者更新）：EX → MEM → WB → regfile
```

load 结果不能在 EX 立即旁路，所以旁路总线还带 `load_pending` 位；ID 必须据此停顿或使用专门的延迟旁路。

### 7.3 冒险与停顿

|检查|为什么要检查|结果|
|---|---|---|
|`load_stall0`|slot 0 依赖尚未返回的 load|ID 保持，IF 停止前进|
|`load_stall1`|slot 1 有 load 依赖|只禁止配对，尽量让独立 slot 0 前进|
|`mul_es_dependency_stall`|MUL 输入不能直接吃当前 EX 的长路径结果|停一拍，改由 MEM/WB 供数|
|`jr_es_dependency_stall`|JR/JALR 的跳转地址依赖 EX 结果|停一拍，保证 PC 正确|

`ds_ready_go` 是这些停顿条件的总开关；`ds_allowin` 则再结合 EX 是否可接收与分支清理规则。

### 7.4 分支预测与双发射

ID 对 `beq $zero,$zero` 做确定早跳；对后向普通条件分支做 BTFNT 预测。真实判断最终仍由 EX 完成。

双发射由 `pair_candidate` 决定：可以是 ALU+ALU、单访存+ALU、控制转移+延迟槽、独立 MUL+ALU 等；一般 RAW/WAW 关系禁止配对。`LW→SW` 与 `AND→SLL rd,rd,2` 是明确编码的特殊融合类。

**阅读路线：**

1. 先看 `fs_to_ds_bus` 如何拆出 `ds_inst` 与 `ds1_inst`；
2. 再看 `rs_value`、`rt_value` 的旁路优先级；
3. 读 `load_stall0`；
4. 最后读 `pair_candidate` 与 `br_bus`。

---

## 8. `alu.v`：没有状态的组合运算器

```mermaid
flowchart LR
    A["alu_src1"] --> ADD["加/减器"]
    B["alu_src2"] --> ADD
    A --> LOGIC["AND / OR / XOR / NOR"]
    B --> LOGIC
    A --> SHIFT["移位量"]
    B --> SHIFT["SLL / SRL / SRA"]
    A --> CMP["SLT / SLTU"]
    B --> CMP
    OP["alu_op one-hot"] --> MUX["结果选择"]
    ADD --> MUX
    LOGIC --> MUX
    SHIFT --> MUX
    CMP --> MUX
    MUX --> OUT["alu_result"]
```

文件：`src/soc/cpu/alu.v`

ALU 是纯组合模块，没有 `clk`、没有 `always @(posedge clk)`。它在一个周期内根据 `alu_op`、`alu_src1`、`alu_src2` 产生 `alu_result`。

实现技巧：

- 加、减、带符号比较、无符号比较共享同一个加法器；
- `slt` 看有符号减法的符号关系；`sltu` 看借位；
- `sra` 先把符号位扩展成 64 位，再右移；
- 多路选择以 one-hot `alu_op` 为掩码或运算。

乘除不在此模块实现；`mdu_result` 固定为 0，只保留接口兼容性，真正乘除在 EX 的时序单元中完成。

---

## 9. `EXE_stage.v`：执行级、访存发射与长延迟等待

```mermaid
flowchart TB
    IN0["slot 0：已译码指令"] --> SRC0["选择 ALU 源操作数"]
    IN1["slot 1：已译码指令"] --> SRC1["选择 ALU 源操作数"]
    SRC0 --> ALU0["ALU slot 0"]
    SRC1 --> ALU1["ALU slot 1"]
    IN0 --> BR["真实分支条件\n预测比较"]
    IN0 --> DIV["DIV/DIVU\n32 次迭代"]
    IN0 --> MUL["MUL / MULT / MULTU"]
    IN0 --> AGU0["地址：rs + imm"]
    IN1 --> AGU1["地址：rs + imm"]
    AGU0 --> PORT["唯一数据存储器端口"]
    AGU1 --> PORT
    PORT --> WAIT["data_ok / store_ready"]
    ALU0 --> OUT["ES → MS bus ×2"]
    ALU1 --> OUT
    DIV --> OUT
    MUL --> OUT
    BR --> REDIR["es_br_bus：预测纠正"]
```

文件：`src/soc/cpu/EXE_stage.v`

EX 是主要执行单元，必须同时理解“计算结果”和“何时可离开 EX”。

### 9.1 两个槽与一个数据端口

slot 0、slot 1 各有一套 ALU 计算与 EX/MEM 总线；但数据存储器端口只有一个。因此普通双发射组合至多包含一条访存指令。`data_sram_addr/wdata/wen` 按当前有效访存槽选择。

### 9.2 访存

地址生成器（AGU）独立计算：

```text
有效地址 = rs_value + sign_extend(imm)
```

这避免数据存储器请求路径经过通用 ALU 的更多选择逻辑。EX 发出 `data_sram_en/wen/addr/wdata` 后，等待 `data_sram_data_ok`；因此多周期 SRAM 与 UART 不会让指令错误向后推进。

### 9.3 `LW → SW` 融合

当 ID 将特殊的依赖 `lw; sw` 对一起发射时，EX 保留该 bundle：

```mermaid
sequenceDiagram
    participant EX as EX 融合状态
    participant MEM as 数据存储器
    EX->>MEM: 阶段 1：LW 地址，读请求
    MEM-->>EX: load 数据 / data_ok
    EX->>MEM: 阶段 2：SW 地址，写入刚得到的 load 数据
    EX->>EX: 两条指令一起允许进入 MEM
```

这不是 DMA：两笔访问来自两条已译码的 CPU 指令，融合只消除了中间寄存器写回再读取的等待。

### 9.4 分支裁决

ID 带来 `predicted_taken`。EX 根据真实寄存器值计算 `es_branch_condition`：

```text
预测结果 = 真实结果  → 什么也不做
预测跳、实际不跳      → 纠正到 PC + 8（跳过延迟槽）
预测不跳、实际跳      → 纠正到 branch_target
```

`es_branch_redirected` 防止因 EX 被 store 等待而对同一条分支重复发送纠正。

### 9.5 乘除与 `es_ready_go`

`es_ready_go` 是 EX 的总完成条件：

```text
访存完成
且（不是除法 或 除法结果有效）
且（不是 HI/LO 乘法 或 乘法结果有效）
```

只有它为 1，EX 才会把指令送入 MEM，或允许 ID 用新指令覆盖 EX 寄存器。

---

## 10. `iterative_divider.v`：用 32 个周期换取较小硬件

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> SpecialResult: start && divisor == 0
    SpecialResult --> ResultHeld
    Idle --> Iterating: start && divisor != 0
    Iterating --> Iterating: 1 次恢复除法迭代
    Iterating --> ResultHeld: 第 32 次迭代
    ResultHeld --> Idle: result_accept
```

文件：`src/soc/cpu/iterative_divider.v`

它不使用巨大的组合除法器，而是保存：除数、商工作寄存器、余数工作寄存器、迭代计数和最终符号。

每拍执行一次“余数左移、比较、必要时相减、商移入一位”。32 位操作数需要 32 次。EX 通过 `busy` / `result_valid` 知道何时继续等待；当 EX 真正接收结果时发送 `result_accept`，模块才回到空闲。

`divisor == 0` 被定义为商、余数均为 0，保证不会陷入永久忙碌。

---

## 11. `pipelined_multiplier.v`：当前未接入主路径的备用模块

```mermaid
flowchart LR
    A["multiplicand"] --> P["参数化流水乘法器"]
    B["multiplier"] --> P
    P --> V["result_valid"]
    P --> R["64 位 product"]
    NOTE["当前 EXE_stage 未实例化此模块"]
```

文件：`src/soc/cpu/pipelined_multiplier.v`

该文件实现一个可参数化的流水乘法器，但当前 `EXE_stage.v` 没有实例化它。主设计为直接写 GPR 的 `MUL` 使用分块部分积，而为 `MULT/MULTU` 使用 EX 内的寄存器化部分积组合逻辑。

因此阅读主功能时可先跳过本文件；保留它的意义可能是实验版本或后续替换选择。

---

## 12. `MEM_stage.v`：将内存返回字变成指令需要的结果

```mermaid
flowchart LR
    IN["EX/MEM 总线\n地址、rt 旧值、load 控制"] --> SEL["根据地址低两位选择字节/半字"]
    RAM["data_sram_rdata\n32 位返回字"] --> SEL
    SEL --> EXT["符号扩展 / 零扩展"]
    SEL --> MERGE["LWL / LWR 合并 rt"]
    EXT --> MUX["最终结果选择"]
    MERGE --> MUX
    ALU["ALU / MUL 结果"] --> MUX
    MUX --> WB["MS → WS bus"]
    MUX -."MEM 旁路".-> ID["ID"]
```

文件：`src/soc/cpu/MEM_stage.v`

在本设计中，数据请求已经由 EX 完成且 EX 已等到返回，因此 MEM 不会再等待 RAM。它负责格式化：

|指令|结果形成|
|---|---|
|`lw`|直接取 `data_sram_rdata`|
|`lb/lbu`|选 8 位并符号扩展/零扩展|
|`lh/lhu`|选 16 位并符号扩展/零扩展|
|`lwl/lwr`|按非对齐地址将内存片段与旧 `rt` 拼接|
|`mul`|选择 EX 送来的低 32 位乘法结果|
|普通 ALU|直接通过 ALU 结果|

`ms_to_ds_bus` 是 MEM→ID 的旁路。因为 EX 仅在 `data_ok` 后才能推进，load 在 MEM 时已经拥有正确值，依赖指令可在 ID 选择这个旁路。

---

## 13. `WB_stage.v`：提交点与双写回

```mermaid
flowchart LR
    M0["slot 0：MS → WS"] --> W0["ws_valid + 写回控制"]
    M1["slot 1：MS → WS"] --> W1["ws_valid1 + 写回控制"]
    W0 --> RF0["regfile 写端口 1"]
    W1 --> RF1["regfile 写端口 2"]
    W0 --> DBG0["debug_wb_*"]
    W1 --> DBG1["debug_wb1_*"]
    W0 --> RET0["retire0"]
    W1 --> RET1["retire1"]
```

文件：`src/soc/cpu/WB_stage.v`

WB 的职责最简单：当 `ws_valid` 与 `ws_gr_we` 同时为 1，把 `ws_final_result` 写入 `ws_dest`。

- `ws_to_rf_bus`、`ws_to_rf_bus1` 把两个写端口信息送到 ID 中实例化的寄存器堆；
- `debug_wb_*` 是评测/仿真常用的提交跟踪接口；
- `perf_retire0/1` 不关心是否写寄存器，只统计一条有效指令是否在本拍提交。

`ws_ready_go = 1`，所以 WB 本身不产生停顿。

---

## 14. `performance_counters.v`：观察 CPU 到底慢在哪里

```mermaid
flowchart LR
    E1["发射 / 提交"] --> C["64 位计数器"]
    E2["前端饥饿"] --> C
    E3["load 停顿"] --> C
    E4["除法繁忙"] --> C
    E5["分支跳转"] --> C
    E6["I-Cache 访问 / miss"] --> C
    C --> OUT["perf_*_count"]
```

文件：`src/soc/cpu/performance_counters.v`

它是旁观者，不影响流水线控制。所有计数器在 `FULL_COUNTERS` 为 1 时计数；否则除基础周期/提交相关统计外，扩展计数可被关闭以节省硬件。

最值得关注的派生量：

```text
IPC = retired_inst_count / cycle_count
双发射率 = dual_issue_count / (single_issue_count + dual_issue_count)
```

若 IPC 不高，可先看 `frontend_starve`、`load_stall`、`divide_busy`、`icache_miss` 哪个多，再针对相应文件优化。

---

## 15. `thinpad_top.v`：CPU 与真实板卡之间的系统层

```mermaid
flowchart TB
    CLK["clk_50M"] --> MMCM["MMCM / BUFG\n生成 sys_clk"]
    MMCM --> CPU["mycpu_top"]

    CPU -->|"inst_req_*"| IC["I-Cache"]
    IC --> ADAPT["icache_sram_adapter"]
    ADAPT --> BARB["BaseRAM 仲裁"]

    CPU -->|"data_sram_*"| DECODE["地址译码"]
    DECODE --> BASE["BaseRAM\n0x200_xxxx"]
    DECODE --> EXT["ExtRAM\n0x201_xxxx"]
    DECODE --> UART["UART MMIO\n0xBFD003F8/FC"]

    BASE --> STREAM["顺序读预取缓冲"]
    EXT --> WBUF["一项写缓冲"]
    EXT --> ECACHE["ExtRAM 读 / store cache"]
```

文件：`src/soc/thinpad_top.v`

顶层不改变 MIPS 指令语义；它解决“CPU 发出的请求怎样到真实 RAM/UART”。可拆成四块阅读。

### 15.1 时钟与复位

非仿真时，MMCM 从 50 MHz 产生系统时钟，所有 CPU、I-Cache、RAM 控制器与 UART 使用 `sys_clk`。`locked` 与按键共同形成异步复位，随后经过两级寄存器同步释放。

### 15.2 地址译码

|地址范围|设备|
|---|---|
|`0x200_xxxx`|BaseRAM|
|`0x201_xxxx`|ExtRAM|
|`0xBFD0_03F8` / `0xBFD0_03FC`|UART MMIO|

`data_sram_en` 必须由 EX 中的 load/store 指令产生；顶层只根据地址选择去向。

### 15.3 ExtRAM：写缓冲与缓存

```mermaid
flowchart LR
    CPU["CPU load/store"] --> CHECK["ExtRAM 地址译码"]
    CHECK --> ST["store：一项 posted-write buffer"]
    ST --> PHY["ExtRAM 控制器"]
    CHECK --> LD["load"]
    LD --> BYPASS["同地址 store-to-load 旁路"]
    LD --> RC["通用 word cache"]
    LD --> SC["连续 full-word store cache"]
    BYPASS --> RESP["CPU data_ok / rdata"]
    RC --> RESP
    SC --> RESP
    PHY --> RESP
```

每个缓存/旁路都由 CPU 已执行的 load/store 触发：写缓冲保存的是一条已经接受的 CPU store；cache fill 来自真实 ExtRAM load 返回；store 会使对应读缓存失效。因此它们是内存系统优化，不是搬运引擎。

### 15.4 BaseRAM：仲裁与通用顺序预取

BaseRAM 同时服务 I-Cache 与 CPU 数据访问。CPU 数据请求优先；空闲时 I-Cache miss 可使用端口；再空闲时顺序预取缓冲可读取上一笔 CPU BaseRAM load 之后的地址。

预取只缓存未来可能被 CPU `lw` 使用的数据，不写程序可见内存，也不识别测试程序；后续 `lw` 仍由 CPU 发出，只是可能命中预取缓冲。

---

## 16. `cache/cache.v`：指令 Cache 的行填充状态机

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> LOOKUP: CPU inst_req_valid
    LOOKUP --> RESPOND: tag hit
    LOOKUP --> MISS_REQ: tag miss
    MISS_REQ --> REFILL: 下层接受读请求
    REFILL --> REFILL: 接收 cache line 的字
    REFILL --> RESPOND: 最后一个字返回
    RESPOND --> IDLE: CPU 消费响应
```

文件：`src/soc/cache/cache.v`

这是 I-Cache：IF 发出 `valid/index/tag/offset`，cache 先查 tag；命中即返回当前词及同一行的后续词；缺失则经 `rd_req/rd_addr` 向适配器请求整行填充。

它的 `rdata1_valid`、`rdata2_valid`、`rdata3_valid` 正是 IF FIFO 能一次接收多条指令的来源。`invalidate_valid` 用于 BaseRAM 被数据 store 修改时废弃同地址的旧指令行。

---

## 17. `cache/icache_sram_adapter.v`：将 Cache 行请求翻译为 SRAM 事务

```mermaid
flowchart LR
    CACHE["I-Cache\nrd_req / rd_type / rd_addr"] --> FSM["适配状态机"]
    FSM --> SRAM["BaseRAM 仲裁器\nmem_req_valid / addr"]
    SRAM --> FSM
    FSM --> RET["ret_valid / ret_last / ret_data"]
    RET --> CACHE
```

文件：`src/soc/cache/icache_sram_adapter.v`

I-Cache 想读“一行”；BaseRAM 控制器只会完成较小的 SRAM 读事务。适配器负责按 cache 的读类型分多次请求 SRAM，并产生带 `ret_last` 的返回流。它不是 CPU 指令执行单元，而是 I-Cache 与物理存储器之间的协议转换层。

---

## 18. `cache/ext_word_cache.v` 与 `cache/ext_sequential_store_cache.v`

```mermaid
flowchart TB
    CPU["CPU ExtRAM load/store"] --> WC["ext_word_cache\n2 路、按字 read cache"]
    CPU --> SC["ext_sequential_store_cache\n顺序整字 store 的 shadow cache"]
    PHY["真实 ExtRAM 返回"] --> WC
    PHY --> SC
    STORE["CPU store"] --> INV["失效 / 更新"]
    INV --> WC
    INV --> SC
    WC --> CPU
    SC --> CPU
```

### `ext_word_cache.v`

两路、小型、写穿透式读缓存。CPU ExtRAM load 的真实返回可以 fill；任何同地址 store 使该缓存项无效。其策略只依赖地址 tag/index，不依赖程序特征。

### `ext_sequential_store_cache.v`

为连续、完整 32 位 ExtRAM store 建立 shadow cache。每一行记录 tag 与“有效连续前缀长度”；后续 CPU load 若命中，可直接返回先前由 CPU store 写入的值。非完整字节使行失效，避免错误合并。

两者都不自行生成 CPU 可见写入；它们只是保存已由 CPU 指令产生的数据。

---

## 19. `memory/sram_ctrl_33.v`：把逻辑请求变成异步 SRAM 引脚时序

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> ReadSetup: req && read
    ReadSetup --> ReadWait
    ReadWait --> ReadDone: 采样 rdata
    ReadDone --> Idle
    Idle --> WriteSetup: req && write
    WriteSetup --> WritePulse
    WritePulse --> WriteDone
    WriteDone --> Idle
```

文件：`src/soc/memory/sram_ctrl_33.v`

它将顶层选择好的 `req/wr/addr/wdata/wstrb` 转换为 BaseRAM 或 ExtRAM 的地址、数据、片选、读写使能引脚。它通过状态与等待周期适配异步 SRAM，而 CPU 只看到 `addr_ok`、`data_ok`、`rdata` 这样的握手接口。

读这份文件时优先确认：每个状态下 RAM 引脚取什么值、何时采样 `data_sram_to_fsm`、何时产生 `data_ok`。这也是板级时序约束与功能正确性最密切相关的模块之一。

---

## 20. `peripheral/uart_mmio.v`：由 load/store 访问的串口设备

```mermaid
flowchart LR
    CPU["CPU MMIO load/store"] --> REQ["valid / wen / addr / wdata"]
    REQ --> UART["UART 寄存器与串并转换"]
    UART --> RESP["rdata / data_ok"]
    RX["rxd"] --> UART
    UART --> TX["txd"]
```

文件：`src/soc/peripheral/uart_mmio.v`

顶层在地址为 `0xBFD0_03F8` 或 `0xBFD0_03FC` 时，把 CPU 数据访问交给 UART。对 CPU 而言，UART 与 RAM 一样遵循请求/完成握手；区别只在返回值可能是状态寄存器，写入可能启动串行发送。

这说明处理器并不需要为每种外设写专用指令：普通 MIPS load/store 加上地址映射即可访问设备。

---

## 21. 将一条指令跨文件追到底

以 `lw $t0, 8($t1)` 为例：

```mermaid
sequenceDiagram
    participant IF as IF_stage.v
    participant ID as ID_stage.v + tools.v
    participant EX as EXE_stage.v + alu.v
    participant TOP as thinpad_top.v
    participant MEM as MEM_stage.v
    participant WB as WB_stage.v + regfile.v

    IF->>ID: 指令、PC、候选 slot 1
    ID->>ID: 译码出 load_op、rt 为目的寄存器
    ID->>EX: rs 值、imm=8、load 控制
    EX->>EX: 地址 = rs + signext(8)
    EX->>TOP: data_sram_en，读地址
    TOP-->>EX: data_ok、32 位返回字
    EX->>MEM: 地址、rt 旧值、load 控制、返回数据
    MEM->>MEM: 按 LW/LB/LH/LWL/LWR 形成最终值
    MEM->>WB: dest=t0，result
    WB->>WB: 写 rf[t0]
```

如果紧跟 `addiu $t2,$t0,1`，它在 ID 中会检测到 `$t0` 的 load 依赖：数据未到时停顿；数据到 MEM 后，从 MEM 旁路取值，而不等待寄存器堆下一拍写回。

---

## 22. 最终速查：看到信号时应去哪个文件找

|你看到的信号|优先打开的文件|它在问什么|
|---|---|---|
|`inst_req_*`, `queue_*`|`IF_stage.v`|怎么取指、怎么缓冲|
|`fs_to_ds_bus`, `ds_to_es_bus`|`mycpu.h`、`ID_stage.v`、`EXE_stage.v`|总线有哪些字段|
|`rs_value`, `*_from_es/ms/ws`|`ID_stage.v`|数据旁路是否正确|
|`load_stall`, `pair_candidate`|`ID_stage.v`|为什么停顿/能否双发射|
|`data_sram_*`, `data_ok`|`EXE_stage.v`、`thinpad_top.v`|访存如何发出、何时完成|
|`es_ready_go`, `es_allowin`|`EXE_stage.v`|EX 为什么卡住或放行|
|`br_bus`, `es_br_bus`|`ID_stage.v`、`EXE_stage.v`、`IF_stage.v`|预测、纠正、延迟槽|
|`rdata`, `addr_ok`, `data_ok`|`sram_ctrl_33.v`|物理 SRAM 事务|
|`perf_*`|`mycpu_top.v`、`performance_counters.v`|性能瓶颈在哪里|

完成第一轮后，最推荐的深读顺序是：`tools.v` → `ID_stage.v` 的旁路/停顿 → `EXE_stage.v` 的 `es_ready_go` → `IF_stage.v` 的跳转与 FIFO → `thinpad_top.v` 的存储系统。
