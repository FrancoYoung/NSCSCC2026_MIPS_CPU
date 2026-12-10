.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：数组求和（来源：P5722、P1001）
# 输入：$a0 = uint32 数组首地址，$a1 = 元素个数
# 输出：0x80700000 = 所有元素之和（按 32 位自然溢出）

__start:
_start:
    lui     $a0,0x8040          # 数组首地址；按题目修改
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c          # 元素个数；按题目修改
    ori     $a1,$a1,0x0000

    jal     array_sum
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

array_sum:
    addu    $t0,$a0,$zero       # ptr
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0         # end = base + count * 4
    addu    $v0,$zero,$zero
    beq     $a1,$zero,sum_return
    nop

    # 热循环：lw + 指针更新可双发射；用向后 bne 结束循环。
    .align  4
sum_loop:
    lw      $t2,0($t0)
    addiu   $t0,$t0,4
    addu    $v0,$v0,$t2
    bne     $t0,$t1,sum_loop
    nop
sum_return:
    jr      $ra
    nop

.end _start
