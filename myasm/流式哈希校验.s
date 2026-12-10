.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040  //初始地址
    lui    $t4,0x8070  //终点地址
    lui    $t1,0x1357  
    ori    $t1,$t1,0x9BDF //构造h
loop:
    lw     $t2,0($t0)  //存a[i]
    sll    $t5,$t1,5
    addu   $t1,$t1,$t5
    xor    $t1,$t1,$t2
    addiu  $t0,$t0,4
    beq    $t0,$t4,end
    nop
    beq    $zero,$zero,loop
    nop
end:
    sw     $t1,0($t4)
done:
    beq   $zero,$zero,done
    nop