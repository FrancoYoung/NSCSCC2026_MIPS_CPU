# 洛谷基础篇：MIPS32 UART 汇编解法

本目录对应 <https://www.luogu.com.cn/training/list> 中的“深入浅出基础篇”。
每个题目是一个独立、可被 Monitor 调用的 MIPS32 小端序程序。

## 目标平台约定

- 入口地址：`0x8010_0000`；Monitor 以 `jal` 调用程序。
- 返回：每个程序以 `jr $ra` 返回 Monitor。
- 串口数据/状态寄存器：`0xBFD0_03F8` / `0xBFD0_03FC`，9600 baud、8N1。
- 输入输出：标准竞赛文本格式（ASCII），无提示文字。
- 栈：程序启动时设置为 ExtRAM 顶端 `0x8080_0000`；所有临时数组均使用
  `0x8040_0000` 起的 ExtRAM，不能覆盖栈。
- 汇编：MIPS32r2、小端序、显式延迟槽（`.set noreorder`）。

`runtime.inc` 提供阻塞式 `getchar` / `putchar`、有符号十进制
`read_int` / `print_int` 与 `print_newline`。它们只访问串口 MMIO，且遵守
`$s0`–`$s2` 和 `$ra` 的保存约定。

## 构建

安装或设置 `mips-mti-elf-` 工具链后，在本目录运行：

```text
make P1001
```

生成的文件为 `build/P1001.bin`，链接入口为 `0x80100000`。可将该文件由
Monitor 写入 BaseRAM 偏移 `0x00100000` 后运行。

目前的仓库未配置 MIPS 交叉编译器，因此 `Makefile` 会在缺少该工具链时
明确失败，而不会悄悄生成不正确的二进制。

## 验证策略

每道题都在 `tests/` 记录洛谷公开样例及额外边界用例。验证分三层：

1. 汇编与链接：`make <题号>`；
2. MIPS 指令仿真：向 UART 注入测试输入，检查 UART 输出；
3. 在 FPGA / Monitor 上复测至少一个样例，确认 UART 时序、MMIO 与 `jr $ra`
   返回路径。

正式完成状态和测试结果记录在 `STATUS.md`。
