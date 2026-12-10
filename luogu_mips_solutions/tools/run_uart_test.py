#!/usr/bin/env python3
"""Assemble and execute one solution with a UART-backed MIPS32 emulator.

Keystone is used only as a local syntax/encoding check.  It automatically
inserts a delay-slot nop for each control-transfer instruction, so this tool
removes the explicit `nop` immediately following a branch/jump before passing
the source to Keystone.  The resulting bytes therefore remain identical to
the GNU-as output for this repository's deliberately nop-filled delay slots.
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from collections import defaultdict, deque
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEPS = ROOT / "tools" / "_deps"
# `_deps` is an optional, host-specific convenience bundle.  The repository
# may be copied between Windows and Linux, so never import a Windows wheel on
# Linux (or vice versa); use the active Python environment in that case.
if os.name == "nt" or any((DEPS / "keystone").glob("libkeystone.so*")):
    sys.path.insert(0, str(DEPS))

from keystone import KS_ARCH_MIPS, KS_MODE_LITTLE_ENDIAN, KS_MODE_MIPS32, Ks
from unicorn import UC_ARCH_MIPS, UC_HOOK_CODE, UC_HOOK_MEM_READ, UC_HOOK_MEM_WRITE
from unicorn import UC_MODE_LITTLE_ENDIAN, UC_MODE_MIPS32, Uc
from unicorn.mips_const import UC_MIPS_REG_PC, UC_MIPS_REG_RA, UC_MIPS_REG_SP

BASE = 0x80100000
PHYS_MASK = 0x1FFFFFFF
BASE_PHYS = BASE & PHYS_MASK
RAM_BASE = 0x80000000
RAM_SIZE = 0x00800000
UART_BASE = 0xBFD00000
UART_SIZE = 0x1000
UART_DATA = 0xBFD003F8
UART_STAT = 0xBFD003FC
UART_PHYS = UART_BASE & PHYS_MASK
UART_DATA_PHYS = UART_DATA & PHYS_MASK
UART_STAT_PHYS = UART_STAT & PHYS_MASK
RETURN_SENTINEL = 0x807FF000
CONTROL = {"beq", "bne", "bgez", "bgtz", "blez", "bltz", "j", "jal", "jr", "jalr"}


def read_source(path: Path) -> list[str]:
    """Expand local #include files, rejecting paths outside this directory."""
    result: list[str] = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        include = re.fullmatch(r'\s*#include\s+"([^"]+)"\s*', raw)
        if include:
            nested = (path.parent / include.group(1)).resolve()
            if not nested.exists():
                nested = (ROOT / include.group(1)).resolve()
            if ROOT not in nested.parents and nested != ROOT:
                raise ValueError(f"include escapes solution root: {nested}")
            result.extend(read_source(nested))
        else:
            result.append(raw)
    return result


def normalise_numeric_labels(lines: list[str]) -> list[str]:
    """Turn GNU's 1f/1b local labels into unique named Keystone labels."""
    defined: dict[str, list[tuple[int, str]]] = defaultdict(list)
    counters: dict[str, int] = defaultdict(int)
    for index, line in enumerate(lines):
        match = re.match(r"^(\s*)(\d+):(.*)$", line)
        if match:
            number = match.group(2)
            name = f"__local_{number}_{counters[number]}"
            counters[number] += 1
            defined[number].append((index, name))

    converted: list[str] = []
    for index, line in enumerate(lines):
        match = re.match(r"^(\s*)(\d+):(.*)$", line)
        if match:
            number = match.group(2)
            name = next(name for at, name in defined[number] if at == index)
            line = f"{match.group(1)}{name}:{match.group(3)}"

        def replace_ref(ref: re.Match[str]) -> str:
            number, direction = ref.group(1), ref.group(2)
            choices = defined[number]
            if direction == "b":
                candidates = [name for at, name in choices if at < index]
                if not candidates:
                    raise ValueError(f"no backward label {ref.group(0)} at line {index + 1}")
                return candidates[-1]
            candidates = [name for at, name in choices if at > index]
            if not candidates:
                raise ValueError(f"no forward label {ref.group(0)} at line {index + 1}")
            return candidates[0]

        converted.append(re.sub(r"\b(\d+)([fb])\b", replace_ref, line))
    return converted


def prepare_source(problem: Path) -> str:
    raw_source = "\n".join(read_source(problem))
    raw_source = re.sub(r"/\*.*?\*/", "", raw_source, flags=re.DOTALL)
    lines = normalise_numeric_labels(raw_source.splitlines())
    cleaned: list[str] = []
    for line in lines:
        line = line.split("#", 1)[0].strip()
        if line and (not line.startswith(".") or line.startswith(".word")):
            cleaned.append(line)

    # Keystone emits a nop after every control transfer.  Source files keep
    # that nop explicit for GNU as, hence remove exactly that one here.
    output: list[str] = []
    index = 0
    while index < len(cleaned):
        line = cleaned[index]
        output.append(line)
        opcode = line.split(None, 1)[0].rstrip(":").lower() if line else ""
        if opcode in CONTROL and index + 1 < len(cleaned) and cleaned[index + 1] == "nop":
            index += 1
        index += 1

    # Keystone expands the standard MIPS32 two-operand div/divu spelling
    # into a divide-by-zero-checked macro.  The target CPU implements the
    # raw instruction directly, so encode its ignored rd field as $zero.
    div_two_operands = re.compile(r"^(divu?|div)\s+(\$[A-Za-z0-9]+)\s*,\s*(\$[A-Za-z0-9]+)$")
    rewritten: list[str] = []
    for line in output:
        match = div_two_operands.fullmatch(line)
        rewritten.append(f"{match.group(1)} $zero, {match.group(2)}, {match.group(3)}" if match else line)
    return "\n".join(rewritten)


def assemble(problem: Path) -> bytes:
    source = prepare_source(problem)
    ks = Ks(KS_ARCH_MIPS, KS_MODE_MIPS32 + KS_MODE_LITTLE_ENDIAN)
    try:
        encoded, _ = ks.asm(source, BASE)
    except Exception as exc:  # Keystone error classes omit useful source context.
        raise RuntimeError(f"assembly failed for {problem.name}: {exc}\n\n{source}") from exc
    return bytes(encoded)


def run(problem: Path, stdin: bytes, max_instructions: int) -> tuple[bytes, int]:
    code = assemble(problem)
    if BASE_PHYS + len(code) > RAM_SIZE:
        raise ValueError("program does not fit mapped BaseRAM")

    machine = Uc(UC_ARCH_MIPS, UC_MODE_MIPS32 + UC_MODE_LITTLE_ENDIAN)
    # Unicorn models MIPS KSEG0 address translation.  The CPU sees virtual
    # 0x8010_0000, but the emulator's backing RAM must be mapped at physical
    # 0x0010_0000.  The same is true for the KSEG1 UART window.
    machine.mem_map(0, RAM_SIZE)
    machine.mem_map(UART_PHYS, UART_SIZE)
    machine.mem_write(BASE_PHYS, code)
    machine.reg_write(UC_MIPS_REG_RA, RETURN_SENTINEL)
    machine.reg_write(UC_MIPS_REG_SP, 0x80800000)
    received = deque(stdin)
    sent = bytearray()
    trace: deque[int] = deque(maxlen=24)

    def on_code(uc: Uc, address: int, size: int, data: object) -> None:
        trace.append(address)

    def on_read(uc: Uc, access: int, address: int, size: int, value: int, data: object) -> None:
        if address == UART_STAT_PHYS:
            stat = 1 | (2 if received else 0)
            uc.mem_write(UART_STAT_PHYS, stat.to_bytes(4, "little"))
        elif address == UART_DATA_PHYS:
            if not received:
                raise RuntimeError("UART data was read while RX was empty")
            uc.mem_write(UART_DATA_PHYS, bytes([received.popleft()]))

    def on_write(uc: Uc, access: int, address: int, size: int, value: int, data: object) -> None:
        if address == UART_DATA_PHYS:
            sent.append(value & 0xFF)

    machine.hook_add(UC_HOOK_MEM_READ, on_read)
    machine.hook_add(UC_HOOK_MEM_WRITE, on_write)
    machine.hook_add(UC_HOOK_CODE, on_code)
    try:
        machine.emu_start(BASE, RETURN_SENTINEL, count=max_instructions)
    except Exception as exc:
        pc = machine.reg_read(UC_MIPS_REG_PC)
        ra = machine.reg_read(UC_MIPS_REG_RA)
        recent = ", ".join(f"0x{x:08X}" for x in trace)
        raise RuntimeError(
            f"emulation failed at pc=0x{pc:08X}, ra=0x{ra:08X}: {exc}; recent PCs: {recent}"
        ) from exc
    return bytes(sent), len(code)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("problem", help="problem ID or path under problems/")
    input_group = parser.add_mutually_exclusive_group(required=True)
    input_group.add_argument("--input", help="UTF-8 input text")
    input_group.add_argument("--input-file", type=Path, help="UTF-8 input file")
    expect_group = parser.add_mutually_exclusive_group()
    expect_group.add_argument("--expect", help="expected UTF-8 output text")
    expect_group.add_argument("--expect-file", type=Path, help="UTF-8 expected-output file")
    parser.add_argument("--max-instructions", type=int, default=2_000_000)
    args = parser.parse_args()

    candidate = Path(args.problem)
    problem = candidate if candidate.suffix == ".s" else ROOT / "problems" / f"{args.problem}.s"
    stdin = args.input.encode() if args.input is not None else args.input_file.read_bytes()
    expected = args.expect.encode() if args.expect is not None else (
        args.expect_file.read_bytes() if args.expect_file is not None else None
    )
    output, code_size = run(problem.resolve(), stdin, args.max_instructions)
    text = output.decode("utf-8", errors="backslashreplace")
    print(f"assembled {problem.name}: {code_size} bytes")
    print("UART output:")
    print(text, end="" if text.endswith("\n") else "\n")
    if expected is not None and output != expected:
        expected_text = expected.decode("utf-8", errors="backslashreplace")
        print(f"FAIL: expected {expected_text!r}, got {text!r}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
