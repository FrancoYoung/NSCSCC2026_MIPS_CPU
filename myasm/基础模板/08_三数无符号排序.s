.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：三个 uint32 的无符号升序排序（来源：P5715）
# 输入：0x80400000、0x80400004、0x80400008 三个数
# 输出：三个位置被原地改为无符号升序。
# 三数比较交换没有热点循环；三个 lw / sw 共享数据端口，不能强行并发。

__start:
_start:
    lui     $t0,0x8040
    lw      $t1,0($t0)          # a
    lw      $t2,4($t0)          # b
    lw      $t3,8($t0)          # c

    # 比较交换 (a, b)
    sltu    $t4,$t2,$t1
    beq     $t4,$zero,first_done
    nop
    addu    $t5,$t1,$zero
    addu    $t1,$t2,$zero
    addu    $t2,$t5,$zero
first_done:
    # 比较交换 (b, c)
    sltu    $t4,$t3,$t2
    beq     $t4,$zero,second_done
    nop
    addu    $t5,$t2,$zero
    addu    $t2,$t3,$zero
    addu    $t3,$t5,$zero
second_done:
    # 再比较交换 (a, b)，三数即有序。
    sltu    $t4,$t2,$t1
    beq     $t4,$zero,store_three
    nop
    addu    $t5,$t1,$zero
    addu    $t1,$t2,$zero
    addu    $t2,$t5,$zero
store_three:
    sw      $t1,0($t0)
    sw      $t2,4($t0)
    sw      $t3,8($t0)

done:
    beq     $zero,$zero,done
    nop

.end _start
