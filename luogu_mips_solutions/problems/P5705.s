.set noreorder
.text
.globl _start
.ent _start

/* P5705: 【深基2.例7】数字反转 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)

    jal     read_int
    nop
    addu    $s0, $v0, $zero
    addiu   $t0, $zero, 10
    /* Raw encoding of divu $zero,$s0,$t0: avoid GNU as's TEQ macro. */
    .word   0x0208001b
    mfhi    $s1                     /* ones */
    mflo    $s0
    /* Raw encoding of divu $zero,$s0,$t0: avoid GNU as's TEQ macro. */
    .word   0x0208001b
    mfhi    $s2                     /* tens */
    mflo    $s0                     /* hundreds */

    addu    $a0, $s1, $zero
    addiu   $a0, $a0, 48
    jal     putchar
    nop
    addu    $a0, $s2, $zero
    addiu   $a0, $a0, 48
    jal     putchar
    nop
    addu    $a0, $s0, $zero
    addiu   $a0, $a0, 48
    jal     putchar
    nop
    jal     print_newline
    nop

    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop
.end _start

#include "runtime.inc"
