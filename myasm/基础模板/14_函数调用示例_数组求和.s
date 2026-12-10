.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 函数调用示例：计算 uint32 数组元素之和
#
# 主程序（_start）负责：准备参数、jal 调用、写回结果。
# 函数（array_sum）负责：只依据参数计算，并通过 $v0 返回。
#
# 调用约定：
#   输入：$a0 = 数组首地址，$a1 = 元素个数
#   输出：$v0 = 32 位自然溢出的元素和
#   改写：$t0、$t1、$t2、$v0
#
# 这是“叶子函数”：它内部不再 jal 调用其他函数，
# 所以无需保存 $ra，也无需使用栈。

__start:
_start:
    # ===== 复用时主要修改这里的参数 =====
    lui     $a0,0x8040          # a0 = 0x80400000，数组首地址
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c          # a1 = 0x000C0000，元素个数
    ori     $a1,$a1,0x0000
    # ====================================

    jal     array_sum            # 跳到函数；CPU 自动把返回地址写入 $ra
    nop                           # jal 的延迟槽；暂时没有安全的有用工作

    # 函数通过 jr $ra 回到这里，此时 $v0 就是返回值。
    lui     $t0,0x8070           # 结果地址 0x80700000
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop


# array_sum($a0=base, $a1=count) -> $v0=sum
array_sum:
    addu    $t0,$a0,$zero        # t0 = ptr = base
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0          # t1 = end = base + count * 4
    addu    $v0,$zero,$zero      # v0 = sum = 0
    beq     $a1,$zero,array_sum_return
    nop

    # 热循环：第一、二条无依赖，可由本 CPU 双发射。
    .align  4
array_sum_loop:
    lw      $t2,0($t0)           # 读 A[i]
    addiu   $t0,$t0,4            # ptr += 4
    addu    $v0,$v0,$t2          # sum += A[i]
    bne     $t0,$t1,array_sum_loop
    nop

array_sum_return:
    jr      $ra                  # 返回到 jal 的下一条有效地址
    nop                           # jr 的延迟槽

.end _start
