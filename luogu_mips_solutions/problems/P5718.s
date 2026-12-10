.set noreorder
.text
.globl _start
.ent _start

/* P5718: 【深基4.例2】找最小值 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* n > 0 */
    jal     read_int
    nop
    addu    $s1, $v0, $zero          /* current minimum */
    addiu   $s0, $s0, -1
1:
    beq     $s0, $zero, 3f
    nop
    jal     read_int
    nop
    slt     $t0, $v0, $s1
    beq     $t0, $zero, 2f
    nop
    addu    $s1, $v0, $zero
2:
    addiu   $s0, $s0, -1
    j       1b
    nop
3:
    addu    $a0, $s1, $zero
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
