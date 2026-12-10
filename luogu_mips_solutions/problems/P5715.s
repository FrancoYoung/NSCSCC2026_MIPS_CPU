.set noreorder
.text
.globl _start
.ent _start

/* P5715: 【深基3.例8】三位数排序 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero
    jal     read_int
    nop
    addu    $s1, $v0, $zero
    jal     read_int
    nop
    addu    $s2, $v0, $zero

    slt     $t0, $s1, $s0
    beq     $t0, $zero, 1f
    nop
    addu    $t1, $s0, $zero
    addu    $s0, $s1, $zero
    addu    $s1, $t1, $zero
1:
    slt     $t0, $s2, $s1
    beq     $t0, $zero, 2f
    nop
    addu    $t1, $s1, $zero
    addu    $s1, $s2, $zero
    addu    $s2, $t1, $zero
2:
    slt     $t0, $s1, $s0
    beq     $t0, $zero, 3f
    nop
    addu    $t1, $s0, $zero
    addu    $s0, $s1, $zero
    addu    $s1, $t1, $zero
3:
    addu    $a0, $s0, $zero
    jal     print_int
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addu    $a0, $s1, $zero
    jal     print_int
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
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
