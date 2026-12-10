.set noreorder
.set noat
.globl __start
.section text

__start:
.text
    lui    $t0,0x8020  //初始地址
    lui    $t1,0x8040  //结尾地址
    lui    $t2,0x8040  //写入地址
    addi   $a0,$zero,32
loop:
    beq    $t0,$t1,end
    nop
    lw     $t3,0($t0)  //lhs
    addiu  $t0,$t0,4
    lw     $t4,0($t0)  //rhs
    addi   $t9,$zero,0 //计数器
    addi   $t6,$zero,0 //sum中间变量
    xor    $t5,$t3,$t4
loop2:
    beq    $t9,$a0,write
    andi   $t7,$t5,1
    beq    $t7,$zero,next
    addi   $t6,$t6,1
    addi   $t6,$t6,-2
next:
    srl    $t5,$t5,1
    beq    $zero,$zero,loop2
    addi   $t9,$t9,1  //计数器自增
write:
    sw     $t6,0($t2)
    addiu  $t2,$t2,4
    beq    $zero,$zero,loop
    addiu  $t0,$t0,4
end:
    jr     $ra
    nop


