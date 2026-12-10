.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040  //初始地址
    lui    $t4,0x8070  //终点地址
    lw     $t1,0($t0)  //固定第一个数的值
    lui    $t5,0xFFFF  //构造0xFFFF0000
    and    $t1,$t1,$t5
    addiu  $t2,$zero,1 //设定计数器初始值为1
loop:
    addiu  $t0,$t0,4
    beq    $t0,$t4,end
    nop
    lw     $t3,0($t0)  //存储当前值
    and    $t3,$t3,$t5
    bne    $t1,$t3,loop //相等就+1
    nop
    addiu  $t2,$t2,1
    beq    $zero,$zero,loop
    nop
end:
    sw    $t2,0($t4)
done:
    beq   $zero,$zero,done
    nop