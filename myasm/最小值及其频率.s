.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040  //初始地址
    lui    $t4,0x8070  //终点地址
    addiu  $t2,$zero,1 //设定最小数计数器初始值为1
    lw     $t1,0($t0)  //存储最小值
loop:
    addiu  $t0,$t0,4
    beq    $t0,$t4,end
    nop
    lw     $t3,0($t0)  //存储当前值
    sltu   $t5,$t3,$t1  //t5=1说明最小值更新
    bne    $t5,$zero,update 
    nop
    bne    $t1,$t3,loop //相等就+1
    nop
    addiu  $t2,$t2,1
    beq    $zero,$zero,loop
    nop
end:
    sw     $t1,0($t4)
    sw     $t2,4($t4)
done:
    beq    $zero,$zero,done
    nop
update:
    addiu  $t1,$t3,0  //t1=t3
    addiu  $t2,$zero,1 //设定最小数计数器初始值为1
    beq    $zero,$zero,loop
    nop