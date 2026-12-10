.set noreorder
.text
.globl _start
.ent _start

/* P5727: 【深基5.例3】冰雹猜想 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -512           /* enough for every sequence with n <= 100 */
    sw      $ra, 508($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* current term */
    addu    $s1, $zero, $zero         /* byte count */
1:
    addu    $t0, $sp, $s1
    sw      $s0, 0($t0)
    addiu   $s1, $s1, 4
    addiu   $t0, $zero, 1
    beq     $s0, $t0, 3f
    nop
    andi    $t1, $s0, 1
    beq     $t1, $zero, 2f
    nop
    addiu   $t0, $zero, 3
    mul     $s0, $s0, $t0
    addiu   $s0, $s0, 1
    j       1b
    nop
2:
    srl     $s0, $s0, 1
    j       1b
    nop
3:
    addiu   $s1, $s1, -4
4:
    addu    $t0, $sp, $s1
    lw      $a0, 0($t0)
    jal     print_int
    nop
    beq     $s1, $zero, 5f
    nop
    addiu   $a0, $zero, 32
    jal     putchar
    nop
    addiu   $s1, $s1, -4
    j       4b
    nop
5:
    jal     print_newline
    nop
    lw      $ra, 508($sp)
    addiu   $sp, $sp, 512
    jr      $ra
    nop
.end _start

#include "runtime.inc"
