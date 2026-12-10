.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：无符号数组最小值及出现次数（来源：P5718）
# 输入：$a0 = 数组首地址，$a1 = 元素个数
# 输出：0x80700000 = 最小值；0x80700004 = 最小值出现次数
# 空数组时两个输出均为 0。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000

    jal     min_and_count
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)
    sw      $v1,4($t0)

done:
    beq     $zero,$zero,done
    nop

min_and_count:
    beq     $a1,$zero,min_empty
    nop
    addu    $t0,$a0,$zero
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0         # end
    lw      $v0,0($t0)          # min = A[0]
    addiu   $t0,$t0,4           # 与首个 lw 成对
    addiu   $v1,$zero,1         # count = 1
    beq     $t0,$t1,min_return  # 只有一个元素
    nop

    # 热循环：读数组与 ptr += 4 成对；循环末尾是向后分支。
    .align  4
min_loop:
    lw      $t2,0($t0)
    addiu   $t0,$t0,4
    sltu    $t3,$t2,$v0
    bne     $t3,$zero,min_update
    nop
    bne     $t2,$v0,min_next
    nop
    beq     $zero,$zero,min_next
    addiu   $v1,$v1,1           # 仅相等时计数；作为跳转延迟槽
min_update:
    addu    $v0,$t2,$zero
    addiu   $v1,$zero,1
min_next:
    bne     $t0,$t1,min_loop
    nop
    beq     $zero,$zero,min_return
    nop
min_empty:
    addu    $v0,$zero,$zero
    addu    $v1,$zero,$zero
min_return:
    jr      $ra
    nop

.end _start
