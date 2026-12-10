.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040  //数组A首地址
    lui    $t1,0x8050  //数组A末地址
    lui    $t8,0x8070  //写入地址
    ori    $t8,$t8,0x000C
    addiu  $t2,$zero,0 // s
    addiu  $t3,$zero,0 // t
    addiu  $t4,$t0,0   //a

    lw     $t5,0($t0) //A[i-1]
loop:
    addiu  $t0,$t0,4
    beq    $t0,$t1,end
    nop
    lw     $t6,0($t0)  //A[i]
    sltu   $t7,$t6,$t5
    bne    $t7,$zero,next
    nop
    addiu  $t5,$t6,0
    beq    $zero,$zero,loop
    nop
next:
    subu   $t7,$t5,$t6
    addiu  $t5,$t6,0
    addiu  $t3,$t7,0
    sltu   $t7,$t2,$t3
    bne    $t7,$zero,next2
    nop
    beq    $zero,$zero,loop
    nop
next2:
    addiu  $t2,$t3,0
    addiu  $t4,$t0,0
    beq    $zero,$zero,loop
    nop
end:
    sw     $t4,0($t8)

done:
    beq    $zero,$zero,done
    nop
.end _start