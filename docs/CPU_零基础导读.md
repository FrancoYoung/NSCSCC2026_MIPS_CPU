# 从零读懂这个 CPU

> 目标：不要求你预先懂 Verilog、MIPS 或流水线。读完后，你应该能回答：
>
> 1. 一条程序指令在这个 CPU 中经过了哪些模块；
> 2. 为什么流水线会停顿、为什么需要旁路；
> 3. 这份工程相对“教材五级流水 CPU”额外做了哪些性能优化；
> 4. 以后看到一个 `valid / ready_go / allowin`，能判断它在控制什么。

---

## 0. 先建立全局地图（先看，不必全懂）

整个工程可以分成三层：

```mermaid
flowchart TB
    A["程序：asm/*.s"] --> B["CPU 内核：src/soc/cpu"]
    B --> C["SoC 外壳：src/soc/thinpad_top.v"]
    C --> D["指令缓存 I-Cache"]
    C --> E["BaseRAM / ExtRAM 控制器"]
    C --> F["UART 串口"]
    G["仿真：run_vivado/simulation/new/tb.sv"] --> C
```

|位置|它是什么|现在的阅读优先级|
|---|---|---|
|`src/soc/cpu/mycpu_top.v`|CPU 内核的总装配图|最高|
|`IF_stage.v`|取指（Instruction Fetch）|高|
|`ID_stage.v`|译码（Instruction Decode）、旁路、停顿、双发射|最高，也是最难|
|`EXE_stage.v`|执行（Execute）、分支、乘除、访存请求|最高|
|`MEM_stage.v`|处理 load 返回值|中|
|`WB_stage.v`|写回寄存器|低|
|`tools.v`|把机器码翻译成控制信号|高|
|`thinpad_top.v`|把 CPU 接到缓存、内存和串口|第二阶段再读|

**第一条原则：先沿数据走，再研究优化。**

先把它当作一个“接到存储器上的 MIPS CPU”。等普通指令的路径清楚后，再理解 FIFO、预测、双发射和融合访存。

---

## 1. 硬件与软件最不一样的地方：所有模块同时运行

软件通常是一行一行执行：先执行 `a = b + c`，再执行下一行。

硬件描述语言（Verilog）描述的是一堆**并行存在的电路**。电路每个时钟周期都同时计算；寄存器在时钟沿把结果“记下来”。

```mermaid
sequenceDiagram
    participant Comb as 组合逻辑
    participant Reg as 寄存器
    Note over Comb: 一整个周期内不断计算
    Note over Reg: 只在时钟上升沿更新
    Comb->>Reg: 时钟沿前准备好输入
    Note over Reg: ↑ 时钟上升沿：锁存
    Reg->>Comb: 新寄存器值进入下一段逻辑
```

### 1.1 只要先认识两类 Verilog 语句

```verilog
// 连续赋值：像一根永远连着的导线 / 组合逻辑
assign sum = a + b;

// 时序逻辑：只在时钟上升沿更新寄存器
always @(posedge clk) begin
    if (reset) result <= 32'b0;
    else       result <= sum;
end
```

- `wire`：一根线，值由它接的逻辑即时决定。
- `reg`：在这份 Verilog 写法中，常表示能在 `always` 里赋值的变量；若位于 `posedge clk` 块中，它通常综合为寄存器。
- `<=`：时序块里的非阻塞赋值。右侧都用“时钟沿到来前的旧值”计算，时钟沿后一起更新。
- `assign`：组合逻辑；输入一变，输出就随之变化，不等待时钟。

### 1.2 一个寄存器为什么重要？

假设有 `A + B + C + D`。如果全放在一个周期，时钟必须等所有加法完成；中间加一个寄存器，可以让两段逻辑跨两个周期完成，时钟就能更快。这就是流水线的基础。

```text
没有寄存器： 输入 ──[加A]─[加B]─[加C]─[加D]── 输出

有寄存器：   输入 ──[加A]─[加B]─|寄存器|─[加C]─[加D]── 输出
                                      ↑
                                  下一个周期继续
```

---

## 2. CPU 到底在做什么？

CPU 不断重复下面这个循环：

```text
PC 给出指令地址
  ↓
从内存读出 32 位指令
  ↓
看懂指令含义，读取所需寄存器
  ↓
计算（加法、比较、地址、乘除……）
  ↓
必要时访问数据内存
  ↓
把结果写回寄存器
  ↓
PC 走向下一条指令或分支目标
```

本工程实现的是 MIPS 风格的 32 位指令。下面用一条常见指令建立直觉：

```asm
addiu $t0, $t1, 4      # $t0 = $t1 + 4
```

- `$t0`、`$t1` 是通用寄存器；寄存器是 CPU 内最快的小存储。
- `4` 是立即数，直接编码在指令中。
- 这条指令不需要读写数据内存，只读 `$t1`、做加法、写 `$t0`。

另一条访存指令：

```asm
lw $t0, 8($t1)         # $t0 = 内存[$t1 + 8]
```

它额外需要：先算地址 `$t1 + 8`，再等待内存返回数据，最后写 `$t0`。

---

## 3. 五级流水：一条指令的标准旅行路线

这颗 CPU 的主干仍是经典五级：IF、ID、EX、MEM、WB。

```mermaid
flowchart LR
    IF["IF\n取指"] --> ID["ID\n译码/读寄存器"]
    ID --> EX["EX\n执行/算地址/分支"]
    EX --> MEM["MEM\n处理读内存结果"]
    MEM --> WB["WB\n写回寄存器"]
```

### 3.1 它们分别负责什么？

|级|英文|本项目模块|主要职责|
|---|---|---|---|
|IF|Instruction Fetch|`IF_stage.v`|向 I-Cache 请求指令，把返回的指令放入队列|
|ID|Instruction Decode|`ID_stage.v`|译码、读寄存器、数据旁路、冒险检测、决定是否可双发射|
|EX|Execute|`EXE_stage.v`|ALU 计算、分支条件判断、乘除、产生数据存储器请求|
|MEM|Memory|`MEM_stage.v`|按 LB/LH/LW/LWL/LWR 规则整理 load 返回数据|
|WB|Write Back|`WB_stage.v`|将结果写进寄存器堆，并提供调试提交信号|

### 3.2 流水线为什么能更快？

下面有三条互不相关的 `addiu`。第 5 个周期后，每周期都能完成一条：

```text
周期 →       1    2    3    4    5    6    7
指令 A       IF   ID   EX   MEM  WB
指令 B            IF   ID   EX   MEM  WB
指令 C                 IF   ID   EX   MEM  WB
```

注意：一条指令的延迟仍约为五级；提升的是**吞吐率**（稳定后每周期完成多少指令）。

---

## 4. 本工程的总装配图：先读 `mycpu_top.v`

打开 `src/soc/cpu/mycpu_top.v`。你会看到五个实例：`if_stage`、`id_stage`、`exe_stage`、`mem_stage`、`wb_stage`。

```mermaid
flowchart TB
    IF["if_stage"] -->|"fs_to_ds_bus"| ID["id_stage"]
    ID -->|"ds_to_es_bus\nslot 0 / slot 1"| EX["exe_stage"]
    EX -->|"es_to_ms_bus\nslot 0 / slot 1"| MEM["mem_stage"]
    MEM -->|"ms_to_ws_bus\nslot 0 / slot 1"| WB["wb_stage"]
    WB -->|"ws_to_rf_bus\n两个写端口"| ID
    EX -."es_to_ds_bus\nEX 旁路".-> ID
    MEM -."ms_to_ds_bus\nMEM 旁路".-> ID
    EX -."es_br_bus\n分支纠正".-> ID
    ID -."br_bus\n跳转/预测".-> IF
```

名字很规律，可以直接拆开读：

- `fs_to_ds_bus`：fetch stage 到 decode stage 的总线。
- `ds_to_es_bus`：decode stage 到 execute stage 的总线。
- `*_valid`：总线里的数据是否是一条有效指令。
- `*_allowin`：该级是否允许上一级写入新内容。
- 后缀 `1`：第二发射槽（slot 1）。没有 `1` 的是第一发射槽（slot 0）。

级间总线不是“随便拼在一起”的数据。它把一条指令未来需要的一切带下去，例如 EX 输入总线里包含：ALU 操作码、load/store 类型、目的寄存器、立即数、两个源操作数和 PC。字段宽度定义在 `src/soc/cpu/mycpu.h`。

---

## 5. 流水线控制的灵魂：`valid`、`ready_go`、`allowin`

这是读整个项目最重要的一节。

以 EX 为例，代码里有近似这样的关系：

```verilog
assign es_ready_go = mem_ready_go &&
                     (!es_is_div || div_result_valid) &&
                     (!es_is_multiply || mul_result_valid);
assign es_allowin = !(es_valid || es_valid1) ||
                    (es_ready_go && ms_allowin);
assign es_to_ms_valid = es_valid && es_ready_go;
```

可以将每一级想象成一个“带门的盒子”：

```text
          上一级                当前级                  下一级
  ────> [ 输出数据 ] ────> [ 盒子：valid ] ────> [ 下一盒子 ]
                                  │
                                  └─ ready_go：手头工作是否完成？

allowin：当前盒子能否接收上一级的新数据？
```

|信号|人话解释|例子|
|---|---|---|
|`valid=1`|这个盒子里有一条真的指令|EX 正在处理 `lw`|
|`ready_go=0`|指令还没做完，不能向后走|`lw` 等待 RAM，或 `div` 尚未算完|
|`allowin=0`|盒子满了且还不能腾空，上游请等|EX 卡住时 ID 不可继续送指令|
|`to_next_valid=1`|本周期可以把有效结果交给下一级|EX 的普通 `addiu` 已算完|

最常见形式：

```verilog
allowin = 本级为空 || (本级完成 && 下一级肯接收)
```

这保证两件事：

1. 不会覆盖还未完成的指令；
2. 下游停住时，上游自动停住，数据不会丢失。

**阅读代码时，不要先钻进所有 if/else。先为每一级找出 `valid`、`ready_go`、`allowin` 三行。** 你已经掌握了流水线控制的骨架。

---

## 6. 第一遍实战：跟踪一条 `addiu`

拿下面程序做脑内模拟：

```asm
addiu $t0, $zero, 10  # $t0 = 10
addiu $t1, $t0,   4  # $t1 = $t0 + 4
```

### 6.1 第一条指令

1. **IF**：PC 请求第一条指令，得到 `addiu $t0,$zero,10`。
2. **ID**：`instruction_decoder` 识别出它是 ALU 加法，源 1 是 `$zero`，源 2 是立即数 10，目的寄存器是 `$t0`。
3. **EX**：ALU 算 `0 + 10 = 10`。
4. **MEM**：不是 load，直接把 ALU 结果传下去。
5. **WB**：`regfile` 在时钟沿写入 `$t0 = 10`。

### 6.2 第二条为什么不用等到 WB？——旁路

第二条在 ID 时，第一条通常还在 EX 或 MEM。此时寄存器堆中的 `$t0` 可能仍是旧值。

```mermaid
flowchart LR
    EX["EX 结果：10"] -."旁路".-> ID["ID 需要读 $t0"]
    MEM["MEM 结果：10"] -."旁路".-> ID
    WB["WB 写回：10"] -."旁路".-> ID
    RF["寄存器堆\n可能还是旧 $t0"] --> ID
```

`ID_stage.v` 对每个源寄存器比较“我想读的寄存器号”与 EX/MEM/WB 中“将要写的寄存器号”。匹配时优先选择更近的结果：

```verilog
assign rs_value = rs_from_es ? es_fwd_value :
                  rs_from_ms ? ms_fwd_value :
                  rs_from_ws ? rf_wdata     :
                               rf_rdata1;
```

这就是**数据旁路（forwarding / bypass）**：不是等数据落到寄存器堆，而是直接从流水线中“接一根捷径线”给消费者。

---

## 7. 最典型的停顿：`lw` 后立刻使用

看这两条：

```asm
lw    $t0, 0($t1)     # 从内存取数据到 $t0
addiu $t2, $t0, 1     # 立刻使用 $t0
```

ALU 结果在 EX 结束就有，但 `lw` 的真正结果是内存返回的值，要更晚才有。因此下条 `addiu` 在它要进入 EX 的时机可能拿不到 `$t0`。

```text
周期 →              1    2    3    4    5    6
lw                  IF   ID   EX   MEM  WB
addiu                    IF   ID   停顿 EX   MEM
```

ID 的 `load_stall` 逻辑正是在问：

> “当前指令要读的 `rs/rt`，是不是仍由一条尚未产生数据的 load 来写？”

如果答案是是，`ds_ready_go=0`，ID 保留自己的指令、IF 也停止推进。等数据到 MEM 后，旁路网络就可以把它给消费者。

这份工程还做了一个进阶优化：当 word load 恰好在本周期完成时，某些简单 ALU 消费者可带着 `ds_late_lw_rs/rt` 标记进入 EX，在下一周期直接选择刚返回的值。这减少了部分 load-use 气泡，但不改变“数据未到绝不能错误使用旧值”的基本原则。

---

## 8. IF：它并非“每拍读一条”，而是带队列的前端

打开 `IF_stage.v`，开头就能看到：

```verilog
reg [3:0]  queue_count;
reg [31:0] queue_inst [0:7];
reg [31:0] queue_pc   [0:7];
```

这就是 8 项环形 FIFO。I-Cache 按 16-byte line 工作，一次响应可能返回最多 4 条 32 位指令；IF 将它们批量放进队列，ID 再按需要取 1 条或 2 条。

```mermaid
flowchart LR
    I["I-Cache\n一次返回 1~4 条"] --> Q["IF FIFO\n8 个 (PC, 指令) 槽位"]
    Q --> S0["slot 0：当前指令"]
    Q --> S1["slot 1：候选配对指令"]
    S0 --> D["ID"]
    S1 --> D
```

这样做的价值是：

- I-Cache 响应来得快时，前端可以提前储备指令；
- ID 因 load/use 冒险短暂停住时，不一定马上让取指系统闲下来；
- 双发射需要同时看到相邻两条指令，FIFO 正好提供 `if2` / `if3` 两个可见入口。

IF 的请求采用两个握手信号：

|信号|含义|
|---|---|
|`inst_req_valid && inst_addr_ok`|地址请求真正被 I-Cache 接收|
|`inst_data_ok`|所请求的指令数据已返回|

地址接收和数据返回可以隔多个周期，所以 IF 记录 `fetch_outstanding`，表示“有一个已经发出但尚未返回的请求”。

---

## 9. 分支与延迟槽：最容易绕，但可以一步一步来

MIPS 的传统规则是：分支指令后紧跟的一条顺序指令叫**延迟槽**，无论分支最终跳不跳，这条指令都要执行。

```asm
beq  $t0, $zero, target
addiu $t1, $t1, 1       # 延迟槽：仍会执行
target:
```

因此分支跳转时，不能粗暴地把分支后的所有指令全清掉；必须保留这一条延迟槽。

```mermaid
flowchart TD
    B["分支在 EX 得到真实结果"] --> T{"是否需要改 PC?"}
    T -->|否| N["继续顺序取指"]
    T -->|是| S["保留唯一的延迟槽"]
    S --> F["丢弃延迟槽之后的错误路径指令"]
    F --> R["从分支目标重新取指"]
```

相关信号被打包成 `br_bus`：

```text
{ delay_slot_ready, taken, target }
```

- `taken`：现在需要把 PC 改为 `target`。
- `target`：新 PC。
- `delay_slot_ready`：延迟槽已经与分支一起送往 EX，或已经稳妥地留在 ID；IF 可以放心清除所有更年轻指令。

### 9.1 两层提速

该工程不总等到 EX 才跳：

1. `beq $zero,$zero,target` 一定跳转，ID 可提前重定向；
2. 对后向条件分支使用 BTFNT（Backward Taken, Forward Not Taken）：向后跳往往是循环回边，先预测跳转；若 EX 后来发现错了，再纠正。

**重要：预测只影响性能，不应改变程序结果。** 预测错时，EX 发出纠正请求，IF 丢掉错误路径的年轻指令。

### 9.2 小循环回放

IF 还保存了一条 16-byte 指令行作为 loop cache。检测到特定后向分支，且目标行已缓存时，可从本地回放指令，不重新访问 I-Cache。这是局部的前端优化；理解主流水后再读对应的 `loop_cache_*` 和 `replay_*` 信号即可。

---

## 10. 双发射：每拍最多两条，但约束很多

普通五级流水通常每拍从 ID 向 EX 送一条指令。本设计拥有 slot 0 / slot 1 两套级间总线，并在合适时同时发射两条。

```text
单发射：  ID ───▶ EX  [slot 0]

双发射：  ID ───▶ EX  [slot 0]
          ID ───▶ EX  [slot 1]
```

它不是乱发两条。ID 在 `pair_candidate` 中筛选合法组合：

|可尝试组合|为什么可能安全|
|---|---|
|简单 ALU + 简单 ALU|不争用数据存储器|
|访存 + 简单 ALU|只有一个使用数据存储器端口|
|控制转移 + ALU 延迟槽|控制转移本身不占数据端口|
|控制转移 + Store 延迟槽|Store 是 MIPS 延迟槽的实用搭配|
|直接写 GPR 的 `MUL` + 独立 ALU|有专门乘法结果通路|
|特定 `lw` 后紧跟依赖 `sw`|EX 内部按两个阶段串行化，属于特殊融合|

仍必须排除两类基本危险：

```text
RAW（Read After Write）：slot 1 读取 slot 0 即将写的寄存器
WAW（Write After Write）：slot 0、slot 1 同时写同一寄存器
```

例如下面不能普通双发射：

```asm
addiu $t0, $t1, 1
addu  $t2, $t0, $t3    # 读了上一条刚写的 $t0：RAW
```

因为 slot 1 在同一周期不能直接使用 slot 0 的 ALU 结果。代码会让 slot 0 先单发射，下一拍通过 EX 旁路解决依赖。

**观察点：**双发射不等于“两个完整独立 CPU”。这里的后端仍共享数据存储器端口；所以它是经过约束的双发射（dual issue），而不是乱序超标量执行。

---

## 11. EX：算术、地址、分支和长延迟操作的交汇点

`EXE_stage.v` 是最复杂的执行级。可以先按四类工作拆开看：

```mermaid
flowchart TB
    IN["来自 ID 的已译码指令"] --> ALU["ALU\n加减、逻辑、移位、比较"]
    IN --> AGU["AGU\nbase + signext(offset)"]
    IN --> BR["分支比较 / 目标选择"]
    IN --> MDU["乘法 / 除法"]
    AGU --> RAM["data_sram_* 接口"]
    ALU --> OUT["EX/MEM 总线"]
    MDU --> OUT
    RAM --> OUT
```

### 11.1 ALU

`alu.v` 是纯组合逻辑。`alu_op` 是 one-hot 风格的 12 位操作码，分别选择 add、sub、slt、and、or、xor、移位、lui 等结果。

### 11.2 地址生成器 AGU

对 load/store，地址永远是：

```text
有效地址 = 基址寄存器 rs + 符号扩展后的 16 位立即数
```

代码把 AGU 单独写为 `es_mem_addr`，避免让数据存储器地址路径依赖整个通用 ALU 的复杂选择器。

### 11.3 乘除

- `DIV/DIVU` 使用 `iterative_divider.v`，每周期进行一次迭代；未得到 `result_valid` 前，`es_ready_go=0`，整个 EX 保持该指令。
- `MULT/MULTU` 得到 64 位结果后写入 HI/LO。
- `MUL` 的低 32 位写普通通用寄存器，走专门的部分积逻辑，并在 MEM 选结果。

### 11.4 访存为什么在 EX 等待？

教材常假设数据 RAM 单周期返回。本工程的 BaseRAM、ExtRAM、UART 都可能多周期，因此发出数据请求后，EX 保持住这条 load/store，直到 `data_sram_data_ok` 或某种已验证的快速完成条件到达。这样 MEM 拿到数据时就已经是稳定数据。

---

## 12. MEM 和 WB：后端其实很直接

### 12.1 MEM：把原始 32 位内存字变成指令需要的值

RAM 返回的是 32 位 `data_sram_rdata`。不同 load 指令取法不同：

|指令|MEM 做什么|
|---|---|
|`lw`|直接取完整 32 位|
|`lb/lbu`|按地址低两位取一个字节，再符号/零扩展|
|`lh/lhu`|按地址低位取半字，再符号/零扩展|
|`lwl/lwr`|将内存的一部分与旧 `rt` 拼接，支持非对齐访问|

这就是 `MEM_stage.v` 中 `load_byte_data`、`load_half_data`、`lwl_result`、`lwr_result` 的作用。

### 12.2 WB：真正改变程序可见状态

`WB_stage.v` 最终做：

```verilog
rf_we    = ws_gr_we && ws_valid;
rf_waddr = ws_dest;
rf_wdata = ws_final_result;
```

寄存器堆在 `regfile.v` 里。它有两个写端口，因而双发射的两条结果可以在同一个时钟沿写回。`$zero` 被强制保持为 0，任何写 `$zero` 的尝试都会被忽略。

---

## 13. CPU 外面还有什么：`thinpad_top.v`

`mycpu_top` 是可复用的 CPU 内核；`thinpad_top` 才知道板子有哪些实际资源。

```mermaid
flowchart TB
    CPU["mycpu_top"] --> IC["I-Cache"]
    IC --> IA["icache_sram_adapter"]
    IA --> BASE["BaseRAM 控制器"]
    CPU --> DARB["数据访问仲裁"]
    DARB --> BASE
    DARB --> EXT["ExtRAM 控制器"]
    DARB --> UART["UART MMIO"]
```

要点：

- 取指先到 I-Cache；缺失时通过 `icache_sram_adapter` 从 BaseRAM 取一条 cache line。
- CPU 访问数据时由顶层根据地址选择 BaseRAM、ExtRAM 或 UART 映射区。
- 写 BaseRAM 时还会使对应 I-Cache 行失效，避免“程序自修改后还执行旧缓存指令”。
- 顶层还有 ExtRAM 的读缓存、连续 store 缓存、快速访存等性能优化；它们主要是为了板级存储器时序，不会改变 CPU 的 ISA 语义。

---

## 14. 性能计数器：用事实衡量优化是否有效

`performance_counters.v` 统计：

|计数|说明|
|---|---|
|`cycle_count`|总周期数|
|`retired_inst_count`|已提交的指令数|
|`single_issue_count` / `dual_issue_count`|单发射/双发射次数|
|`frontend_starve_count`|后端能接收但前端没有指令的周期|
|`load_stall_count`|因 load 相关停顿的周期|
|`divide_busy_count`|除法占用 EX 的周期|
|`branch_taken_count`|跳转/预测跳转事件|
|`icache_access_count` / `icache_miss_count`|I-Cache 访问与缺失|

最有用的两个派生指标：

```text
IPC = retired_inst_count / cycle_count
I-Cache miss rate = icache_miss_count / icache_access_count
```

IPC 越接近 1 或更高，说明流水线越少空转；本设计在部分代码段可通过双发射超过 1。

---

## 15. 推荐的六次阅读练习

不要试图一次读完 `ID_stage.v` 的 1000 多行。按下面节奏最稳。

### 练习 1：识别五级连接（15 分钟）

打开 `mycpu_top.v`，回答：

1. 谁给 IF 发 `br_bus`？
2. EX 何时允许 ID 送新指令？
3. 哪三层把结果旁路回 ID？

答案：ID 发常规 `br_bus`，EX 的纠正经 ID 处理；`es_allowin`；EX/MEM/WB。

### 练习 2：读一条 ALU 指令（30 分钟）

从 `tools.v` 找 `inst_addiu`，继续找它怎样影响 `alu_op`、`src2_is_imm`、`dest`，再到 `EXE_stage.v` 找 `es_alu_src1/2` 与 `alu_result`，最后跟到 `WB_stage.v`。

### 练习 3：读一条 `lw`（30 分钟）

跟踪 `inst_lw` → `load_op` → `es_mem_addr` → `data_sram_*` → `data_sram_data_ok` → `mem_result` → 写回。特别确认：为何 `lw` 不能像 addiu 一样在 EX 就得到最终值？

### 练习 4：亲手画 load-use 冒险（20 分钟）

对 `lw $t0,0($t1); addu $t2,$t0,$t3` 画周期表，标出 ID 为什么需要 `load_stall`。之后再读 `ID_stage.v` 中 `load_stall0`。

### 练习 5：读一个分支（30 分钟）

对 `beq $t0,$t1,target; addiu $s0,$s0,1`：

1. 找 `branch_target` 如何计算；
2. 找 `es_branch_condition` 如何比较；
3. 找 `br_delay_slot_ready` 为什么不允许误杀第二条；
4. 回到 IF 看 `br_taken` 时 FIFO 如何清理。

### 练习 6：最后才读双发射（45 分钟）

从 `pair_candidate` 开始，不要从所有特殊优化开始。先理解 ALU+ALU 的合法条件，再看 RAW/WAW 禁止规则，最后看 `lw→sw` 融合和 `and→sll2` 融合。

---

## 16. 读代码时的常见误区

|误区|正确理解|
|---|---|
|“模块按文件顺序运行”|所有模块并行工作；只有寄存器和握手定义了时间关系|
|“`valid=0` 就是 0 指令”|`valid=0` 表示该总线位即使有比特也应被忽略（气泡）|
|“旁路等于不用寄存器堆”|旁路只解决流水线中尚未写回的新数据；最终仍会写回寄存器堆|
|“跳转时清空所有后续指令”|MIPS 延迟槽必须保留一条顺序指令|
|“双发射意味着两条任意指令可并行”|数据依赖、单数据端口、HI/LO、控制转移等都会限制组合|
|“MEM 级负责发请求”|在本工程中数据请求由 EX 发起；MEM 主要格式化已经返回的 load 值|

---

## 17. 一页速查表

```text
主线： IF → ID → EX → MEM → WB

IF：缓存请求/响应，8 项指令 FIFO
ID：译码、寄存器读取、EX/MEM/WB 旁路、停顿、双发射判断
EX：ALU、地址生成、分支判定、乘除、等待数据访存完成
MEM：LB/LH/LW/LWL/LWR 结果整理
WB：写寄存器；两个写端口

valid：本级有有效指令
ready_go：本级工作已完成
allowin：本级可接收上一级的新指令

普通 ALU 相关：旁路
load-use 相关：停顿，或特定条件下延迟旁路
分支：保留延迟槽，预测错误后纠正
双发射：仅限经过冒险与资源检查的组合
```

---

## 下一步

建议你现在直接进行“练习 2”。把你在 `tools.v` 中找到的 `inst_addiu` 到 `alu_op` 的几行代码贴给我，或者告诉我你卡在什么术语上；我会继续按这一份导读的顺序，逐行带你走，不默认你有基础。
