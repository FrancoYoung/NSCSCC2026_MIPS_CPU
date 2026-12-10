.set noreorder
.text
.globl _start
.ent _start

/* P5726: 【深基4.习9】打分 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* n */
    addu    $s1, $v0, $zero          /* remaining */
    lui     $s2, 0x7fff              /* minimum = INT_MAX */
    ori     $s2, $s2, 0xffff
    addu    $s3, $zero, $zero         /* maximum */
    addu    $s4, $zero, $zero         /* sum */
1:
    beq     $s1, $zero, 4f
    nop
    jal     read_int
    nop
    addu    $s4, $s4, $v0
    slt     $t0, $v0, $s2
    beq     $t0, $zero, 2f
    nop
    addu    $s2, $v0, $zero
2:
    slt     $t0, $s3, $v0
    beq     $t0, $zero, 3f
    nop
    addu    $s3, $v0, $zero
3:
    addiu   $s1, $s1, -1
    j       1b
    nop
4:
    subu    $a0, $s4, $s2
    subu    $a0, $a0, $s3
    addiu   $a1, $s0, -2
    jal     print_fixed2
    nop
    jal     print_newline
    nop
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop

/* a0=num, a1=den.  Output num/den rounded to exactly two decimal places. */
print_fixed2:
    addiu   $sp, $sp, -16
    sw      $ra, 12($sp)
    sw      $s0, 8($sp)
    sw      $s1, 4($sp)
    addu    $s0, $a0, $zero
    addu    $s1, $a1, $zero
    addiu   $t0, $zero, 100
    mul     $s0, $s0, $t0
    srl     $t1, $s1, 1
    addu    $s0, $s0, $t1
    .word   0x0211001b              /* divu $zero,$s0,$s1 */
    mflo    $s0                       /* rounded hundredths */
    addiu   $t0, $zero, 100
    .word   0x0208001b              /* divu $zero,$s0,$t0 */
    mflo    $a0
    mfhi    $s1
    jal     print_int
    nop
    addiu   $a0, $zero, 46
    jal     putchar
    nop
    addiu   $t0, $zero, 10
    .word   0x0228001b              /* divu $zero,$s1,$t0 */
    mflo    $a0
    addiu   $a0, $a0, 48
    jal     putchar
    nop
    mfhi    $a0
    addiu   $a0, $a0, 48
    jal     putchar
    nop
    lw      $s1, 4($sp)
    lw      $s0, 8($sp)
    lw      $ra, 12($sp)
    addiu   $sp, $sp, 16
    jr      $ra
    nop
.end _start

#include "runtime.inc"
