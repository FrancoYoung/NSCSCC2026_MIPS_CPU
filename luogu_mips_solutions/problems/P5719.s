.set noreorder
.text
.globl _start
.ent _start

/* P5719: 【深基4.例3】分类平均 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* n */
    jal     read_int
    nop
    addu    $s1, $v0, $zero          /* k */
    addu    $s2, $zero, $zero        /* i */
    addu    $s3, $zero, $zero        /* sum A */
    addu    $s4, $zero, $zero        /* count A */
    addu    $s5, $zero, $zero        /* sum B */
    addu    $s6, $zero, $zero        /* count B */
1:
    beq     $s2, $s0, 4f
    nop
    addiu   $s2, $s2, 1
    /* Raw divu $zero,$s2,$s1. */
    .word   0x0251001b
    mfhi    $t0
    bne     $t0, $zero, 2f
    nop
    addu    $s3, $s3, $s2
    addiu   $s4, $s4, 1
    j       1b
    nop
2:
    addu    $s5, $s5, $s2
    addiu   $s6, $s6, 1
    j       1b
    nop
4:
    addu    $a0, $s3, $zero
    addu    $a1, $s4, $zero
    jal     print_fixed1
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addu    $a0, $s5, $zero
    addu    $a1, $s6, $zero
    jal     print_fixed1
    nop
    jal     print_newline
    nop
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop

/* a0=sum, a1=count.  Output the non-negative quotient to one rounded digit. */
print_fixed1:
    addiu   $sp, $sp, -16
    sw      $ra, 12($sp)
    sw      $s0, 8($sp)
    sw      $s1, 4($sp)
    addu    $s0, $a0, $zero
    addu    $s1, $a1, $zero
    addiu   $t0, $zero, 10
    mul     $s0, $s0, $t0            /* sum * 10 */
    srl     $t1, $s1, 1              /* count / 2: rounding offset */
    addu    $s0, $s0, $t1
    /* Raw divu $zero,$s0,$s1. */
    .word   0x0211001b
    mflo    $s0                       /* rounded tenths */
    addiu   $t0, $zero, 10
    /* Raw divu $zero,$s0,$t0. */
    .word   0x0208001b
    mflo    $a0
    mfhi    $s1
    jal     print_int
    nop
    addiu   $a0, $zero, 46
    jal     putchar
    nop
    addiu   $a0, $s1, 48
    jal     putchar
    nop
    lw      $s1, 4($sp)
    lw      $s0, 8($sp)
    lw      $ra, 12($sp)
    addiu   $sp, $sp, 16
    jr      $ra
    nop
.end _start

#include "runtime.inc"
