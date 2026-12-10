.set noreorder
.text
.globl _start
.ent _start

/* P5731: 【深基5.习6】蛇形方阵 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -512           /* 9 * 9 words plus call frame room */
    sw      $ra, 508($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* n */
    addu    $s1, $zero, $zero         /* top */
    addiu   $s2, $s0, -1             /* bottom */
    addu    $s3, $zero, $zero         /* left */
    addiu   $s4, $s0, -1             /* right */
    addiu   $s5, $zero, 1             /* next value */

/* Fill one clockwise ring per iteration. */
1:
    slt     $t0, $s2, $s1
    bne     $t0, $zero, 13f
    nop
    addu    $s6, $s3, $zero           /* top edge: col left..right */
2:
    slt     $t0, $s4, $s6
    bne     $t0, $zero, 3f
    nop
    mul     $t1, $s1, $s0
    addu    $t1, $t1, $s6
    sll     $t1, $t1, 2
    addu    $t1, $t1, $sp
    sw      $s5, 0($t1)
    addiu   $s5, $s5, 1
    addiu   $s6, $s6, 1
    j       2b
    nop
3:
    addiu   $s1, $s1, 1
    addu    $s6, $s1, $zero           /* right edge: row top..bottom */
4:
    slt     $t0, $s2, $s6
    bne     $t0, $zero, 5f
    nop
    mul     $t1, $s6, $s0
    addu    $t1, $t1, $s4
    sll     $t1, $t1, 2
    addu    $t1, $t1, $sp
    sw      $s5, 0($t1)
    addiu   $s5, $s5, 1
    addiu   $s6, $s6, 1
    j       4b
    nop
5:
    addiu   $s4, $s4, -1
    slt     $t0, $s2, $s1
    bne     $t0, $zero, 9f
    nop
    addu    $s6, $s4, $zero           /* bottom edge: col right..left */
6:
    slt     $t0, $s6, $s3
    bne     $t0, $zero, 7f
    nop
    mul     $t1, $s2, $s0
    addu    $t1, $t1, $s6
    sll     $t1, $t1, 2
    addu    $t1, $t1, $sp
    sw      $s5, 0($t1)
    addiu   $s5, $s5, 1
    addiu   $s6, $s6, -1
    j       6b
    nop
7:
    addiu   $s2, $s2, -1
    slt     $t0, $s4, $s3
    bne     $t0, $zero, 12f
    nop
    addu    $s6, $s2, $zero           /* left edge: row bottom..top */
8:
    slt     $t0, $s6, $s1
    bne     $t0, $zero, 9f
    nop
    mul     $t1, $s6, $s0
    addu    $t1, $t1, $s3
    sll     $t1, $t1, 2
    addu    $t1, $t1, $sp
    sw      $s5, 0($t1)
    addiu   $s5, $s5, 1
    addiu   $s6, $s6, -1
    j       8b
    nop
9:
    addiu   $s3, $s3, 1
    j       1b
    nop

/* Render the filled matrix. */
12:
13:
    addu    $s1, $zero, $zero
10:
    beq     $s1, $s0, 16f
    nop
    addu    $s2, $zero, $zero
11:
    beq     $s2, $s0, 15f
    nop
    mul     $t0, $s1, $s0
    addu    $t0, $t0, $s2
    sll     $t0, $t0, 2
    addu    $t0, $t0, $sp
    lw      $a0, 0($t0)
    jal     print_width3
    nop
    addiu   $s2, $s2, 1
    j       11b
    nop
15:
    jal     print_newline
    nop
    addiu   $s1, $s1, 1
    j       10b
    nop
16:
    lw      $ra, 508($sp)
    addiu   $sp, $sp, 512
    jr      $ra
    nop

/* a0 is in [1,81].  Emit it in the same three-character field as %3d. */
print_width3:
    addiu   $sp, $sp, -12
    sw      $ra, 8($sp)
    sw      $s0, 4($sp)
    addu    $s0, $a0, $zero
    addiu   $t0, $zero, 10
    slt     $t1, $s0, $t0
    beq     $t1, $zero, 18f
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    j       19f
    nop
18:
    addiu   $t0, $zero, 100
    slt     $t1, $s0, $t0
    beq     $t1, $zero, 19f
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
19:
    addu    $a0, $s0, $zero
    jal     print_int
    nop
    lw      $s0, 4($sp)
    lw      $ra, 8($sp)
    addiu   $sp, $sp, 12
    jr      $ra
    nop
.end _start

#include "runtime.inc"
