.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：uint32 数组原地反转（来源：P5705 的反转思路）
# 输入：$a0 = 数组首地址，$a1 = 元素个数
# 输出：数组本身被原地反转；不额外写结果。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000

    jal     reverse_in_place
    nop

done:
    beq     $zero,$zero,done
    nop

reverse_in_place:
    addiu   $t0,$zero,2
    sltu    $t1,$a1,$t0          # count < 2 时直接返回
    bne     $t1,$zero,reverse_return
    nop
    addu    $t0,$a0,$zero        # left pointer
    addiu   $t1,$a1,-1
    sll     $t1,$t1,2
    addu    $t1,$t1,$a0          # right pointer

    # count >= 2 时首次必可交换；之后在循环尾判断下一次是否继续。
    .align  4
reverse_loop:
    lw      $t3,0($t0)
    lw      $t4,0($t1)
    sw      $t4,0($t0)           # 与紧邻 lw $t4 形成 lw -> sw 转发融合
    sw      $t3,0($t1)
    addiu   $t0,$t0,4
    addiu   $t1,$t1,-4
    sltu    $t2,$t0,$t1          # left < right ?
    bne     $t2,$zero,reverse_loop
    nop
reverse_return:
    jr      $ra
    nop

.end _start
