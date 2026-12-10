.set noreorder
.text
.globl _start
.ent _start

/* P5723: 【深基4.例13】质数口袋 */
_start:
    lui     $sp, 0x8080
    addiu   $sp, $sp, -4
    sw      $ra, 0($sp)
    jal     read_int
    nop
    addu    $s0, $v0, $zero          /* capacity L */
    addiu   $s1, $zero, 2             /* candidate */
    addu    $s2, $zero, $zero         /* current load */
    addu    $s3, $zero, $zero         /* number of primes */
1:
    addu    $a0, $s1, $zero
    jal     is_prime
    nop
    beq     $v0, $zero, 3f
    nop
    addu    $t0, $s2, $s1
    slt     $t1, $s0, $t0             /* new load exceeds L */
    bne     $t1, $zero, 4f
    nop
    addu    $s2, $t0, $zero
    addiu   $s3, $s3, 1
    addu    $a0, $s1, $zero
    jal     print_int
    nop
    jal     print_newline
    nop
3:
    addiu   $s1, $s1, 1
    j       1b
    nop
4:
    addu    $a0, $s3, $zero
    jal     print_int
    nop
    jal     print_newline
    nop
    lw      $ra, 0($sp)
    addiu   $sp, $sp, 4
    jr      $ra
    nop

/* a0=n, v0=1 iff n is prime.  Trial division ends when d*d exceeds n. */
is_prime:
    addiu   $t0, $zero, 2
    slt     $t1, $a0, $t0
    bne     $t1, $zero, not_prime
    nop
    addu    $t2, $t0, $zero
1:
    mul     $t3, $t2, $t2
    slt     $t4, $a0, $t3
    bne     $t4, $zero, prime
    nop
    /* Raw divu $zero,$a0,$t2. */
    .word   0x008a001b
    mfhi    $t5
    beq     $t5, $zero, not_prime
    nop
    addiu   $t2, $t2, 1
    j       1b
    nop
prime:
    addiu   $v0, $zero, 1
    jr      $ra
    nop
not_prime:
    addu    $v0, $zero, $zero
    jr      $ra
    nop
.end _start

#include "runtime.inc"
