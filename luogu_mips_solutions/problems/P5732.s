.set noreorder
.text
.globl _start
.ent _start

/* P5732: 【深基5.习7】杨辉三角 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -2048          /* 21 * 21 words, more than n <= 20 */
    sw      $ra, 2044($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* row count */
    addu    $s1, $zero, $zero         /* row */
1:
    beq     $s1, $s0, 7f
    nop
    addu    $s2, $zero, $zero         /* column */
2:
    slt     $t0, $s1, $s2
    bne     $t0, $zero, 6f
    nop
    beq     $s2, $zero, 3f
    nop
    beq     $s2, $s1, 3f
    nop
    /* value = previous-row[col-1] + previous-row[col] */
    addiu   $t0, $s1, -1
    addiu   $t1, $zero, 21
    mul     $t0, $t0, $t1
    addiu   $t2, $s2, -1
    addu    $t0, $t0, $t2
    sll     $t0, $t0, 2
    addu    $t0, $t0, $sp
    lw      $s3, 0($t0)
    addiu   $t0, $s1, -1
    mul     $t0, $t0, $t1
    addu    $t0, $t0, $s2
    sll     $t0, $t0, 2
    addu    $t0, $t0, $sp
    lw      $t2, 0($t0)
    addu    $s3, $s3, $t2
    j       4f
    nop
3:
    addiu   $s3, $zero, 1
4:
    addiu   $t0, $zero, 21
    mul     $t0, $s1, $t0
    addu    $t0, $t0, $s2
    sll     $t0, $t0, 2
    addu    $t0, $t0, $sp
    sw      $s3, 0($t0)
    addu    $a0, $s3, $zero
    jal     print_int
    nop
    beq     $s2, $s1, 5f
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
5:
    addiu   $s2, $s2, 1
    j       2b
    nop
6:
    jal     print_newline
    nop
    addiu   $s1, $s1, 1
    j       1b
    nop
7:
    lw      $ra, 2044($sp)
    addiu   $sp, $sp, 2048
    jr      $ra
    nop
.end _start

#include "runtime.inc"
