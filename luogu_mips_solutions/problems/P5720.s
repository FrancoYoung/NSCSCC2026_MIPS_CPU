.set noreorder
.text
.globl _start
.ent _start

/* P5720: 【深基4.例4】一尺之棰 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero
    addiu   $s1, $zero, 1             /* day 1 */
    addiu   $t0, $zero, 1
1:
    beq     $s0, $t0, 2f
    nop
    srl     $s0, $s0, 1
    addiu   $s1, $s1, 1
    j       1b
    nop
2:
    addu    $a0, $s1, $zero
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
