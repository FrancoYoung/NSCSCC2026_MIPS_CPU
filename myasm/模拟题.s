.set noreorder
.text
.globl _start
.ent _start

_start:
    lui    $t0,0x8040
    lui    $t1,0x8070
    lw     $t2,0($t0)  //n
    addiu  $t2,$t2,1
    addiu  $t3,$zero,0  //i
    addiu  $t4,$zero,0 //sum
loop:
    addiu  $t3,$t3,1
    beq    $t3,t2,end
    addiu  $t6,$t3,0
loop2:
    beq    $t6,$zero,loop
    nop
    andi   $t5,$t6,1
    addu   $t4,$t4,$t5
    srl    $t6,$t6,1
    beq    $zero,$zero,loop2
    nop
end:
    sw     $t4,0($t1)
done:
    beq    $zero,$zero,done
    nop
.end _start