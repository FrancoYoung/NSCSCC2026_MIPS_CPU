.set noreorder
.text
.globl _start
.ent _start

/* P5704: 【深基2.例6】字母转换 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)

    jal     getchar
    nop
    addiu   $a0, $v0, -32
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
