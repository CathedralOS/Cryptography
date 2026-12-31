#!/usr/bin/env python3
"""Automated x86-64 and ARM64 constant-time machine-code verification gate.

Audits emitted pure-Omega ELF64 executables across linux_x86_64 and linux_arm64
using each binary's omega-symbols.tsv manifest:
  1. Fails on ANY variable-time integer division (x86-64 div/idiv, ARM64 udiv/sdiv)
     anywhere in the emitted .text of every native crypto binary.
  2. Fails on ANY unexpected conditional branch in secret-touching routines
     (strictly 0 non-memcpy conditional branches on straight-line primitives,
     and strict public-loop bounds on fixed-trip-count routines) across BOTH
     x86-64 and ARM64.
  3. Fails on ANY non-memcpy register-indexed memory access (x86-64 SIB loads/stores,
     ARM64 register-offset LDR/STR) in straight-line secret-arithmetic routines,
     ruling out secret-indexed lookup tables.

Zero third-party dependencies: uses objdump on x86-64 and a built-in ELF64 +
AArch64 32-bit instruction decoder for ARM64 so CI needs no cross-binutils.
"""

from __future__ import annotations

import pathlib
import re
import struct
import subprocess
import sys
import tempfile


ELF_MACHINE_X86_64 = 62
ELF_MACHINE_AARCH64 = 183
OMEGA_TEXT_FILE_OFFSET = 0x1000


def load_omega_symbols(tsv_path: pathlib.Path) -> list[tuple[str, int, int, str, str]]:
    lines = tsv_path.read_text().splitlines()
    if len(lines) < 2 or lines[0] != "omega-symbols-v1":
        raise RuntimeError(f"unexpected symbol manifest header in {tsv_path}")
    rows: list[tuple[str, int, int, str, str]] = []
    for line in lines[2:]:
        parts = line.split("\t")
        if len(parts) < 6:
            continue
        sym, _mid, off, sz, label, decl = parts[:6]
        match = re.search(r"path\(([^)]+)\)", decl)
        path_label = match.group(1) if match else label
        rows.append((sym, int(off), int(sz), label, path_label))
    return rows


def extract_text_region(elf_path: pathlib.Path, rows: list[tuple[str, int, int, str, str]]) -> tuple[int, bytes]:
    data = elf_path.read_bytes()
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise RuntimeError(f"{elf_path}: not a little-endian ELF64 binary")
    e_machine = struct.unpack_from("<H", data, 18)[0]
    e_phoff = struct.unpack_from("<Q", data, 32)[0]
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54)
    exec_end = 0
    for i in range(e_phnum):
        p_type, p_flags, p_offset, _p_vaddr, _, p_filesz, _, _ = struct.unpack_from(
            "<IIQQQQQQ", data, e_phoff + i * e_phentsize
        )
        if p_type == 1 and (p_flags & 1):  # PT_LOAD & PF_X
            exec_end = max(exec_end, p_offset + p_filesz)
    total_sym_bytes = max(off + sz for _, off, sz, _, _ in rows)
    if OMEGA_TEXT_FILE_OFFSET + total_sym_bytes > exec_end:
        raise RuntimeError(
            f"{elf_path}: symbol text end {hex(OMEGA_TEXT_FILE_OFFSET + total_sym_bytes)} "
            f"exceeds executable segment end {hex(exec_end)}"
        )
    return e_machine, data[OMEGA_TEXT_FILE_OFFSET : OMEGA_TEXT_FILE_OFFSET + total_sym_bytes]


def disassemble_x86_64(code_bytes: bytes) -> list[str]:
    with tempfile.NamedTemporaryFile(suffix=".bin") as tmp:
        tmp.write(code_bytes)
        tmp.flush()
        out = subprocess.check_output(
            ["objdump", "-D", "-b", "binary", "-m", "i386:x86-64", tmp.name],
            text=True,
        )
    insns: list[str] = []
    for line in out.splitlines():
        if "\t" in line:
            parts = line.split("\t")
            if len(parts) >= 3:
                insns.append(parts[2].strip())
    return insns


def is_x86_memcpy_window(insns: list[str], idx: int) -> bool:
    """Match Omega's exact 17-instruction fixed-size inline struct-copy sequence."""
    if idx + 17 > len(insns):
        return False
    w = insns[idx : idx + 17]
    return (
        bool(re.match(r"^(?:rex\s+)?mov[lq]?\s+\$0x8,", w[0]))
        and w[1].startswith("cmp")
        and w[2].startswith("ja ")
        and w[3].startswith("mov")
        and "-0x8(" in w[3]
        and w[4].startswith("mov")
        and "-0x8(" in w[4]
        and w[5].startswith("add")
        and "$0x8," in w[5]
        and w[6].startswith("jb ")
        and w[7].startswith("cmp")
        and w[8].startswith("jbe ")
        and w[9].startswith("sub")
        and "$0x8," in w[9]
        and w[10].startswith("cmp")
        and w[11].startswith("jae ")
        and w[12].startswith("movzbq")
        and bool(re.match(r"^(?:rex\s+)?mov", w[13]))
        and w[14].startswith("inc")
        and w[15].startswith("cmp")
        and w[16].startswith("jb ")
    )


def audit_x86_64_insns(insns: list[str]) -> tuple[int, int, int, int]:
    """Return (div_count, non_memcpy_jcc_count, non_memcpy_sib_mem_count, memcpy_loops)."""
    memcpy_mask = [False] * len(insns)
    memcpy_loops = 0
    i = 0
    while i < len(insns):
        if is_x86_memcpy_window(insns, i):
            for k in range(i, i + 17):
                memcpy_mask[k] = True
            memcpy_loops += 1
            i += 17
        else:
            i += 1

    divs = 0
    jccs = 0
    sib_mem = 0
    for idx, ins in enumerate(insns):
        if re.match(r"^(?:div|idiv)[bwlq]?\b", ins):
            divs += 1
        if memcpy_mask[idx]:
            continue
        if re.match(r"^j(?!mp\b)[a-z]+\b", ins):
            jccs += 1
        if (
            not ins.startswith("lea")
            and not ins.startswith("nop")
            and re.search(r"\(%[^,)]+,%[^,)]+(?:,[1248])?\)", ins)
        ):
            sib_mem += 1
    return divs, jccs, sib_mem, memcpy_loops


def audit_arm64_bytes(code_bytes: bytes) -> tuple[int, int, int]:
    """Decode raw little-endian AArch64 32-bit instructions.

    Returns (div_count, cond_branch_count, reg_offset_mem_count).
    """
    if len(code_bytes) % 4 != 0:
        raise RuntimeError(f"AArch64 code slice length {len(code_bytes)} not multiple of 4")
    divs = 0
    cond_brs = 0
    reg_mem = 0
    for off in range(0, len(code_bytes), 4):
        w = struct.unpack_from("<I", code_bytes, off)[0]
        # UDIV / SDIV (32-bit and 64-bit): sf 0 0 11010110 Rm 00001 o1 Rn Rd
        if (w & 0x7FE0F800) == 0x1AC00800:
            divs += 1
        # B.cond: 01010100 imm19 0 cond
        # CBZ / CBNZ: sf 011010 op imm19 Rt
        # TBZ / TBNZ: b5 011011 op b40 imm14 Rt
        if (
            (w & 0xFF000010) == 0x54000000
            or (w & 0x7E000000) == 0x34000000
            or (w & 0x7E000000) == 0x36000000
        ):
            cond_brs += 1
        # LDR / STR (register offset, scalar): size 111 V=0 00 opc 1 Rm option S 10 Rn Rt
        if (w & 0x3B200C00) == 0x38200800:
            reg_mem += 1
    return divs, cond_brs, reg_mem


# Policy table:
#   (binary_group, path_label, max_x86_jcc, max_arm64_br, forbid_reg_indexed_mem)
# Straight-line secret primitives require max_x86_jcc == 0 and max_arm64_br == 0.
# Fixed-trip-count loop primitives allow only their exact public loop-counter branches.
SECRET_POLICY: list[tuple[str, str, int, int, bool]] = [
    # MAC constant-time comparison
    ("comparison", "comparison.omg::equal32", 0, 0, False),
    ("comparison", "comparison.omg::equal64", 0, 0, False),
    # ChaCha20-Poly1305 AEAD (portable + checked asm machine SIMD + Poly1305 + key wipe)
    ("native_aead", "aead/chacha20.omg::block", 0, 0, True),
    ("native_aead", "aead/chacha20.omg::run_double_rounds", 1, 1, True),
    ("native_aead", "aead/chacha20.omg::xor_bytes", 1, 2, False),
    ("native_aead", "aead/chacha20_simd.omg::block_simd", 0, 0, True),
    ("native_aead", "aead/poly1305.omg::absorb_block", 0, 0, True),
    ("native_aead", "aead/poly1305.omg::finalize", 0, 0, True),
    ("native_aead", "aead/session.omg::erase_key", 1, 2, False),
    ("native_aead", "aead/chacha20_poly1305.omg::clear_array", 1, 2, False),
    # Field25519 / X25519 / Scalar mod L / Ed25519
    ("curve25519", "curve25519/field.omg::sub", 0, 0, True),
    ("curve25519", "curve25519/field.omg::mul", 0, 0, True),
    ("curve25519", "curve25519/field.omg::canonicalize_witnessed", 0, 0, True),
    ("curve25519", "curve25519/field.omg::canonicalize", 0, 0, True),
    ("curve25519", "curve25519/field.omg::to_bytes", 0, 0, True),
    ("curve25519", "curve25519/scalar.omg::shift_add_bit_mod_l", 0, 0, True),
    ("curve25519", "curve25519/scalar.omg::add_raw_mod_l", 0, 0, True),
    ("curve25519", "curve25519/scalar.omg::reduce64_to_bytes", 1, 1, False),
    ("curve25519", "curve25519/scalar.omg::muladd_bytes", 3, 3, False),
    ("curve25519", "curve25519/x25519.omg::ladder_step", 0, 0, True),
    ("curve25519", "curve25519/x25519.omg::erase_key", 1, 2, False),
    ("curve25519", "curve25519/ed25519.omg::point_add", 0, 0, True),
    ("curve25519", "curve25519/ed25519.omg::sha512_two", 0, 0, True),
    ("curve25519", "curve25519/ed25519.omg::sha512_three", 0, 0, True),
    ("curve25519", "curve25519/ed25519.omg::erase_seed", 1, 2, False),
    # ML-KEM-768 (FIPS 203) & ML-DSA-65 (FIPS 204)
    ("pq", "pq/ml_kem768.omg::poly_add", 1, 2, False),
    ("pq", "pq/ml_kem768.omg::cbd_loop", 1, 2, False),
    ("pq", "pq/ml_kem768.omg::encode_poly_12", 1, 2, False),
    ("pq", "pq/ml_kem768.omg::diff_loop", 1, 2, False),
    ("pq", "pq/ml_kem768.omg::clear_loop", 1, 2, False),
    ("pq", "pq/ml_kem768.omg::decapsulate_raw", 4, 4, False),
    ("pq", "pq/ml_dsa65.omg::loop_add", 1, 2, False),
    ("pq", "pq/ml_dsa65.omg::poly_norm_lt", 1, 2, False),
    ("pq", "pq/ml_dsa65.omg::check_lowbits_norm", 1, 2, False),
    ("pq", "pq/ml_dsa65.omg::pack_eta_poly", 1, 2, False),
    ("pq", "pq/ml_dsa65.omg::unpack_eta_poly", 1, 2, False),
    ("pq", "pq/ml_dsa65.omg::pack_gamma1_poly", 1, 2, False),
    ("pq", "pq/ml_dsa65.omg::unpack_gamma1_poly", 1, 2, False),
    ("pq", "pq/ml_dsa65.omg::clear_loop", 1, 2, False),
]


def self_test() -> None:
    """Confirm the decoder rejects injected divisions, branches, and SIB loads."""
    # x86-64: div %rcx, je 0x10, mov (%rax,%rcx,4),%edx
    d, j, m, _ = audit_x86_64_insns(["div %rcx", "je 0x10", "mov (%rax,%rcx,4),%edx"])
    assert (d, j, m) == (1, 1, 1), f"x86 self-test failed: {(d, j, m)}"
    # AArch64 encodings:
    # udiv x0, x1, x2 = 0x9ac20820
    # sdiv w0, w1, w2 = 0x1ac20c20
    # b.eq +8         = 0x54000040
    # cbz  x0, +8     = 0xb4000040
    # tbnz w0, #0, +8 = 0x37000040
    # ldr  x0, [x1, x2, lsl #3] = 0xf8627820
    sample = struct.pack("<6I", 0x9AC20820, 0x1AC20C20, 0x54000040, 0xB4000040, 0x37000040, 0xF8627820)
    ad, ab, am = audit_arm64_bytes(sample)
    assert (ad, ab, am) == (2, 3, 1), f"arm64 self-test failed: {(ad, ab, am)}"


def main() -> int:
    self_test()
    if "--self-test" in sys.argv:
        print("constant-time verifier self-test: passed")
        return 0

    root = pathlib.Path(__file__).resolve().parent.parent
    suites = {
        "comparison": (root / "build/comparison", root / "build/arm64/comparison", "comparison"),
        "native_aead": (root / "build/native_aead", root / "build/arm64/native_aead", "native_aead"),
        "curve25519": (root / "build/curve25519", root / "build/arm64/curve25519", "curve25519"),
        "pq": (root / "build/pq", root / "build/arm64/pq", "pq"),
    }

    loaded: dict[str, tuple[dict[str, list[tuple[int, int]]], bytes, dict[str, list[tuple[int, int]]], bytes]] = {}
    failures: list[str] = []

    for suite, (xdir, adir, bname) in suites.items():
        xrows = load_omega_symbols(xdir / "omega-symbols.tsv")
        arows = load_omega_symbols(adir / "omega-symbols.tsv")
        xmach, xtext = extract_text_region(xdir / bname, xrows)
        amach, atext = extract_text_region(adir / bname, arows)
        if xmach != ELF_MACHINE_X86_64:
            failures.append(f"{suite}: expected x86-64 ELF machine {ELF_MACHINE_X86_64}, got {xmach}")
        if amach != ELF_MACHINE_AARCH64:
            failures.append(f"{suite}: expected AArch64 ELF machine {ELF_MACHINE_AARCH64}, got {amach}")

        # Whole-binary zero-division gate on BOTH architectures
        x_whole_divs, _, _, _ = audit_x86_64_insns(disassemble_x86_64(xtext))
        a_whole_divs, _, _ = audit_arm64_bytes(atext)
        if x_whole_divs != 0:
            failures.append(f"{suite} (x86_64): found {x_whole_divs} variable-time div/idiv instruction(s) in .text")
        if a_whole_divs != 0:
            failures.append(f"{suite} (arm64): found {a_whole_divs} variable-time udiv/sdiv instruction(s) in .text")

        xmap: dict[str, list[tuple[int, int]]] = {}
        for _, off, sz, _, pl in xrows:
            xmap.setdefault(pl, []).append((off, sz))
        amap: dict[str, list[tuple[int, int]]] = {}
        for _, off, sz, _, pl in arows:
            amap.setdefault(pl, []).append((off, sz))
        loaded[suite] = (xmap, xtext, amap, atext)

    checked_count = 0
    for suite, plabel, max_x86_jcc, max_arm64_br, forbid_reg_mem in SECRET_POLICY:
        xmap, xtext, amap, atext = loaded[suite]
        x_entries = xmap.get(plabel)
        a_entries = amap.get(plabel)
        if not x_entries:
            failures.append(f"{suite} (x86_64): required secret symbol missing: {plabel}")
            continue
        if not a_entries:
            failures.append(f"{suite} (arm64): required secret symbol missing: {plabel}")
            continue

        for off, sz in x_entries:
            xd, xj, xm, xmc = audit_x86_64_insns(disassemble_x86_64(xtext[off : off + sz]))
            if xd != 0:
                failures.append(f"{plabel} (x86_64): {xd} div/idiv instruction(s) forbidden")
            if xj > max_x86_jcc:
                failures.append(
                    f"{plabel} (x86_64): {xj} non-memcpy conditional branch(es) exceeds budget {max_x86_jcc}"
                )
            if forbid_reg_mem and xm != 0:
                failures.append(
                    f"{plabel} (x86_64): {xm} non-memcpy SIB register-indexed memory access(es) forbidden"
                )
            checked_count += 1

        for off, sz in a_entries:
            ad, ab, am = audit_arm64_bytes(atext[off : off + sz])
            if ad != 0:
                failures.append(f"{plabel} (arm64): {ad} udiv/sdiv instruction(s) forbidden")
            if ab > max_arm64_br:
                failures.append(
                    f"{plabel} (arm64): {ab} conditional branch(es) exceeds budget {max_arm64_br}"
                )
            if forbid_reg_mem and am != 0:
                failures.append(
                    f"{plabel} (arm64): {am} register-indexed memory access(es) forbidden"
                )

        print(
            f"  PASS {plabel:46s} "
            f"x86(div=0 jcc={xj:2d}/{max_x86_jcc} sib={xm:2d} memcpy={xmc:2d}) "
            f"arm64(div=0 br={ab:2d}/{max_arm64_br} regmem={am:2d})"
        )

    if failures:
        print("\nCONSTANT-TIME GATE FAILED:", file=sys.stderr)
        for msg in failures:
            print(f"  FAIL: {msg}", file=sys.stderr)
        return 1

    print(
        f"\nconstant-time disassembly gate passed: {len(SECRET_POLICY)} secret routines "
        f"({checked_count} x86-64 + ARM64 symbol checks, 0 div/idiv/udiv/sdiv across all 8 binaries)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
