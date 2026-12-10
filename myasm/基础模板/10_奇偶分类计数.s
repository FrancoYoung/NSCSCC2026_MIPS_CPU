.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：数组奇偶分类计数（来源：P5719 的分类统计结构）
# 输入：$a0 = 数组首地址，$a1 = 元素个数
# 输出：0x80700000 = 偶数个数；0x80700004 = 奇数个数。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000

    jal     count_even_odd
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)
    sw      $v1,4($t0)

done:
    beq     $zero,$zero,done
    nop

count_even_odd:
    addu    $t0,$a0,$zero
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0          # end
    addu    $v0,$zero,$zero      # even count
    addu    $v1,$zero,$zero      # odd count
    beq     $a1,$zero,parity_return
    nop

    # 无数据相关分支：odd += bit0，even += 1 - bit0。
    .align  4
parity_loop:
    lw      $t2,0($t0)
    addiu   $t0,$t0,4
    andi    $t3,$t2,1
    addiu   $v0,$v0,1
    addu    $v1,$v1,$t3
    subu    $v0,$v0,$t3
    bne     $t0,$t1,parity_loop
    nop
parity_return:
    jr      $ra
    nop

.end _start
