.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：统计满足 A[i] == A[j] 的无序下标对数（来源：P5728 双重循环）
# 输入：$a0 = 数组首地址，$a1 = 元素个数
# 输出：0x80700000 = 满足 i < j 且 A[i] == A[j] 的对数。
# 这是 O(N^2) 模板，仅适合 N 较小时使用。

__start:
_start:
    lui     $a0,0x8040
    ori     $a0,$a0,0x0000
    lui     $a1,0x000c          # N 较大时请勿保留此默认值
    ori     $a1,$a1,0x0000

    jal     count_equal_pairs
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

count_equal_pairs:
    addiu   $t0,$zero,2
    sltu    $t1,$a1,$t0
    bne     $t1,$zero,pairs_return_zero
    nop
    addu    $t0,$a0,$zero        # i pointer
    sll     $t1,$a1,2
    addu    $t1,$t1,$a0          # end
    addiu   $t6,$t1,-8           # 最后一个需要处理的 i = end - 8
    addu    $v0,$zero,$zero

    # 内层不按相等/不等分支：xor 后归一化为 0/1，避免随机数据的分支预测失败。
    .align  4
pair_outer:
    lw      $t2,0($t0)           # A[i]
    addiu   $t3,$t0,4             # j pointer = i + 1；可与 lw 成对
    .align  4
pair_inner:
    lw      $t4,0($t3)
    addiu   $t3,$t3,4
    xor     $t5,$t2,$t4
    sltu    $t5,$zero,$t5         # 0: 相等；1: 不等
    xori    $t5,$t5,1             # 1: 相等；0: 不等
    addu    $v0,$v0,$t5
    bne     $t3,$t1,pair_inner
    nop

    # i 尚未到最后一个外层下标时回跳；地址更新填入分支延迟槽。
    bne     $t0,$t6,pair_outer
    addiu   $t0,$t0,4
    beq     $zero,$zero,pairs_return
    nop
pairs_return_zero:
    addu    $v0,$zero,$zero
pairs_return:
    jr      $ra
    nop

.end _start
