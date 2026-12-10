.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040  //初始地址
    lui    $t1,0x8050  //结尾地址
    lui    $t2,0x8070  //写入地址
    ori    $t2,$t2,0x000C
    lw     $t3,0($t0)  //前数
    addiu  $t6,$zero,0 //跌幅存储
    addiu  $t8,$t0,0   //A[i-1]存储
loop:
    addiu  $t0,$t0,4
    beq    $t0,$t1,end
    nop
    lw     $t4,0($t0)  //后数
    sltu   $t5,$t4,$t3   //中间变量，可重复用
    bne    $t5,$zero,next
    nop
    beq    $zero,$zero,loop
    addiu  $t3,$t4,0
next:
    subu   $t7,$t3,$t4
    sltu   $t5,$t6,$t7
    bne    $t5,$zero,update
    nop
    beq    $zero,$zero,loop
    addiu  $t3,$t4,0
update:
    addiu  $t6,$t7,0
    addiu  $t8,$t0,0
    beq    $zero,$zero,loop
    addiu  $t3,$t4,0
end:
    sw     $t8,0($t2)
done:
    beq    $zero,$zero,done
    nop
.end _start


