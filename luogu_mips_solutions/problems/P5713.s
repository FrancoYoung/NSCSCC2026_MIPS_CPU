.set noreorder
.text
.globl _start
.ent _start

/* P5713: 【深基3.例5】洛谷团队系统 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addiu   $t0, $zero, 6
    slt     $t1, $v0, $t0            /* 5n < 3n+11 exactly when n <= 5 */
    beq     $t1, $zero, luogu
    nop
    addiu   $a0, $zero, 76          /* Local */
    jal     putchar
    nop
    addiu   $a0, $zero, 111
    jal     putchar
    nop
    addiu   $a0, $zero, 99
    jal     putchar
    nop
    addiu   $a0, $zero, 97
    jal     putchar
    nop
    addiu   $a0, $zero, 108
    jal     putchar
    nop
    j       newline
    nop
luogu:
    addiu   $a0, $zero, 76          /* Luogu */
    jal     putchar
    nop
    addiu   $a0, $zero, 117
    jal     putchar
    nop
    addiu   $a0, $zero, 111
    jal     putchar
    nop
    addiu   $a0, $zero, 103
    jal     putchar
    nop
    addiu   $a0, $zero, 117
    jal     putchar
    nop
newline:
    jal     print_newline
    nop
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop
.end _start

#include "runtime.inc"
