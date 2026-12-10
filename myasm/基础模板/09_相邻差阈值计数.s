.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：已排序无符号数组的相邻差阈值计数
# 输入：$a0 = 升序数组首地址，$a1 = 元素个数，$a2 = 阈值 K
# 输出：0x80700000 = 满足 A[i] - A[i-1] < K 的相邻对数。
# N < 2 时输出 0。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000
    lui     $a2,0x0000          # K；按题目修改
    ori     $a2,$a2,0x0003

    jal     count_small_gaps
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

count_small_gaps:
    addiu   $t0,$zero,2
    sltu    $t1,$a1,$t0
    bne     $t1,$zero,gaps_return_zero
    nop
    addiu   $t0,$a0,4            # ptr = &A[1]
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0          # end
    lw      $t2,0($a0)           # prev = A[0]
    addu    $v0,$zero,$zero

    # 每轮只读一个新元素；prev 放在分支延迟槽更新。
    .align  4
gaps_loop:
    lw      $t3,0($t0)
    addiu   $t0,$t0,4
    subu    $t4,$t3,$t2
    sltu    $t5,$t4,$a2
    addu    $v0,$v0,$t5
    bne     $t0,$t1,gaps_loop
    addu    $t2,$t3,$zero        # 最后一次更新虽不再使用，仍然安全
    jr      $ra
    nop
gaps_return_zero:
    addu    $v0,$zero,$zero
    jr      $ra
    nop

.end _start
