.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：线性查找首个等于目标值的元素（来源：P5718 的线性扫描）
# 输入：$a0 = 数组首地址，$a1 = 元素个数，$a2 = 目标值
# 输出：0x80700000 = 首次下标；未找到时为 0xFFFFFFFF。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c
    ori     $a1,$a1,0x0000
    lui     $a2,0x0000          # 目标值；按题目修改
    ori     $a2,$a2,0x0000

    jal     find_first
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

find_first:
    addu    $t0,$a0,$zero       # ptr
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0         # end
    addu    $t2,$zero,$zero     # index
    beq     $a1,$zero,not_found
    nop

    # 先在 lw 后移动指针，既可双发射，也使比较不紧贴 load。
    .align  4
find_loop:
    lw      $t3,0($t0)
    addiu   $t0,$t0,4
    beq     $t3,$a2,find_return
    nop
    bne     $t0,$t1,find_loop
    addiu   $t2,$t2,1           # 未命中时才进入；最后一次递增结果不使用
    beq     $zero,$zero,not_found
    nop
find_return:
    addu    $v0,$t2,$zero
    jr      $ra
    nop
not_found:
    lui     $v0,0xffff
    ori     $v0,$v0,0xffff
    jr      $ra
    nop

.end _start
