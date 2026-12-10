.set noreorder
.text
.globl _start
.ent _start

_start:
    lui     $t0,0x8040          # t0 = 当前 A[i] 地址
    lui     $t1,0x8050          # t1 = 结束地址（排他）
    lui     $t2,0x8070
    ori     $t2,$t2,0x000C

    lw      $t3,0($t0)          # prev = A[0]
    addiu   $t0,$t0,4           # t0 = &A[1]
    addu    $t6,$zero,$zero     # max_drop = 0
    addiu   $t8,$t0,-4          # 默认结果 = &A[0]

    .align  4
loop:
    lw      $t4,0($t0)          # curr = A[i]
    addiu   $t0,$t0,4           # t0 = &A[i + 1]；可与 lw 双发射

    sltu    $t5,$t4,$t3         # curr < prev ?
    beq     $t5,$zero,loop_tail
    subu    $t7,$t3,$t4         # 延迟槽：即使不下降也可算，结果不会使用

    sltu    $t5,$t6,$t7         # max_drop < current_drop ?
    beq     $t5,$zero,loop_tail
    nop

    addu    $t6,$t7,$zero       # 更新最大跌幅
    addiu   $t8,$t0,-4          # t0 已前移，所以当前 A[i] 地址是 t0 - 4

loop_tail:
    bne     $t0,$t1,loop        # 向后分支，符合 BTFNT 预测
    addu    $t3,$t4,$zero       # 延迟槽：无论退出与否，prev 都应变为 curr

    sw      $t8,0($t2)
done:
    beq    $zero,$zero,done
    nop
.end _start