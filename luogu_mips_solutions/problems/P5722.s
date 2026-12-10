.set noreorder
.text
.globl _start
.ent _start

/* P5722: 【深基4.例11】数列求和 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero
    addu    $s1, $zero, $zero
    addu    $s2, $zero, $zero
1:
    beq     $s1, $s0, 2f
    nop
    addiu   $s1, $s1, 1
    addu    $s2, $s2, $s1
    j       1b
    nop
2:
    addu    $a0, $s2, $zero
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
