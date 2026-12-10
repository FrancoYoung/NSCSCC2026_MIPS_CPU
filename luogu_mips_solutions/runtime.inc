/*
 * Bare-metal UART runtime for the NSCSCC MIPS32 Monitor ABI.
 * Include this file after the solution's _start label.
 */

.set noreorder

.equ UART_DATA, 0xBFD003F8
.equ UART_STAT, 0xBFD003FC

/* v0 = next received byte (0..255); blocks until one is available. */
getchar:
    lui     $t0, 0xBFD0
    ori     $t0, $t0, 0x03FC
1:
    lw      $t1, 0($t0)
    andi    $t1, $t1, 2
    beq     $t1, $zero, 1b
    nop
    lui     $t0, 0xBFD0
    ori     $t0, $t0, 0x03F8
    lbu     $v0, 0($t0)
    jr      $ra
    nop

/* Writes the low byte of a0; blocks until the transmitter is idle. */
putchar:
    lui     $t0, 0xBFD0
    ori     $t0, $t0, 0x03FC
1:
    lw      $t1, 0($t0)
    andi    $t1, $t1, 1
    beq     $t1, $zero, 1b
    nop
    lui     $t0, 0xBFD0
    ori     $t0, $t0, 0x03F8
    sb      $a0, 0($t0)
    jr      $ra
    nop

/* Reads one signed decimal integer.  Whitespace is consumed. */
read_int:
    addiu   $sp, $sp, -20
    sw      $ra, 16($sp)
    sw      $s0, 12($sp)
    sw      $s1, 8($sp)
    sw      $s2, 4($sp)
    addu    $s2, $zero, $zero
    addiu   $s1, $zero, 1
1:
    jal     getchar
    nop
    addu    $s0, $v0, $zero
    addiu   $t0, $zero, 32
    beq     $s0, $t0, 1b
    nop
    addiu   $t0, $zero, 10
    beq     $s0, $t0, 1b
    nop
    addiu   $t0, $zero, 13
    beq     $s0, $t0, 1b
    nop
    addiu   $t0, $zero, 9
    beq     $s0, $t0, 1b
    nop
    addiu   $t0, $zero, 45
    bne     $s0, $t0, 2f
    nop
    addiu   $s1, $zero, -1
    jal     getchar
    nop
    addu    $s0, $v0, $zero
2:
    addiu   $t0, $s0, -48
    sltiu   $t1, $t0, 10
    beq     $t1, $zero, 3f
    nop
    addiu   $t2, $zero, 10
    mul     $s2, $s2, $t2
    addu    $s2, $s2, $t0
    jal     getchar
    nop
    addu    $s0, $v0, $zero
    j       2b
    nop
3:
    bgez    $s1, 4f
    nop
    subu    $s2, $zero, $s2
4:
    addu    $v0, $s2, $zero
    lw      $s2, 4($sp)
    lw      $s1, 8($sp)
    lw      $s0, 12($sp)
    lw      $ra, 16($sp)
    addiu   $sp, $sp, 20
    jr      $ra
    nop

/* Writes a signed decimal integer from a0; does not append a newline. */
print_int:
    addiu   $sp, $sp, -52
    sw      $ra, 48($sp)
    sw      $s0, 44($sp)
    sw      $s1, 40($sp)
    sw      $s2, 36($sp)
    addu    $s0, $a0, $zero
    addiu   $s2, $zero, 0
    bgez    $s0, 1f
    nop
    addiu   $a0, $zero, 45
    jal     putchar
    nop
    subu    $s0, $zero, $s0
1:
    bne     $s0, $zero, 2f
    nop
    addiu   $a0, $zero, 48
    jal     putchar
    nop
    j       5f
    nop
2:
    addiu   $t0, $zero, 10
3:
    /* Raw encoding of divu $zero,$s0,$t0: avoid GNU as's TEQ macro. */
    .word   0x0208001b
    mfhi    $s1
    mflo    $s0
    addu    $t1, $sp, $s2
    sb      $s1, 0($t1)
    addiu   $s2, $s2, 1
    bne     $s0, $zero, 3b
    nop
4:
    addiu   $s2, $s2, -1
    addu    $t1, $sp, $s2
    lbu     $a0, 0($t1)
    addiu   $a0, $a0, 48
    jal     putchar
    nop
    bne     $s2, $zero, 4b
    nop
5:
    lw      $s2, 36($sp)
    lw      $s1, 40($sp)
    lw      $s0, 44($sp)
    lw      $ra, 48($sp)
    addiu   $sp, $sp, 52
    jr      $ra
    nop

print_newline:
    addiu   $a0, $zero, 10
    j       putchar
    nop

/* Writes the zero-terminated byte string whose address is in a0. */
putstr:
    addiu   $sp, $sp, -12
    sw      $ra, 8($sp)
    sw      $s0, 4($sp)
    addu    $s0, $a0, $zero
1:
    lbu     $a0, 0($s0)
    beq     $a0, $zero, 2f
    nop
    jal     putchar
    nop
    addiu   $s0, $s0, 1
    j       1b
    nop
2:
    lw      $s0, 4($sp)
    lw      $ra, 8($sp)
    addiu   $sp, $sp, 12
    jr      $ra
    nop
