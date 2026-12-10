.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：无符号数组最大值及首次下标（来源：P5718、P5724）
# 输入：$a0 = 数组首地址，$a1 = 元素个数
# 输出：0x80700000 = 最大值；0x80700004 = 首次下标（从 0 开始）
# 空数组时两个输出均为 0。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000

    jal     max_and_first_index
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)
    sw      $v1,4($t0)

done:
    beq     $zero,$zero,done
    nop

max_and_first_index:
    beq     $a1,$zero,max_empty
    nop
    addu    $t0,$a0,$zero
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0         # end
    lw      $v0,0($t0)          # max = A[0]
    addiu   $t0,$t0,4           # 与首个 lw 成对
    addu    $v1,$zero,$zero     # first index = 0
    addiu   $t2,$zero,1         # current index
    beq     $t0,$t1,max_return  # 只有一个元素
    nop

    # 热循环：lw + ptr += 4 可双发射；下标递增放在循环分支延迟槽。
    .align  4
max_loop:
    lw      $t3,0($t0)
    addiu   $t0,$t0,4
    sltu    $t4,$v0,$t3
    beq     $t4,$zero,max_next
    nop
    addu    $v0,$t3,$zero
    addu    $v1,$t2,$zero
max_next:
    bne     $t0,$t1,max_loop
    addiu   $t2,$t2,1           # 最后一次递增结果不再使用，仍然安全
    beq     $zero,$zero,max_return
    nop
max_empty:
    addu    $v0,$zero,$zero
    addu    $v1,$zero,$zero
max_return:
    jr      $ra
    nop

.end _start
