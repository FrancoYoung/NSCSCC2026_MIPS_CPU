.set noreorder
.text
.globl _start
.globl __start
.ent _start

# 模板：判定单个 uint32 是否为素数（来源：P5723）
# 输入：0x80400000 = 待判断的正整数 n
# 输出：0x80700000 = 1（素数）或 0（非素数）
#
# 注意：两操作数写法 divu $a0,$t2 会被 MTI 汇编器扩展出 CPU 未实现的 teq。
# 所以这里使用经过核对的原始 DIVU 编码：divu $zero,$a0,$t2。

__start:
_start:
    lui     $t0,0x8040
    lw      $a0,0($t0)
    jal     is_prime
    nop
    lui     $t0,0x8070
    sw      $v0,0($t0)

done:
    beq     $zero,$zero,done
    nop

# 输入 $a0=n；输出 $v0=0/1。
# 通过 q=n/d 判断 q<d 来避免 d*d 的 32 位乘法溢出。
# 除 2 外只尝试奇数除数，减少约一半最昂贵的 divu。
is_prime:
    addiu   $t0,$zero,2
    sltu    $t1,$a0,$t0
    bne     $t1,$zero,not_prime
    nop
    andi    $t1,$a0,1
    beq     $t1,$zero,prime_even
    nop
    addiu   $t2,$zero,3          # 奇数 n：d = 3, 5, 7, ...

    .align  4
prime_loop:
    .word   0x008a001b           # divu $zero,$a0,$t2
    mflo    $t3                  # q = n / d
    sltu    $t4,$t3,$t2          # q < d 等价于 d*d > n
    bne     $t4,$zero,prime
    nop
    mfhi    $t5                  # r = n % d
    beq     $t5,$zero,not_prime
    nop
    beq     $zero,$zero,prime_loop
    addiu   $t2,$t2,2
prime_even:
    beq     $a0,$t0,prime        # n == 2 才是偶数质数
    nop
    beq     $zero,$zero,not_prime
    nop
prime:
    addiu   $v0,$zero,1
    jr      $ra
    nop
not_prime:
    addu    $v0,$zero,$zero
    jr      $ra
    nop

.end _start
