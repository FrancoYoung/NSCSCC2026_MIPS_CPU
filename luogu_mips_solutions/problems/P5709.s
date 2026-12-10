.set noreorder
.text
.globl _start
.ent _start

/* P5709: 【深基2.习6】Apples Prologue / 苹果和虫子 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int                 /* m */
    nop
    addu    $s0, $v0, $zero
    jal     read_int                 /* t */
    nop
    addu    $s1, $v0, $zero
    jal     read_int                 /* s */
    nop
    addu    $s2, $v0, $zero

    beq     $s1, $zero, no_eaten
    nop
    addu    $t0, $s2, $s1            /* ceil(s / t) = (s+t-1)/t */
    addiu   $t0, $t0, -1
    /* Raw divu $zero,$t0,$s1.  Avoid the assembler's TEQ insertion. */
    .word   0x0111001b
    mflo    $t1
    slt     $t2, $t1, $s0
    beq     $t2, $zero, no_eaten
    nop
    subu    $a0, $s0, $t1
    j       output
    nop
no_eaten:
    addu    $a0, $zero, $zero
output:
    jal     print_int
    nop
    jal     print_newline
    nop
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop
.end _start

#include "runtime.inc"
