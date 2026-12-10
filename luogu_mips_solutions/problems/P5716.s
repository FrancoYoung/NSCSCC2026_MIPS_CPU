.set noreorder
.text
.globl _start
.ent _start

/* P5716: 【深基3.例9】月份天数 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* year */
    jal     read_int
    nop
    addu    $s1, $v0, $zero          /* month */

    addiu   $t0, $zero, 2
    beq     $s1, $t0, february
    nop
    addiu   $t0, $zero, 4
    beq     $s1, $t0, thirty
    nop
    addiu   $t0, $zero, 6
    beq     $s1, $t0, thirty
    nop
    addiu   $t0, $zero, 9
    beq     $s1, $t0, thirty
    nop
    addiu   $t0, $zero, 11
    beq     $s1, $t0, thirty
    nop
    addiu   $a0, $zero, 31
    j       output
    nop
thirty:
    addiu   $a0, $zero, 30
    j       output
    nop
february:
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
    bne     $t1, $zero, common
    nop
leap:
    addiu   $a0, $zero, 29
    j       output
    nop
common:
    addiu   $a0, $zero, 28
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
