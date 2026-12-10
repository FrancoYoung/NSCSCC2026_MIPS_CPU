.set noreorder
.text
.globl _start
.ent _start

/* P1001: A+B Problem */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)

    jal     read_int
    nop
    addu    $s0, $v0, $zero
    jal     read_int
    nop
    addu    $a0, $s0, $v0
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
