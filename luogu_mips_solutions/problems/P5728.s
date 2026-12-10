.set noreorder
.text
.globl _start
.ent _start

/* P5728: 【深基5.例5】旗鼓相当的对手 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -12288         /* 1000 records * 3 words, in ExtRAM */
    sw      $ra, 12284($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* N */
    addu    $s1, $zero, $zero         /* input index */
    addiu   $s7, $zero, 12            /* bytes per record */
1:
    beq     $s1, $s0, 2f
    nop
    mul     $s4, $s1, $s7
    addu    $s4, $s4, $sp             /* keep the address across read_int */
    jal     read_int
    nop
    sw      $v0, 0($s4)
    jal     read_int
    nop
    sw      $v0, 4($s4)
    jal     read_int
    nop
    sw      $v0, 8($s4)
    addiu   $s1, $s1, 1
    j       1b
    nop

2:
    addu    $s1, $zero, $zero         /* i */
    addu    $s3, $zero, $zero         /* answer */
3:
    addiu   $t8, $s0, -1
    beq     $s1, $t8, 10f
    nop
    addiu   $s2, $s1, 1               /* j */
4:
    beq     $s2, $s0, 9f
    nop
    mul     $t0, $s1, $s7
    addu    $t0, $t0, $sp             /* student i */
    mul     $t1, $s2, $s7
    addu    $t1, $t1, $sp             /* student j */

    lw      $t2, 0($t0)
    lw      $t3, 0($t1)
    subu    $t4, $t2, $t3
    bgez    $t4, 5f
    nop
    subu    $t4, $zero, $t4
5:
    slti    $t5, $t4, 6
    beq     $t5, $zero, 11f
    nop
    lw      $t2, 4($t0)
    lw      $t3, 4($t1)
    subu    $t4, $t2, $t3
    bgez    $t4, 6f
    nop
    subu    $t4, $zero, $t4
6:
    slti    $t5, $t4, 6
    beq     $t5, $zero, 11f
    nop
    lw      $t2, 8($t0)
    lw      $t3, 8($t1)
    subu    $t4, $t2, $t3
    bgez    $t4, 7f
    nop
    subu    $t4, $zero, $t4
7:
    slti    $t5, $t4, 6
    beq     $t5, $zero, 11f
    nop
    lw      $t2, 0($t0)
    lw      $t3, 4($t0)
    addu    $t2, $t2, $t3
    lw      $t3, 8($t0)
    addu    $t2, $t2, $t3             /* total i */
    lw      $t4, 0($t1)
    lw      $t3, 4($t1)
    addu    $t4, $t4, $t3
    lw      $t3, 8($t1)
    addu    $t4, $t4, $t3             /* total j */
    subu    $t4, $t2, $t4
    bgez    $t4, 8f
    nop
    subu    $t4, $zero, $t4
8:
    /* This label is reached only after all three subject differences passed. */
    slti    $t5, $t4, 11
    beq     $t5, $zero, 11f
    nop
    addiu   $s3, $s3, 1
11:
    addiu   $s2, $s2, 1
    j       4b
    nop
9:
    addiu   $s1, $s1, 1
    j       3b
    nop
10:
    addu    $a0, $s3, $zero
    jal     print_int
    nop
    jal     print_newline
    nop
    lw      $ra, 12284($sp)
    addiu   $sp, $sp, 12288
    jr      $ra
    nop
.end _start

#include "runtime.inc"
