# NSCSCC2026_MIPS_CPU

2026 龙芯杯（NSCSCC）个人赛 MIPS 赛道决赛二等奖作品：基于 ThinPAD 实验平台实现的 **32 位小端、五级顺序双发射流水线 MIPS32 处理器与 SoC**。

## 核心特性

- **微架构**：五级流水（IF / ID / EX / MEM / WB）、顺序双发射、完整前递与阻塞网络、分支延迟槽精确管理
- **指令集**：实现 **57 条 MIPS32 硬件指令**，覆盖大赛基础测试 21 条指令、`MUL` 乘法以及扩展算术/逻辑/移位/非对齐访存（`LWL/LWR/SWL/SWR`）/分支/乘除法（`MULT/MULTU/DIV/DIVU`）与 `HI/LO` 指令
- **取指前端**：8 KiB 两路组相联只读 I-Cache（16 B 缓存行、4 字行填充）、8 项环形取指 FIFO、短循环局部回放及 BaseRAM 写地址选择性失效（保证自修改/Monitor 装载一致性）
- **执行与访存优化**：
  - 18/14 位分段乘法 + CSA 合并（DSP48 + LUT 协同），以及迭代除法器
  - 相邻 `LW → SW` 两相融合（消除加载使用气泡，避免跨 SRAM 组合长路径）
  - BaseRAM 两项顺序流缓冲
  - ExtRAM 两路通用单字读缓存 + 64 KiB 顺序写缓存 + 单项写后缓冲
  - 异步 SRAM 控制器（`sram_ctrl33`）地址/读写/三态 IOB 寄存
- **时钟与外设**：板载 50 MHz 时钟经 `MMCME2_BASE` + `BUFG` 生成统一系统时钟（决赛 RTL 为 125 MHz），异步置位/同步释放复位；内置 9600 baud 8N1 UART MMIO（`0xBFD003F8` / `0xBFD003FC`），支持基础版 Monitor

## 仓库目录结构

```text
.
├── design.pdf                     # CPU 设计报告（已脱敏）
├── docs/                          # 架构导读、指令手册、性能指南与讲解 PPT
│   ├── CPU_零基础导读.md
│   ├── CPU_按文件架构导读.md
│   ├── 我的CPU理解手册.md
│   ├── MIPS_已实现指令速查.md
│   ├── MIPS_指令编排性能指南.md
│   └── CPU微架构零基础讲解.pptx
├── src/
│   └── soc/
│       ├── thinpad_top.v          # SoC 顶层：MMCM、复位、地址译码、仲裁与存储优化
│       ├── cpu/                   # 五级双发射 CPU 内核、ALU、乘除法器、寄存器堆与性能计数器
│       ├── cache/                 # I-Cache、行填充适配器、ExtRAM 字缓存与顺序写缓存
│       ├── memory/                # BaseRAM / ExtRAM 异步 SRAM 控制器
│       └── peripheral/            # UART MMIO 控制器
├── run_vivado/
│   ├── constraints/               # ThinPAD 引脚与时钟约束 (thinpad_top.xdc)
│   ├── flow/                      # Vivado 工程创建、综合实现、时序检查与 bitstream 脚本
│   └── simulation/                # 仿真顶层与 SRAM / Flash / CPLD 仿真模型
├── asm/                           # 决赛裸机 MIPS 汇编入口与 Makefile
├── myasm/                         # MIPS 汇编练习程序与基础算法模板
└── luogu_mips_solutions/          # 洛谷基础篇 MIPS32 UART 汇编题解与仿真测试脚本
```

## 快速构建

1. **Vivado 工程创建与实现**：使用 `run_vivado/flow/` 下的 Tcl 脚本依次执行工程创建（`create_vivado_project.tcl`）、综合实现（`implement_design.tcl`）、时序检查（`check_timing.py`）和比特流生成（`generate_bitstream.tcl`）。
2. **汇编编译**：在 `asm/` 目录中配置 `mips-mti-elf-` 工具链后运行 `make`。

## 一些感想

> 拿到决赛二等奖还是挺惊喜的，简单记录一下参赛过程中的体会与测试数据。

- **初赛硬件底子很关键**：决赛写汇编时其实用的是最朴素的算法，后期优化主要围绕延迟槽填充和利于双发射的指令编排，把耗时从最初的 **1000+ ms** 优化到了 **679 ms**。同行选手中也有初赛成绩一般、决赛靠优秀算法拿到不错分数但最终仍只有国三的情况，可见初赛作品本身的成绩非常重要。
- **初赛到决赛的迭代**：初赛到决赛其实只干了一件事——把系统主频从 **120.833 MHz** 提到了 **125 MHz**（可能是受限于架构问题，MIPS 侧的进一步优化略显有限）。
- **关于赛道**：选择 MIPS 赛道还是蛮幸运的，相比隔壁 LoongArch 赛道没有那么卷，不知道后面会不会挤破人头。
- **备赛汇编自取**：仓库里保留了决赛备赛阶段写的汇编代码，主要围绕洛谷题目与常见基础模板展开（见 [luogu_mips_solutions/](luogu_mips_solutions/) 与 [myasm/](myasm/)），如有需要可自取。

### 性能测试成绩（单位：ms）

| 测试阶段 | Cryptonight | Matrix | Stream | 合计 |
| --- | :---: | :---: | :---: | :---: |
| 初赛 | 231 | 84 | 50 | **365** |
| Alpha 测试 | 216 | 333 | 58 | **607** |

## 文档索引

- 完整设计说明与性能/时序分析见 [design.pdf](design.pdf)
- 零基础入门与源码逐文件阅读见 [docs/CPU_零基础导读.md](docs/CPU_%E9%9B%B6%E5%9F%BA%E7%A1%80%E5%AF%BC%E8%AF%BB.md) 与 [docs/CPU_按文件架构导读.md](docs/CPU_%E6%8C%89%E6%96%87%E4%BB%B6%E6%9E%B6%E6%9E%84%E5%AF%BC%E8%AF%BB.md)
- 已实现指令与编排优化建议见 [docs/MIPS_已实现指令速查.md](docs/MIPS_%E5%B7%B2%E5%AE%9E%E7%8E%B0%E6%8C%87%E4%BB%A4%E9%80%9F%E6%9F%A5.md) 与 [docs/MIPS_指令编排性能指南.md](docs/MIPS_%E6%8C%87%E4%BB%A4%E7%BC%96%E6%8E%92%E6%80%A7%E8%83%BD%E6%8C%87%E5%8D%97.md)
