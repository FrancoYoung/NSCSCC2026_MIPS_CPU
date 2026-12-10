.set noreorder
.text
.globl _start
.ent _start

/* P5710: 【深基3.例2】数的性质 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero

    andi    $s1, $s0, 1             /* a: is even */
    xori    $s1, $s1, 1
    addiu   $t0, $zero, 4
    slt     $t1, $t0, $s0           /* x > 4 */
    addiu   $t0, $zero, 13
    slt     $t2, $s0, $t0           /* x <= 12 */
    and     $s2, $t1, $t2           /* b: in (4,12] */

    and     $t3, $s1, $s2
    addu    $a0, $t3, $zero
    jal     print_bit_space
    nop
    or      $t3, $s1, $s2
    addu    $a0, $t3, $zero
    jal     print_bit_space
    nop
    xor     $t3, $s1, $s2
    addu    $a0, $t3, $zero
    jal     print_bit_space
    nop
    or      $t3, $s1, $s2
    xori    $a0, $t3, 1
    jal     print_int
    nop
    jal     print_newline
    nop

    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop

print_bit_space:
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    addiu   $a0, $a0, 48
    jal     putchar
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop
.end _start

#include "runtime.inc"
