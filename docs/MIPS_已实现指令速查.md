# 本 CPU 已实现的 MIPS 指令速查

本文以 RTL 中的实际译码为准，而不是只依据性能测试的最低 22 条要求。
完整译码见 [`src/soc/cpu/tools.v`](src/soc/cpu/tools.v) 的 `instruction_decoder`；
访存的字节序和 `LWL/LWR` 合并规则见 `MEM_stage.v`。当前实现共 **57 条硬件指令**：
译码器内部定义的 45 条加上 12 条控制转移指令。

## 先读这四条规则

1. CPU 是 **32 位、小端序**。一个 word 的最低有效字节在最低地址；例如把
   `0x12345678` 存到地址 `A`，则 `A` 处是 `0x78`，`A+3` 处是 `0x12`。
2. 所有条件分支和跳转都有 **1 条延迟槽**：跳转指令后紧跟的那一条仍会执行。
   没有特意安排工作时，一律写 `nop`。
3. 该 CPU 没有 CP0/异常处理。因此 `ADD`、`ADDI`、`SUB` 在溢出时和无符号版本
   一样按 32 位回绕，**不会触发 MIPS 标准的溢出异常**。
4. 普通 `LW/SW` 应使用 4 字节对齐地址，`LH/SH` 应使用 2 字节对齐地址。RTL
   没有实现地址错异常，未对齐的普通访存不应作为可靠行为依赖；需要处理非对齐
   word 时使用 `LWL/LWR` 或 `SWL/SWR` 组合。

## 记号与寄存器

| 记号 | 含义 |
|---|---|
| `rd` | R 型目标寄存器，如 `$t0` |
| `rs`、`rt` | 源寄存器 |
| `imm` | 16 位立即数；除 ANDI/ORI/XORI 外一般会**符号扩展** |
| `offset(base)` | 有效地址 `GPR[base] + signext(offset)` |
| `$zero` | 恒为 0，写入无效 |
| `$ra` | `$31`，函数返回地址 |
| `HI/LO` | 乘除法专用的两个 32 位寄存器 |

常用寄存器分工：`$a0`–`$a3` 传参数，`$v0`–`$v1` 放返回值，`$t0`–`$t9` 是临时
寄存器，`$s0`–`$s7` 若被函数修改则应在函数中自行保存和恢复，`$sp` 是栈指针。

## 1. 加减与比较（10 条）

| 指令 | 写法 | 作用 | 常见用法 |
|---|---|---|---|
| `ADDU` | `addu rd, rs, rt` | `rd = rs + rt`，32 位回绕 | `addu $t0, $t1, $t2` |
| `ADD` | `add rd, rs, rt` | 本实现中同 `ADDU`，不产生溢出异常 | 一般优先用 `addu` |
| `ADDIU` | `addiu rt, rs, imm` | `rt = rs + signext(imm)`，回绕 | `addiu $sp, $sp, -16` |
| `ADDI` | `addi rt, rs, imm` | 本实现中同 `ADDIU`，不产生溢出异常 | 一般优先用 `addiu` |
| `SUBU` | `subu rd, rs, rt` | `rd = rs - rt`，32 位回绕 | `subu $t0, $zero, $t0` 取相反数 |
| `SUB` | `sub rd, rs, rt` | 本实现中同 `SUBU` | 一般优先用 `subu` |
| `SLT` | `slt rd, rs, rt` | 有符号比较；`rs < rt` 时写 1，否则写 0 | `slt $t0, $a0, $a1` |
| `SLTU` | `sltu rd, rs, rt` | 无符号比较 | 用于地址或无符号数范围判断 |
| `SLTI` | `slti rt, rs, imm` | 有符号比较 `rs < signext(imm)` | `slti $t0, $a0, 10` |
| `SLTIU` | `sltiu rt, rs, imm` | 无符号比较 `rs < signext(imm)` | `sltiu $t0, $a0, 10` |

## 2. 逻辑与构造常量（8 条）

| 指令 | 写法 | 作用 | 常见用法 |
|---|---|---|---|
| `AND` | `and rd, rs, rt` | 按位与 | `and $t0, $t0, $t1` 掩码 |
| `OR` | `or rd, rs, rt` | 按位或 | `or $t0, $t1, $zero`，等价于复制 |
| `XOR` | `xor rd, rs, rt` | 按位异或 | `xor $t0, $t0, $t1` |
| `NOR` | `nor rd, rs, rt` | 按位或后取反 | `nor $t0, $zero, $zero` 得到 `0xffffffff` |
| `ANDI` | `andi rt, rs, uimm` | 与 16 位**零扩展**立即数按位与 | `andi $t0, $a0, 1` 判断奇偶 |
| `ORI` | `ori rt, rs, uimm` | 或 16 位**零扩展**立即数 | `ori $t0, $zero, 0x3f8` |
| `XORI` | `xori rt, rs, uimm` | 异或 16 位**零扩展**立即数 | `xori $t0, $t0, 1` 翻转布尔值 |
| `LUI` | `lui rt, uimm` | `rt = uimm << 16` | `lui $t0, 0xBFD0` 构造 UART 高位 |

构造完整的 32 位常量通常写成：

```asm
lui  $t0, 0xBFD0
ori  $t0, $t0, 0x03F8       # $t0 = 0xBFD003F8
```

## 3. 移位（6 条）

| 指令 | 写法 | 作用 | 常见用法 |
|---|---|---|---|
| `SLL` | `sll rd, rt, sa` | 逻辑左移 `sa` 位，`sa` 为 0–31 | `sll $t0, $t0, 2`，乘 4 |
| `SRL` | `srl rd, rt, sa` | 逻辑右移，高位补 0 | `srl $t0, $t0, 1`，无符号除 2 |
| `SRA` | `sra rd, rt, sa` | 算术右移，高位补符号位 | `sra $t0, $t0, 1`，有符号除 2 的近似 |
| `SLLV` | `sllv rd, rt, rs` | 左移位数取 `rs[4:0]` | `sllv $t0, $t1, $t2` |
| `SRLV` | `srlv rd, rt, rs` | 逻辑右移位数取 `rs[4:0]` | 运行时可变的无符号右移 |
| `SRAV` | `srav rd, rt, rs` | 算术右移位数取 `rs[4:0]` | 运行时可变的有符号右移 |

`nop` 不是单独硬件指令，而是 `sll $zero, $zero, 0` 的别名；你的 CPU 已支持它。

## 4. 访存（12 条）

所有地址写法均为 `offset(base)`，offset 为有符号 16 位数。普通 load 结果写入 `rt`。

| 指令 | 写法 | 作用 | 常见用法 |
|---|---|---|---|
| `LB` | `lb rt, offset(base)` | 读 1 字节并**符号扩展**至 32 位 | 读有符号 `char` |
| `LBU` | `lbu rt, offset(base)` | 读 1 字节并零扩展 | 读 ASCII/UART 数据，推荐 |
| `LH` | `lh rt, offset(base)` | 读 16 位并符号扩展 | 读有符号 `short` |
| `LHU` | `lhu rt, offset(base)` | 读 16 位并零扩展 | 读无符号 16 位数据 |
| `LW` | `lw rt, offset(base)` | 读完整 32 位 word | `lw $t0, 0($sp)` |
| `LWL` | `lwl rt, offset(base)` | 按小端规则加载 word 的“左侧”部分并合并到旧 `rt` | 与 `LWR` 配合读非对齐 word |
| `LWR` | `lwr rt, offset(base)` | 按小端规则加载 word 的“右侧”部分并合并到旧 `rt` | 与 `LWL` 配合读非对齐 word |
| `SB` | `sb rt, offset(base)` | 写 `rt[7:0]` 的 1 字节 | UART：`sb $a0, 0($t0)` |
| `SH` | `sh rt, offset(base)` | 写 `rt[15:0]` 的 16 位 | 写 halfword 数据 |
| `SW` | `sw rt, offset(base)` | 写完整 32 位 word | `sw $ra, 0($sp)` |
| `SWL` | `swl rt, offset(base)` | 按小端规则写 word 的“左侧”部分 | 与 `SWR` 配合写非对齐 word |
| `SWR` | `swr rt, offset(base)` | 按小端规则写 word 的“右侧”部分 | 与 `SWL` 配合写非对齐 word |

小端非对齐 word 的典型成对用法（`addr` 为任意字节地址）：

```asm
# 从 addr 读取 4 字节到 $t0
lwl  $t0, 3($a0)
lwr  $t0, 0($a0)

# 把 $t0 的 4 字节写到 addr
swl  $t0, 3($a0)
swr  $t0, 0($a0)
```

## 5. 乘、除与 HI/LO（9 条）

| 指令 | 写法 | 作用 | 常见用法 |
|---|---|---|---|
| `MUL` | `mul rd, rs, rt` | 有符号相乘，低 32 位直接写 `rd` | `mul $t0, $t1, $t2` |
| `MULT` | `mult rs, rt` | 有符号 32×32→64 位，写入 `HI:LO` | 乘积可能超过 32 位时使用 |
| `MULTU` | `multu rs, rt` | 无符号 32×32→64 位，写入 `HI:LO` | 无符号大乘法 |
| `DIV` | `div rs, rt` | 有符号除法：商→`LO`，余数→`HI` | 随后用 `mflo`、`mfhi` 取值 |
| `DIVU` | `divu rs, rt` | 无符号除法：商→`LO`，余数→`HI` | 正整数除法、取模 |
| `MFHI` | `mfhi rd` | `rd = HI` | 取 `MULT` 高 32 位或余数 |
| `MFLO` | `mflo rd` | `rd = LO` | 取 `MULT` 低 32 位或商 |
| `MTHI` | `mthi rs` | `HI = rs` | 手动设置 HI |
| `MTLO` | `mtlo rs` | `LO = rs` | 手动设置 LO |

### 除法的重要兼容性说明

你的 CPU 没有实现 `TEQ` 异常指令。指定的 `mips-mti-elf-as` 对常见的两操作数
写法（例如 `divu $s0, $t0`）可能自动插入 `teq $t0,$zero` 的除零检查，导致二进制
在 CPU 上不能执行。竞赛汇编中应避免这种自动宏展开。

已经验证可用的写法是直接放入原始编码；以下例子计算 `$s0 / $t0`：

```asm
# DIVU $zero, $s0, $t0；结果不写普通 rd，商和余数仍在 LO/HI。
.word 0x0208001b
mflo  $v0                    # 商
mfhi  $v1                    # 余数
```

通用编码公式：无符号除法为
`(rs << 21) | (rt << 16) | 0x1b`；有符号除法最后的 `0x1b` 改为 `0x1a`。
程序必须自行保证除数不为 0。

## 6. 分支、跳转与函数调用（12 条）

条件分支目标均为 `PC + 4 + (signext(offset) << 2)`；`offset` 是汇编器根据 label
自动算出的。`J/JAL` 目标由当前 PC 高 4 位和 26 位索引拼接。无论跳不跳，延迟槽都执行。

| 指令 | 写法 | 跳转条件 / 作用 | 常见用法 |
|---|---|---|---|
| `BEQ` | `beq rs, rt, label` | `rs == rt` 时跳转 | `beq $t0, $zero, done` |
| `BNE` | `bne rs, rt, label` | `rs != rt` 时跳转 | 循环继续判断 |
| `BGEZ` | `bgez rs, label` | `rs >= 0`（有符号）时跳转 | 符号判断 |
| `BGTZ` | `bgtz rs, label` | `rs > 0`（有符号）时跳转 | 正数循环条件 |
| `BLEZ` | `blez rs, label` | `rs <= 0`（有符号）时跳转 | 非正数判断 |
| `BLTZ` | `bltz rs, label` | `rs < 0`（有符号）时跳转 | 负数判断 |
| `BLTZAL` | `bltzal rs, label` | `rs < 0` 时跳转，并产生链接地址 | 较少使用，见下方提醒 |
| `BGEZAL` | `bgezal rs, label` | `rs >= 0` 时跳转，并产生链接地址 | 较少使用，见下方提醒 |
| `J` | `j label` | 无条件直接跳转 | `j loop` |
| `JAL` | `jal label` | 跳转并将 `PC+8` 写入 `$ra` | 调用函数 |
| `JR` | `jr rs` | 跳至 `rs` 中的绝对地址 | `jr $ra` 返回 |
| `JALR` | `jalr rd, rs` | 跳至 `rs`，将 `PC+8` 写入 `rd` | 函数指针调用；`jalr $ra,$t9` |

标准函数调用 / 返回骨架：

```asm
jal   function
nop                         # function 调用的延迟槽

function:
    # ... 函数体 ...
    jr    $ra
    nop                     # 返回跳转的延迟槽
```

`BLTZAL/BGEZAL` 的译码和链接路径已经存在，但当前 RTL 的 GPR 写使能没有按分支是否
成立再做门控。为避免依赖这一边缘语义，普通程序建议使用 `BLTZ/BGEZ + JAL` 的清晰组合，
不要把两条 link 分支当作主力调用方式。

## 汇编伪指令：可以写，但它们不是新增硬件指令

| 伪指令 | 常见展开 | 建议 |
|---|---|---|
| `nop` | `sll $zero,$zero,0` | 安全，特别用于延迟槽 |
| `move rd,rs` | `addu rd,rs,$zero` | 安全 |
| `li rt,imm` | `addiu` 或 `lui` + `ori` | 安全；大常量由汇编器展开 |
| `la rt,label` | 地址重定位后常为 `lui` + `addiu/ori` | 链接地址正确时可用 |
| `b label` | `beq $zero,$zero,label` | 安全，但仍有延迟槽 |
| `ret` | `jr $ra` | 仍需随后写延迟槽指令 |
| `neg rd,rs` | `subu rd,$zero,rs` | 建议显式写 `subu`，语义更清楚 |

不要把 `syscall`、`break`、`teq`、CP0 指令、浮点指令、异常/TLB 指令当作已支持指令。
它们不在当前译码表中；其中 `teq` 还会因除法宏展开意外出现，应特别避免。

## 与本次汇编题解直接相关的最小安全子集

若只想写竞赛中的整数题，优先使用下面这组：

```text
ADDU ADDIU SUBU SLT SLTU AND OR XOR ANDI ORI XORI LUI
SLL SRL SRA
BEQ BNE BGEZ BGTZ BLEZ BLTZ J JAL JR
LB LBU LW SB SW
MUL；需要除法时使用安全的 raw DIV/DIVU + MFLO/MFHI
```

这组足以实现已写的 Luogu 汇编题、UART 输入输出、数组、循环、函数调用和整数运算。
