.set noreorder
.text
.globl _start
.globl __start
.globl heap_sort
.ent _start

# 可复用的无符号 uint32 原地升序排序模板（堆排序）
#
# 使用方法：只修改 _start 中设置 $a0、$a1 的四行。
#   $a0 = 数组首地址
#   $a1 = uint32 元素个数（不是字节数）
#
# heap_sort 的调用约定：
#   输入：$a0 = 数组首地址，$a1 = 元素个数
#   输出：数组原地按无符号升序排列
#   会改写：$a0、$a1、$t0~$t8、$s0、$s1、$s2、$s4

__start:
_start:
    # ===== 决赛时只需按题目修改这四行 =====
    lui     $a0,0x8040          # 数组首地址高 16 位
    ori     $a0,$a0,0x0000      # 数组首地址低 16 位
    lui     $a1,0x000c          # 元素个数高 16 位
    ori     $a1,$a1,0x0000      # 元素个数低 16 位
    # ======================================

    jal     heap_sort
    nop

done:
    beq     $zero,$zero,done
    nop


# heap_sort($a0=base, $a1=count)
# 原地最大堆排序，排序结果为无符号升序。
heap_sort:
    addu    $s0,$a0,$zero       # s0 = base
    addu    $s1,$a1,$zero       # s1 = 当前堆大小
    addu    $s4,$ra,$zero       # 本函数会 jal，因此保存调用者返回地址

    # 空数组和单元素数组无需处理。
    beq     $s1,$zero,heap_sort_return
    nop
    addiu   $t0,$zero,1
    beq     $s1,$t0,heap_sort_return
    nop

    # 建立最大堆：最后一个非叶结点为 count/2 - 1。
    srl     $s2,$s1,1
    addiu   $s2,$s2,-1

# 两个 jal 之间的热路径按 16B 对齐，保留相邻独立 ALU 的双发射机会。
    .align  4
build_heap:
    addu    $a0,$s2,$zero       # root index
    addu    $a1,$s1,$zero       # heap size
    jal     sift_down
    nop
    beq     $s2,$zero,heap_ready
    nop
    addiu   $s2,$s2,-1
    beq     $zero,$zero,build_heap
    nop

    # A[0] 是最大值；放到当前堆的最后，然后恢复最大堆。
heap_ready:
# 每轮要访问堆根和末尾，主要受访存限制；保持循环入口对齐。
    .align  4
sort_loop:
    addiu   $t0,$zero,1
    beq     $s1,$t0,heap_sort_return
    nop

    addiu   $t1,$s1,-1          # 最后一个有效下标
    sll     $t2,$t1,2
    addu    $t2,$t2,$s0         # &A[heap_size - 1]
    lw      $t3,0($s0)
    lw      $t4,0($t2)
    sw      $t4,0($s0)
    sw      $t3,0($t2)

    addiu   $s1,$s1,-1
    addu    $a0,$zero,$zero     # 从根结点重新下滤
    addu    $a1,$s1,$zero
    jal     sift_down
    nop
    beq     $zero,$zero,sort_loop
    nop

heap_sort_return:
    addu    $ra,$s4,$zero
    jr      $ra
    nop


# sift_down($a0=root_index, $a1=heap_size)
# 在 [0, heap_size) 内向下调整根结点，维护最大堆。
# $s0 必须保存数组基址。
sift_down:
    addu    $t0,$a0,$zero       # t0 = root index

# 最常执行的堆下滤循环入口按 16B 对齐。
    .align  4
sift_down_loop:
    sll     $t1,$t0,1
    addiu   $t1,$t1,1           # left = 2 * root + 1
    sltu    $t2,$t1,$a1
    beq     $t2,$zero,sift_down_return  # 没有左孩子
    nop

    addu    $t3,$t1,$zero       # child，默认选择左孩子
    addiu   $t4,$t1,1           # right = left + 1
    sltu    $t2,$t4,$a1
    beq     $t2,$zero,child_selected     # 没有右孩子
    nop

    # 在两个孩子中选择无符号值更大的一个。
    sll     $t5,$t1,2
    addu    $t5,$t5,$s0
    lw      $t6,0($t5)          # A[left]
    sll     $t7,$t4,2
    addu    $t7,$t7,$s0
    lw      $t8,0($t7)          # A[right]
    sltu    $t2,$t6,$t8
    beq     $t2,$zero,child_selected
    nop
    addu    $t3,$t4,$zero

child_selected:
    # root 不小于较大孩子时，最大堆已恢复。
    sll     $t5,$t0,2
    addu    $t5,$t5,$s0
    lw      $t6,0($t5)          # A[root]
    sll     $t7,$t3,2
    addu    $t7,$t7,$s0
    lw      $t8,0($t7)          # A[child]
    sltu    $t2,$t6,$t8
    beq     $t2,$zero,sift_down_return
    nop

    sw      $t8,0($t5)
    sw      $t6,0($t7)
    addu    $t0,$t3,$zero       # 继续下滤到 child
    beq     $zero,$zero,sift_down_loop
    nop

sift_down_return:
    jr      $ra
    nop

.end _start
