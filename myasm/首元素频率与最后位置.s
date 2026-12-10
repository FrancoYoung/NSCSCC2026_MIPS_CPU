.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040  //初始地址
    lui    $t4,0x8070  //终点地址
    lw     $t1,0($t0)  //固定第一个数的值
    addiu  $t2,$zero,1 //设定计数器初始值为1
    addiu  $t5,$zero,0 //下标i
    addiu  $t6,$zero,0 //last
loop:
    addiu  $t0,$t0,4
    beq    $t0,$t4,end
    addiu  $t5,$t5,1  //i++
    lw     $t3,0($t0)  //存储当前值
    bne    $t1,$t3,loop //相等就+1
    nop
    addiu  $t2,$t2,1
    addiu  $t6,$t5,0
    beq    $zero,$zero,loop
    nop
end:
    sw    $t2,0($t4)
    sw    $t6,4($t4)
done:
    beq   $zero,$zero,done
    nop