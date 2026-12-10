.set noreorder
.text
.globl _start
.ent _start

/* P5721: 【深基4.例6】数字直角三角形 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* n */
    addu    $s1, $zero, $zero         /* row index */
    addiu   $s2, $zero, 1             /* next number */
1:
    beq     $s1, $s0, 4f
    nop
    addu    $s3, $zero, $zero         /* column index */
2:
    beq     $s3, $s0, 3f
    nop
    addu    $a0, $s2, $zero
    jal     print_2digit
    nop
    addiu   $s2, $s2, 1
    addiu   $s3, $s3, 1
    j       2b
    nop
3:
    jal     print_newline
    nop
    addiu   $s0, $s0, -1             /* each following row is one shorter */
    j       1b
    nop
4:
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop

/* a0 is in [1, 99].  Always write exactly two decimal digits. */
print_2digit:
    addiu   $sp, $sp, -12
    sw      $ra, 8($sp)
    sw      $s0, 4($sp)
    sw      $s1, 0($sp)
    addu    $s0, $a0, $zero
    addiu   $t0, $zero, 10
    /* Raw divu $zero,$s0,$t0. */
    .word   0x0208001b
    mflo    $s0
    mfhi    $s1
    addiu   $a0, $s0, 48
    jal     putchar
    nop
    addiu   $a0, $s1, 48
    jal     putchar
    nop
    lw      $s1, 0($sp)
    lw      $s0, 4($sp)
    lw      $ra, 8($sp)
    addiu   $sp, $sp, 12
    jr      $ra
    nop
.end _start

#include "runtime.inc"
