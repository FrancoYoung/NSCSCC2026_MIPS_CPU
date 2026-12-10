.set noreorder
.text
.globl _start
.ent _start

/* P5729: 【深基5.例7】工艺品制作 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -8192          /* 20 * 20 * 20 byte occupancy map */
    sw      $ra, 8188($sp)

    /* Clear the 8,000-byte fixed-stride map. */
    addu    $t0, $sp, $zero
    addiu   $t1, $sp, 8000
1:
    beq     $t0, $t1, 2f
    nop
    sb      $zero, 0($t0)
    addiu   $t0, $t0, 1
    j       1b
    nop
2:
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* w */
    jal     read_int
    nop
    addu    $t0, $v0, $zero          /* x */
    mul     $s0, $s0, $t0
    jal     read_int
    nop
    mul     $s0, $s0, $v0            /* initial volume */
    jal     read_int
    nop
    addu    $s7, $v0, $zero          /* remaining cuts */

3:
    beq     $s7, $zero, 10f
    nop
    jal     read_int
    nop
    sw      $v0, 8000($sp)           /* x1 */
    jal     read_int
    nop
    sw      $v0, 8004($sp)           /* y1 */
    jal     read_int
    nop
    sw      $v0, 8008($sp)           /* z1 */
    jal     read_int
    nop
    sw      $v0, 8012($sp)           /* x2 */
    jal     read_int
    nop
    sw      $v0, 8016($sp)           /* y2 */
    jal     read_int
    nop
    sw      $v0, 8020($sp)           /* z2 */

    lw      $t4, 8000($sp)           /* current x */
4:
    lw      $t5, 8012($sp)
    slt     $t7, $t5, $t4
    bne     $t7, $zero, 9f
    nop
    lw      $t5, 8004($sp)           /* current y */
5:
    lw      $t6, 8016($sp)
    slt     $t7, $t6, $t5
    bne     $t7, $zero, 8f
    nop
    lw      $t6, 8008($sp)           /* current z */
6:
    lw      $t7, 8020($sp)
    slt     $t8, $t7, $t6
    bne     $t8, $zero, 7f
    nop
    /* offset = ((x-1)*20 + (y-1))*20 + (z-1) */
    addiu   $t0, $t4, -1
    addiu   $t9, $zero, 20
    mul     $t0, $t0, $t9
    addiu   $t1, $t5, -1
    addu    $t0, $t0, $t1
    mul     $t0, $t0, $t9
    addiu   $t1, $t6, -1
    addu    $t0, $t0, $t1
    addu    $t0, $t0, $sp
    lbu     $t1, 0($t0)
    bne     $t1, $zero, 11f
    nop
    addiu   $t1, $zero, 1
    sb      $t1, 0($t0)
    addiu   $s0, $s0, -1             /* subtract a cube only once */
11:
    addiu   $t6, $t6, 1
    j       6b
    nop
7:
    addiu   $t5, $t5, 1
    j       5b
    nop
8:
    addiu   $t4, $t4, 1
    j       4b
    nop
9:
    addiu   $s7, $s7, -1
    j       3b
    nop
10:
    addu    $a0, $s0, $zero
    jal     print_int
    nop
    jal     print_newline
    nop
    lw      $ra, 8188($sp)
    addiu   $sp, $sp, 8192
    jr      $ra
    nop
.end _start

#include "runtime.inc"
