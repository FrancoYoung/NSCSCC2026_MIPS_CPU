.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：二维矩阵求和（来源：P5729 的行列双重循环）
# 输入：$a0 = 行优先连续存储的 uint32 矩阵首地址
#       $a1 = 行数 rows，$a2 = 列数 cols
# 输出：0x80700000 = 全部 rows * cols 个元素之和（32 位自然溢出）

__start:
_start:
    lui     $a0,0x8040          # 矩阵首地址
    ori     $a0,$a0,0x0000
    addiu   $a1,$zero,0          # rows；按题目修改
    addiu   $a2,$zero,0          # cols；按题目修改

    jal     matrix_sum
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

matrix_sum:
    beq     $a1,$zero,matrix_return
    nop
    beq     $a2,$zero,matrix_return
    nop

    # 行优先连续矩阵可直接按 rows * cols 线性扫描，省去每行的控制开销。
    mul     $t1,$a1,$a2          # total element count
    sll     $t1,$t1,2
    addu    $t1,$t1,$a0          # end address
    addu    $t0,$a0,$zero        # current pointer
    addu    $v0,$zero,$zero

    .align  4
matrix_loop:
    lw      $t3,0($t0)
    addiu   $t0,$t0,4
    addu    $v0,$v0,$t3
    bne     $t0,$t1,matrix_loop
    nop
matrix_return:
    jr      $ra
    nop

.end _start
