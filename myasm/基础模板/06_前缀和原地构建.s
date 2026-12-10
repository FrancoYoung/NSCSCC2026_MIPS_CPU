.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：原地构建前缀和（来源：P5722）
# 输入：$a0 = uint32 数组首地址，$a1 = 元素个数
# 输出：数组原地变为前缀和；0x80700000 = 最后一个前缀和。
# 空数组时结果为 0。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000

    jal     prefix_sum_in_place
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

prefix_sum_in_place:
    addu    $t0,$a0,$zero       # ptr
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0         # end
    addu    $v0,$zero,$zero     # running sum
    beq     $a1,$zero,prefix_return
    nop

    # lw + ptr += 4 可双发射；把本次 sw 放到循环分支延迟槽。
    .align  4
prefix_loop:
    lw      $t2,0($t0)
    addiu   $t0,$t0,4
    addu    $v0,$v0,$t2
    bne     $t0,$t1,prefix_loop
    sw      $v0,-4($t0)         # 跳转或退出均需写回当前元素
prefix_return:
    jr      $ra
    nop

.end _start
