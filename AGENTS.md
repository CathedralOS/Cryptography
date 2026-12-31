# AGENTS.md

Repository rules and conventions for every human contributor and coding agent
working in `CathedralOS/Cryptography`.

## Omega-only language policy (strict)

**All code in this repository must be written in Omega (`.omg`).** This applies
without exception to:

- Cryptographic libraries (`native/`, `openssl/`)
- Tests, reference implementations, fault fixtures, and negative `compile_fail`
  cases (`tests/`)
- Consumer examples (`examples/`)
- Benchmarks and benchmark comparators (`benchmarks/`)
- Verification, inspection, binary-analysis, and repository tools (`tools/`)

**Other programming languages are banned** — do not introduce Python (`.py`),
Rust (`.rs`), C/C++ (`.c`, `.h`, `.cpp`), Go (`.go`), JavaScript/TypeScript,
Ruby, Perl, Lua, or standalone shell scripts (`.sh`, `.bash`, `.zsh`) for any
library code, test harness, generator, or repository tool.

### Narrow exception rule

Another language may be used **only** when the required functionality is
genuinely inexpressible in Omega (for example, a missing Omega language,
standard-library, or OS-boundary capability). Before adding any non-Omega code
under this exception, you must:

1. Verify that the task cannot be written in Omega (including direct binary
   parsing or `{system}` services, as in [`tools/constant_time/`](tools/constant_time/)).
2. Link or file an upstream `CathedralOS/Omega` issue describing the exact gap
   that prevents an Omega implementation.
3. Document the exact blocker and removal condition alongside the exception and
   obtain explicit owner approval.

### Permitted non-code repository files

The following declarative, configuration, and documentation files are outside
the Omega-source rule:

- `Makefile` — top-level build, test, and qualification orchestration. Keep
  recipe commands to direct invocations of `omega`, built Omega binaries, and
  minimal POSIX/binutils verification primitives (`cmp`, `grep`, `sha256sum`,
  `readelf`, `paste`, `cut`). Never embed Python, Perl, Awk, or multi-line
  application logic in `Makefile` targets.
- `.github/workflows/*.yml` — GitHub Actions CI workflow definitions (same rule:
  orchestrate `make` and built binaries; never embed scripting logic).
- `tests/no-digests.cnf` — OpenSSL 3 provider configuration fixture for the
  hosted `openssl/` unavailable-provider test.
- `tests/comparison/reviewed.sha256` — pinned hashes of the reviewed constant-time
  comparison binaries.
- Plain documentation (`README.md`, `SECURITY.md`, `AGENTS.md`, `docs/*.md`).

## Cryptographic and verification invariants

- **Zero-FFI native core:** Everything in `native/` (`{crypto_native}`) must
  remain strictly `reaches none` with zero FFI, zero `Unsafe`, and zero dynamic
  linkage (`readelf -d` / `readelf -lW` in `make qualify`).
- **Never weaken proofs, contracts, or gates:** Do not loosen `requires`/
  `ensures` clauses, `AccessPlan` restrictions, `tests/compile_fail/`
  diagnostics, external test vectors, or constant-time budgets in
  [`tools/constant_time/`](tools/constant_time/) to make a build pass.
- **Reviewed comparison binary:** Do not modify `native/mac/comparison.omg`
  without re-reviewing emitted x86-64 and ARM64 machine code and updating
  `tests/comparison/reviewed.sha256`.
- **Formatting and dispatch style:** Format every edited `.omg` file with
  `omega source format` (`make format-check` must pass) and follow Omega's
  local-match and terminal-transition rules.
- **Full qualification before landing:** Keep `make -j2 qualify` green across
  x86-64 and ARM64 — including `--every-validator` proof-carrying code checks,
  `make verify-constant-time`, `readelf` zero-linkage checks, and OpenSSL 3
  differential checks.
- **Upstream Omega bugs vs. spec gaps:** If a proof or build hits a compiler bug
  violating the Omega specification, fix it in `CathedralOS/Omega` and bump the
  pinned revision in `.github/workflows/verify.yml`. If it hits a language or
  specification gap, file an upstream issue on `CathedralOS/Omega` rather than
  weakening contracts here.
