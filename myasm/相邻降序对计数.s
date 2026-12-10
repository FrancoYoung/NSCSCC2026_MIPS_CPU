.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040  //初始地址
    lui    $t4,0x8070  //终点地址
    lw     $t1,0($t0)  //t1存储前数
    addiu  $t3,$zero,0 //t3存储count
loop:
    addiu  $t0,$t0,4
    beq    $t0,$t4,end
    nop
    lw     $t2,0($t0)  //t2存储后数
    sltu   $t5,$t2,$t1
    addu   $t3,$t3,$t5
    addiu  $t1,$t2,0
    beq    $zero,$zero,loop
    nop
end:
    sw     $t3,0($t4)
done:
    beq    $zero,$zero,done
    nop