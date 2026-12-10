.set noreorder
.text
.globl _start
.ent _start

/* P5711: 【深基3.例3】闰年判断 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero

    addiu   $t0, $zero, 400
    .word   0x0208001b              /* divu $zero,$s0,$t0 */
    mfhi    $t1
    beq     $t1, $zero, leap
    nop
    addiu   $t0, $zero, 100
    .word   0x0208001b
    mfhi    $t1
    beq     $t1, $zero, common
    nop
    andi    $t1, $s0, 3
    beq     $t1, $zero, leap
    nop
common:
    addu    $a0, $zero, $zero
    j       output
    nop
leap:
    addiu   $a0, $zero, 1
output:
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
