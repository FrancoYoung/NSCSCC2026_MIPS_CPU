.set noreorder
.text
.globl _start
.ent _start

/* P5724: 【深基4.习5】求极差 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero
    jal     read_int
    nop
    addu    $s1, $v0, $zero          /* minimum */
    addu    $s2, $v0, $zero          /* maximum */
    addiu   $s0, $s0, -1
1:
    beq     $s0, $zero, 4f
    nop
    jal     read_int
    nop
    slt     $t0, $v0, $s1
    beq     $t0, $zero, 2f
    nop
    addu    $s1, $v0, $zero
2:
    slt     $t0, $s2, $v0
    beq     $t0, $zero, 3f
    nop
    addu    $s2, $v0, $zero
3:
    addiu   $s0, $s0, -1
    j       1b
    nop
4:
    subu    $a0, $s2, $s1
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
