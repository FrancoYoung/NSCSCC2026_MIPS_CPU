.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：无符号数组极差 max(A) - min(A)（来源：P5724）
# 输入：$a0 = 数组首地址，$a1 = 元素个数
# 输出：0x80700000 = 极差。空数组时输出 0。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000

    jal     array_range
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

array_range:
    beq     $a1,$zero,range_empty
    nop
    addu    $t0,$a0,$zero
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0         # end
    lw      $t2,0($t0)          # min
    addiu   $t0,$t0,4           # 与首个 lw 成对
    addu    $t3,$t2,$zero       # max
    beq     $t0,$t1,range_done  # 只有一个元素
    nop

    # 分支的延迟槽提前计算 max 比较；它不依赖 min 比较的结果。
    .align  4
range_loop:
    lw      $t4,0($t0)
    addiu   $t0,$t0,4
    sltu    $t5,$t4,$t2
    bne     $t5,$zero,range_new_min
    sltu    $t6,$t3,$t4
range_check_max:
    beq     $t6,$zero,range_next
    nop
    addu    $t3,$t4,$zero
range_next:
    bne     $t0,$t1,range_loop
    nop
    beq     $zero,$zero,range_done
    nop
range_new_min:
    addu    $t2,$t4,$zero
    beq     $zero,$zero,range_check_max
    nop
range_done:
    subu    $v0,$t3,$t2
    jr      $ra
    nop
range_empty:
    addu    $v0,$zero,$zero
    jr      $ra
    nop

.end _start
