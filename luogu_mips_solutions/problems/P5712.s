.set noreorder
.text
.globl _start
.ent _start

/* P5712: 【深基3.例4】Apples */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero
    /* "Today, I ate " */
    addiu   $a0, $zero, 84
    jal     putchar
    nop
    addiu   $a0, $zero, 111
    jal     putchar
    nop
    addiu   $a0, $zero, 100
    jal     putchar
    nop
    addiu   $a0, $zero, 97
    jal     putchar
    nop
    addiu   $a0, $zero, 121
    jal     putchar
    nop
    addiu   $a0, $zero, 44
    jal     putchar
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addiu   $a0, $zero, 73
    jal     putchar
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addiu   $a0, $zero, 97
    jal     putchar
    nop
    addiu   $a0, $zero, 116
    jal     putchar
    nop
    addiu   $a0, $zero, 101
    jal     putchar
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addu    $a0, $s0, $zero
    jal     print_int
    nop
    addiu   $t0, $zero, 1
    beq     $s0, $t0, singular
    nop
singular:
    /* " apple.\n" */
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addiu   $a0, $zero, 97
    jal     putchar
    nop
    addiu   $a0, $zero, 112
    jal     putchar
    nop
    jal     putchar
    nop
    addiu   $a0, $zero, 108
    jal     putchar
    nop
    addiu   $a0, $zero, 101
    jal     putchar
    nop
    addiu   $t0, $zero, 1
    beq     $s0, $t0, period
    nop
    addiu   $a0, $zero, 115        /* plural 's' */
    jal     putchar
    nop
period:
    addiu   $a0, $zero, 46
    jal     putchar
    nop
    jal     print_newline
    nop
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop
.end _start

#include "runtime.inc"
