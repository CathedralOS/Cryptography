# CathedralOS Cryptography

Cryptographic packages written in [Omega](https://github.com/CathedralOS/Omega) for Linux x86-64 and Linux ARM64.

Every line of code in this repository — the cryptographic primitives, OS entropy wrapper, OpenSSL 3 bindings, test suites, reference models, benchmark harness, and the ELF64/x86-64/ARM64 constant-time binary verifier — is written in Omega (`.omg`).

## Capability boundaries, enforced by the compiler

Consumers do not get ambient authority by importing a cryptography library. Each package declares the exact authority it can reach, and the consumer's `build.omg` must delegate that authority explicitly. Selecting a package never silently enables FFI, syscalls, or dynamic linkage.

| Package | Import root | Reach ceiling | Linkage | Targets | Algorithms & role |
| --- | --- | --- | --- | --- | --- |
| [`native/`](native/) | `{crypto_native}` | `reaches none` | Zero dynamic linkage (`readelf` verified) | x86-64, ARM64, Psi | SHA-2 (224/256/384/512/512-224/512-256, with hardware SHA-NI & direct ARMv8 SHA-2), SHA-3 & SHAKE128/256 (standalone Keccak-f[1600] + direct ARMv8.2 SHA-3 `eor3`/`rax1`/`bcax` acceleration), BLAKE3 (unkeyed, keyed MAC, `derive_key`), HMAC-SHA-256/384/512, KMAC256, HKDF-SHA-256/384/512, PBKDF2-HMAC-SHA256, Argon2id (RFC 9106), ChaCha20-Poly1305 & XChaCha20-Poly1305 (portable + proved SSE2/NEON SIMD), AES-128-GCM & AES-256-GCM (hardware AES-NI + direct ARMv8 AES + 4-block bitsliced fallback, hardware `vpclmulqdq`/`pmull` + BearSSL `bmul64` GHASH), Field25519 / X25519, Ed25519, NIST P-256 & P-384 (ECDH & RFC 6979 ECDSA), RSA-2048/3072/4096 (RFC 8017 RSASSA-PSS & RSASSA-PKCS1-v1_5 verification), ML-KEM-768 (FIPS 203), ML-DSA-65 (FIPS 204), X25519MLKEM768 (RFC 10024), HPKE Base Mode (RFC 9180) |
| [`entropy/`](entropy/) | `{crypto_entropy}` | `{system}/random::Random` | Zero dynamic linkage (direct Linux `getrandom` syscall) | x86-64, ARM64 | Fresh key generation, ML-KEM-768 / X25519MLKEM768 encapsulation, HPKE keypair/ephemeral seeding, and hedged ML-DSA-65 signing wired directly into `{crypto_native}` |
| [`openssl/`](openssl/) | `{crypto_openssl}` | `ForeignCodeExecution` | Dynamic `libcrypto.so.3` (`OPENSSL_3.0.0`) | x86-64 | Hosted OpenSSL 3 AES-256-GCM, ChaCha20-Poly1305, managed ephemeral sessions, SHA-256/384/512, HMAC, RFC 6455 WebSocket challenge, and RFC 8489 STUN/TURN credentials |

In a consumer's `build.omg`, the boundary is explicit and unbypassable:

```omega
// Pure native math: empty service slice — cannot touch OS randomness, files, network, or FFI.
let native_dep: DependencyDescription = |dependency|::from_source(Source::Path { location: "../native" });
_ = |dependency|::add(plan, native_dep, @services[..0]);

// OS entropy: delegates only `Random` (direct Linux getrandom), still zero FFI and zero libc.
let random_only: [BoundaryServiceReference; 1] = [Build::service::<|random|::Random>(plan)];
let entropy_dep: DependencyDescription = |dependency|::from_source(Source::Path { location: "../entropy" });
_ = |dependency|::add(plan, entropy_dep, @random_only[..]);
```

No package automatically falls back from one provider to another. On hosted systems where policy requires an established provider, select `{crypto_openssl}` explicitly and terminate the operation on any provider error.

**Release status** — Independent cryptographic review is pending. Native primitives carry local formal proofs, external test vectors, differential tests against OpenSSL 3, and automated binary constant-time checks, but have not undergone a paid third-party audit. Read [SECURITY.md](SECURITY.md) and [docs/qualification.md](docs/qualification.md) before using `{crypto_native}` with production secrets.

## Misuse resistance at compile time

Key handles, AEAD senders, HPKE contexts, and streaming hash states are linear types guarded by Omega `AccessPlan` policies. They cannot be forged with struct literals, copied, read outside authorized machines, confused across roles, or silently dropped without calling `close`:

```omega
use {crypto_native}/aead/session.omg;

machine seal_one(key_storage: @mutable [u8; 32], aad: @[u8], plaintext: @[u8]) -> |session|::Status
    requires aad.length <= 4096 && plaintext.length <= 4096
    reaches none
{
    let opened: |session|::StartOutcome<'_> = |session|::start(key_storage, 1024);
    transition opened {
        |session|::StartOutcome::Ready { sender } -> seal_and_close(move sender, aad, plaintext),
        |session|::StartOutcome::InvalidBudget -> |session|::Status::InvalidInput
    }
}
```

One hundred eight negative tests under [`tests/compile_fail/`](tests/compile_fail/) lock in exact compiler diagnostics for misuse across every family:

| Misuse attempted by consumer | Enforced by | Rejected across |
| --- | --- | --- |
| Constructing a key, sender, context, or stream via struct literal | `AccessPlan` issuance restriction | AEAD senders, X25519, Ed25519, P-256 & P-384 ECDH/ECDSA, ML-KEM-768, ML-DSA-65, X25519MLKEM768, HPKE sender/recipient, SHA-2/3/SHAKE/BLAKE3 |
| Reading secret key bytes or counter fields directly | `AccessPlan` reader whitelist | AEAD senders, X25519, Ed25519, P-256 & P-384 ECDH/ECDSA, ML-KEM-768, ML-DSA-65, X25519MLKEM768, HPKE `SenderContext` |
| Resetting a nonce/sequence counter or hash byte count | `AccessPlan` writer whitelist | Hosted & native AEAD senders, HPKE `SenderContext`, SHA-2, BLAKE3 |
| Calling `recipient_open` with an HPKE `SenderContext` | Distinct nominal linear role types | HPKE Base Mode (`SenderContext` vs. `RecipientContext`) |
| Observing key storage while a handle holds an exclusive borrow | Borrow & loan checking | Hosted & native AEAD, X25519, Ed25519, P-256 & P-384 ECDH/ECDSA, ML-KEM-768, ML-DSA-65, X25519MLKEM768, HPKE |
| Abandoning a linear handle without calling `close` / `finish` | Linear disposition checking | All AEAD senders, asymmetric/PQ/hybrid keys, HPKE contexts, hash streams, SHAKE readers |
| Double-closing a key or double-finalizing a stream | Linear consumption checking | All AEAD senders, asymmetric/PQ/hybrid keys, HPKE contexts, hash streams, SHAKE readers |
| Passing a KMAC256 tag to HMAC-SHA-512 (both 64 bytes) | Distinct nominal `Tag` / `Key` types | Typed MAC APIs |
| Supplying a zero or oversized record budget (`0` or `2²⁴ + 1`) | Refinement domain contracts | Hosted & native AEAD sessions |
| Branching on, indexing by, or implicitly declassifying a `Secret<T>` scalar, or casting `@mutable [u8]` to `@mutable [Secret<u8>]` | First-class secret-data non-interference & `Declassification` reach | End-to-end `Secret<T>` cores ([`native/secret.omg`](native/secret.omg), SHA-2, Keccak/SHA-3/SHAKE, ChaCha20/HChaCha20, Poly1305, AES-256, GHASH, AEAD seal/open, MAC, KDF, Curve25519/X25519/Ed25519, NIST P-256 & P-384, ML-KEM-768, ML-DSA-65, X25519MLKEM768, HPKE, entropy keygen) |

## What is proved and verified

Rather than claiming blanket "verified crypto," this repository separates compiler-checked proofs from external test oracles and binary inspection (full details in [docs/verification.md](docs/verification.md) and [docs/proof-boundaries.md](docs/proof-boundaries.md)):

* **Exact finite-field and lattice arithmetic (zero `u128`, zero `div`):**
  * **Poly1305 ($2^{130}-5$):** 5×26-bit limb bounds, exact schoolbook convolution, and branchless canonical reduction proved via a two-half (52-bit / 78-bit) exact integer telescope (`0 <= eval < 2^130 - 5`).
  * **Field25519 ($2^{255}-19$):** 10-limb alternating 26/25-bit `u64` arithmetic proved overflow-free and congruent mod $2^{255}-19$ via a 5-pair exact integer telescope, plus canonical 32-byte encoding (`bytes[31] < 128`).
  * **NIST P-256 (`secp256r1`, $p = 2^{256}-2^{224}+2^{192}+2^{96}-1$ and order $n$) & NIST P-384 (`secp384r1`, $p = 2^{384}-2^{128}-2^{96}+2^{32}-1$ and order $n$):** 8×32-bit (P-256) and 12×32-bit (P-384) canonical Montgomery $\mathbb{F}_p$ and $\mathbb{Z}/n\mathbb{Z}$ arithmetic with proved `canonical_mod_p` and `canonical_mod_n` invariants across all operations, straight-line constant-time Fermat inversions, complete exception-free Renes–Costello–Batina projective point addition/doubling ($a = -3$), unrolled 4-bit constant-time `select_window` scalar multiplication (zero secret branches, zero secret-indexed loads), strict SEC 1 compressed/uncompressed on-curve decoding, SP 800-56A ECDH, and FIPS 186-5 / RFC 6979 deterministic ECDSA (SHA-256 / SHA-384) with strict minimal ASN.1 DER parsing/encoding.
  * **ML-KEM-768 ($q = 3329$):** type-enforced canonical `CoeffQ` (`requires self.value < 3329`), proved zero-`div` Barrett reduction (`1,290,167 * 3329 + 1,353 = 2^32`), FIPS 203 §7.2/§7.3 key validation, and proved branchless implicit rejection.
  * **ML-DSA-65 ($q = 2^{23} - 2^{13} + 1 = 8{,}380{,}417$):** type-enforced `CoeffQ`, proved exact unscaled Solinas reduction (`2^23 = q + 8191`), proved `Power2Round` and `Decompose` reconstructions, and strict norm and canonical hint checks.
* **Hardware-accelerated + 4-block parallel bitsliced AES-128-GCM & AES-256-GCM with hardware CLMUL GHASH:** FIPS 197 AES-128 (10 rounds) and AES-256 (14 rounds) with runtime x86-64 AES-NI (`aesenc`/`aesenclast`, inline `cpuid`, zero dynamic linkage, single-block public & `Secret<u8>` plus 4-block pipelined GCTR), direct AArch64 ARMv8 AES (`aese`/`aesmc`, public & `Secret<u8>`), and a secrecy-polymorphic (`<const S: Secrecy>`) 4-block parallel bitsliced fallback (`native/aead/aes_hw.omg`, `aes256.omg`, Boyar–Peralta 115-gate S-box, zero lookup tables) paired with secrecy-polymorphic GHASH over $\text{GF}(2^{128})$ (`native/aead/ghash.omg`, checked `asm machine` `vclmul_step` hardware `vpclmulqdq`/`pmull` + BearSSL `bmul64` fallback) and proved 16-byte tag equality.
* **KDF & Password-Hashing suite:** RFC 5869 HKDF-SHA-256, HKDF-SHA-384, and HKDF-SHA-512 (proving rejected lengths leave caller memory untouched, with `derive_secret` paths), RFC 8018 PBKDF2-HMAC-SHA256 (`derive` & `derive_secret`), RFC 9106 Argon2id (zero-allocation caller workspace, zero hardware divisions, proved block-indexing bounds), and BLAKE3 1.8.2 keyed MAC & `derive_key` (`native/hash/blake3_modes.omg`).
* **Hybrid PQ KEM (RFC 10024) & HPKE Base Mode (RFC 9180):** [`native/pq/x25519_mlkem768.omg`](native/pq/x25519_mlkem768.omg) implements `X25519MLKEM768` (`0x11EC`, ML-KEM first, FIPS 203 §7.2/§7.3 checks + X25519 low-order rejection + linear `DecapsulationKey`). [`native/hpke/hpke.omg`](native/hpke/hpke.omg) implements RFC 9180 Base Mode (`DHKEM(X25519, HKDF-SHA256)` + `HKDF-SHA256` + `AES-256-GCM` / `ChaCha20Poly1305`) with compile-time role separation (`SenderContext` vs. `RecipientContext`), proved `compute_nonce` XOR encoding, monotonic `sender_seal`, proved RFC 9180 §5.2 failed-open `seq` preservation, and official RFC 9180 vectors.
* **SHA-2 constants, schedules, padding, and encoders:** all 64 (SHA-256) and 80 (SHA-512) cube-root round constants and the SHA-224/256/384/512 square-root IVs are proved directly from FIPS 180-4 prime lists; schedule loading/recurrence, padding markers, 64/128-bit bit lengths, and every output byte position are checked.
* **Proved zeroization and observable erasure:** native AEAD `open` proves every plaintext byte is zeroed on any authentication failure; `close` on every linear key handle and every ephemeral secret path (Poly1305 one-time keys, AES-256 round keys, HKDF PRKs, P-256 & P-384 ECDH/ECDSA secrets and RFC 6979 HMAC state, hybrid KEM / HPKE secrets, and `{crypto_entropy}` seeds) pairs proved zeroization with [`native/wipe.omg`](native/wipe.omg), which uses Omega's `FieldAccess::External` write policy over checked byte recasts so zero stores cannot be elided on normal return; HKDF proves rejected output lengths leave caller memory untouched.
* **Checked, proved SIMD without `Unsafe`:** [`native/aead/chacha20_simd.omg`](native/aead/chacha20_simd.omg) uses Omega's checked `asm machine` 4-lane vector operations (`reaches none`, zero `Unsafe`) with formally proved per-lane `ensures` contracts across every vector op, quarter-round half-step, diagonal alignment, initial-state addition, and 16-byte little-endian store ([Omega #30696](https://github.com/CathedralOS/Omega/issues/30696)). It lowers to SSE2 on x86-64, NEON on ARM64, and catalog semantics under Psi (~3.4× faster block function; wired directly into `chacha20` and `chacha20_poly1305`).
* **First-class opt-in secret handling (`reaches none`):** [`native/secret.omg`](native/secret.omg) and end-to-end `*_secret` cores across SHA-2, Keccak/SHA-3/SHAKE ([`native/hash/keccak_secret.omg`](native/hash/keccak_secret.omg)), HMAC-SHA-256/512, KMAC256, HKDF-SHA-256, ChaCha20-Poly1305, XChaCha20-Poly1305, AES-256-GCM (both `seal_secret` and `open_secret`, plus linear sessions), X25519, Ed25519, NIST P-256 & P-384 (ECDH & ECDSA), ML-KEM-768 ([`native/pq/ml_kem768_secret.omg`](native/pq/ml_kem768_secret.omg)), ML-DSA-65 ([`native/pq/ml_dsa65_secret.omg`](native/pq/ml_dsa65_secret.omg)), X25519MLKEM768, HPKE Base Mode (`sender_seal_secret` / `recipient_open_secret` / `recipient_commit_seq`), and [`native/wipe.omg`](native/wipe.omg) use Omega's ratified `Secret<T>` (`Classified<T, Secret>`) type and `select` primitive ([Omega #30622](https://github.com/CathedralOS/Omega/issues/30622)). Secret operations execute with compiler-enforced data-oblivious lowering (hardware `PSTATE.DIT` + `sb` gating on ARM64, no secret branches, no secret-indexed loads, no variable-time divisions) and never require `Declassification` inside `{crypto_native}`; only a caller that explicitly calls `|secret|::declassify(...)` must declare `reaches |secret|::Declassification`.
* **Proof-carrying code and zero dynamic linkage:** `make qualify` rebuilds representative x86-64 and ARM64 binaries with `--every-validator` (`TargetOperationCorrespondence`, `FixedFrameCorrespondence`, `FactTransportAccounting`), checks byte-for-byte identity against regular builds, and runs `readelf -d` / `readelf -lW` on all 35 `PURE_BINARIES` to guarantee zero dynamic sections and zero `INTERP`/`DYNAMIC` segments.
* **Pure-Omega constant-time disassembly gate:** [`tools/constant_time/`](tools/constant_time/) is a self-tested, zero-linkage Omega ELF64 + x86-64 + ARM64 instruction decoder. `make verify-constant-time` audits 18 x86-64 and ARM64 binaries for zero whole-binary `div`/`idiv`/`udiv`/`sdiv`, zero indirect branches/calls (`call`/`jmp` r/m, `br`/`blr`), and zero `msr DIT, #0` leaks, and enforces tight branch, register-indexed load, and AArch64 `PSTATE.DIT` + `sb` frame budgets across 267 secret and core policy entries (including 96 enforced / 101 total verified AArch64 DIT+SB secret frames) — covering hardware x86-64 AES-NI (`aes_hw.omg`) and SHA-NI (`compress32_hw.omg`), secrecy-polymorphic 4-block bitsliced AES-128/256, portable `bmul64` and x86-64 `vpclmulqdq` hardware GHASH, secrecy-polymorphic `chacha20` & `curve25519/scalar`, `chacha20_simd::block_simd` & `block_simd_secret`, in-place AEAD streams, end-to-end `Secret<T>` cores across SHA-2, Keccak/SHA-3/SHAKE (`keccak_secret`), HMAC-SHA-256/384/512, HKDF-SHA-256/384/512, PBKDF2-HMAC-SHA256, Argon2id, ChaCha20/HChaCha20, Poly1305, AES-128/256-GCM `seal_secret` & `open_secret`, X25519, Ed25519, NIST P-256 & P-384 (field, scalar, point, ECDH, ECDSA), ML-KEM-768 (`ml_kem768_poly`, `ml_kem768_secret`), ML-DSA-65 (`ml_dsa65_poly`, `ml_dsa65_pack`, `ml_dsa65_secret`), `X25519MLKEM768`, `HPKE`, [`native/secret.omg`](native/secret.omg), and [`native/wipe.omg`](native/wipe.omg).
* **External test oracles on live x86-64 and ARM64 runners:** RFC 4231, RFC 5869, RFC 6979, RFC 7748, RFC 8032, RFC 8439, RFC 9180, RFC 10024, NIST FIPS 180-4 / 186-5 / 197 / 203 / 204 / SP 800-38D / SP 800-56A / SP 800-185 ACVP vectors, official BLAKE3 1.8.2 vectors, Project Wycheproof edge cases, isolated fault-injection providers, and bidirectional OpenSSL 3 differential tests.

### Known boundaries (tracked upstream)

Observable zeroization of supplied slices ([Omega #30623](https://github.com/CathedralOS/Omega/issues/30623), via `FieldAccess::External`), single-step dynamic byte-slice readback ([Omega #30625](https://github.com/CathedralOS/Omega/issues/30625)), per-lane SIMD contract observations ([Omega #30696](https://github.com/CathedralOS/Omega/issues/30696)), nested-loop branchless PQ lowering ([Omega #30689](https://github.com/CathedralOS/Omega/issues/30689) / [PR #30720](https://github.com/CathedralOS/Omega/pull/30720)), first-class constant-time secret handling ([Omega #30622](https://github.com/CathedralOS/Omega/issues/30622)), checked packed crypto ISA operations on both public and `Secret` lanes ([Omega #30626](https://github.com/CathedralOS/Omega/issues/30626) / [PR #31248](https://github.com/CathedralOS/Omega/pull/31248)), secret-value preservation across compiler inlining ([Omega PR #31251](https://github.com/CathedralOS/Omega/pull/31251)), and recursive transparent mathematical equations in executable contracts ([Omega #30624](https://github.com/CathedralOS/Omega/issues/30624) / [PR #31364](https://github.com/CathedralOS/Omega/pull/31364) / [PR #31380](https://github.com/CathedralOS/Omega/pull/31380)) have all landed upstream and are used directly in `{crypto_native}`. Remaining proof boundaries (such as arbitrary-length multi-block streaming chunk invariance and algebraic group-law identities) are documented in [docs/proof-boundaries.md](docs/proof-boundaries.md).

## Start with a working consumer

| Task | Source | Build plan | Command |
| --- | --- | --- | --- |
| Authenticate a message (`reaches none`) | [`examples/native_mac/main.omg`](examples/native_mac/main.omg) | [`examples/native_mac/build.omg`](examples/native_mac/build.omg) | `make native_mac` |
| Encrypt & authenticate a record (OpenSSL 3) | [`examples/hosted_records/main.omg`](examples/hosted_records/main.omg) | [`examples/hosted_records/build.omg`](examples/hosted_records/build.omg) | `make hosted_records` |
| Generate OS-random keys across all native algorithms (`reaches Random`) | [`tests/entropy/main.omg`](tests/entropy/main.omg) | [`tests/entropy/build.omg`](tests/entropy/build.omg) | `make entropy && build/entropy/entropy` |

The root workspace [`build.omg`](build.omg) registers `crypto_native`, `crypto_entropy`, and `crypto_openssl`. When consuming this repository from a Git source, pin a full commit and select the package explicitly with `PackageSelection::Named { package: "crypto_native" }` (or `"crypto_entropy"` / `"crypto_openssl"`).

## Package catalog

### `{crypto_native}` (`reaches none`)

All modules accept borrowed byte slices, use fixed stack storage, require no allocator or OS services, and export length domains (e.g., `message.length in |hmac|::MessageLength`) for caller contracts.

| Module | Primary entry points | Notes |
| --- | --- | --- |
| [`hash/sha224.omg`](native/hash/sha224.omg) | `hash(input)`, `start()`, `update(...)`, `finish(...)` | Typed 28-byte digest; max 2⁶¹ − 1 bytes |
| [`hash/sha256.omg`](native/hash/sha256.omg) | `hash(input)`, `digest(input)`, `start()`, `update(...)`, `finish(...)` | Typed 32-byte digest or raw `[u8; 32]`; exports `can_append` |
| [`hash/sha512.omg`](native/hash/sha512.omg) | `hash(variant, input)`, `start(variant)`, `update(...)`, `finish(...)` | SHA-384, SHA-512, SHA-512/224, SHA-512/256; 128-bit bit length |
| [`hash/sha3.omg`](native/hash/sha3.omg), [`hash/keccak.omg`](native/hash/keccak.omg), [`hash/keccak_hw.omg`](native/hash/keccak_hw.omg) | `hash(variant, input)`, `start(variant)`, `update(...)`, `finish(...)`, `permute_arm64_hw`, `permute_secret_arm64_hw` | SHA3-224, SHA3-256, SHA3-384, SHA3-512 over standalone `keccak.omg` plus direct ARMv8.2 SHA-3 (`eor3`/`rax1`/`bcax`) hardware Keccak-f[1600] (public & `Secret<u64>`) |
| [`hash/keccak_secret.omg`](native/hash/keccak_secret.omg) | `keccak_f1600_secret`, `sha3_512_secret`, `shake256_prf33_128_secret`, `shake256_j_secret` | End-to-end `Secret<u64>` / `Secret<u8>` Keccak-f[1600], SHA3-512, and SHAKE256 sponge core for PQ secret paths |
| [`hash/shake.omg`](native/hash/shake.omg) | `expand(variant, input, output)`, `start`, `update`, `finish`, `read`, `close` | SHAKE128 / SHAKE256 linear `Absorber` -> `Reader` |
| [`hash/blake3.omg`](native/hash/blake3.omg), [`hash/blake3_modes.omg`](native/hash/blake3_modes.omg) | `hash(input)`, `keyed_hash(key, input)`, `derive_key(context, ikm)`, streaming `start`/`update`/`finish` | BLAKE3 1.8.2 unkeyed hash, 32-byte keyed MAC, and `derive_key` mode; max 4 TiB − 1 KiB |
| [`secret.omg`](native/secret.omg) | `equal_bytes`, `equal16_secret`, `equal32_secret`, `equal64_secret`, `select_u8`, `select_bytes` | Compiler-checked `Secret<T>` constant-time comparison and selection (`reaches none`) |
| [`wipe.omg`](native/wipe.omg) | `wipe(bytes)`, `wipe_secret(bytes)` | Observable `FieldAccess::External` zeroization for public and `Secret<u8>` slices |
| [`mac/hmac_sha256.omg`](native/mac/hmac_sha256.omg) | `sign(key, msg)`, `accept(key, msg, tag)`, `accept_secret(...)`, `authenticate`, `verify`, `verify_secret(...)` | Distinct 32-byte `Key<'s>` / `Tag` + raw byte and `Secret<bool8>` APIs |
| [`mac/hmac_sha384.omg`](native/mac/hmac_sha384.omg) | `sign(key, msg)`, `accept(key, msg, tag)`, `accept_secret(...)`, `authenticate`, `verify`, `verify_secret(...)` | Distinct 48-byte `Key<'s>` / `Tag` + raw byte and `Secret<bool8>` APIs (TLS 1.3 SHA-384 suites) |
| [`mac/hmac_sha512.omg`](native/mac/hmac_sha512.omg) | `sign(key, msg)`, `accept(key, msg, tag)`, `accept_secret(...)`, `authenticate`, `verify`, `verify_secret(...)` | Distinct 64-byte `Key<'s>` / `Tag` + raw byte and `Secret<bool8>` APIs |
| [`mac/kmac256.omg`](native/mac/kmac256.omg) | `sign(key, msg, custom)`, `accept(key, msg, custom, tag)`, `accept_secret(...)` | NIST SP 800-185 KMAC256 (L = 512 bits) with opt-in `Secret<bool8>` verification |
| [`kdf/hkdf_sha256.omg`](native/kdf/hkdf_sha256.omg), [`hkdf_sha384.omg`](native/kdf/hkdf_sha384.omg), [`hkdf_sha512.omg`](native/kdf/hkdf_sha512.omg) | `derive(salt, ikm, info, output)`, `derive_secret(salt, ikm, info, output)` | RFC 5869 Extract + Expand across SHA-256 (1–8160B), SHA-384 (1–12240B), SHA-512 (1–16320B); leaves `output` untouched on rejection |
| [`kdf/pbkdf2_hmac_sha256.omg`](native/kdf/pbkdf2_hmac_sha256.omg) | `derive(password, salt, iterations, output)`, `derive_secret(...)` | RFC 8018 §5.2 PBKDF2-HMAC-SHA256 with proved bounds and `Secret<u8>` output |
| [`kdf/argon2id.omg`](native/kdf/argon2id.omg) | `hash(password, salt, secret_key, ad, workspace, lanes, m_cost, t_cost, output)` | RFC 9106 Argon2id memory-hard password hashing (zero-alloc caller workspace, zero hardware `div`) |
| [`aead/chacha20_poly1305.omg`](native/aead/chacha20_poly1305.omg) | `seal(...)`, `seal_secret(...)`, `seal_secret_key(...)`, `open(...)`, `open_witnessed(...)`, `open_secret(...)` | RFC 8439 §2.8 AEAD; provably zeroes dynamic plaintext on failure; end-to-end `Secret<u8>` encryption and decryption |
| [`aead/xchacha20_poly1305.omg`](native/aead/xchacha20_poly1305.omg) | `seal(...)`, `seal_secret(...)`, `open(...)`, `open_witnessed(...)`, `open_secret(...)` | Extended 192-bit nonce XChaCha20-Poly1305 over HChaCha20 with end-to-end `Secret<u8>` encryption and decryption |
| [`aead/chacha20_simd.omg`](native/aead/chacha20_simd.omg) | `block_simd(key, counter, nonce)`, `block_simd_secret(...)` | Checked 4-lane `asm machine` SIMD (SSE2 / NEON / Psi) for public and `Secret<u32>` cores |
| [`aead/session.omg`](native/aead/session.omg) | `start(...)`, `seal(...)`, `seal_secret(...)`, `open(...)`, `open_secret(...)`, `close(move sender)` | Linear `AccessPlan` nonce-safe ChaCha20-Poly1305 `Sender` with end-to-end `Secret<u8>` encryption and decryption |
| [`aead/aes128_gcm.omg`](native/aead/aes128_gcm.omg), [`aead/aes128_gcm_session.omg`](native/aead/aes128_gcm_session.omg) | `seal(...)`, `seal_secret(...)`, `open(...)`, `open_witnessed(...)`, `open_secret(...)`, linear `Sender` | FIPS 197 4-block bitsliced AES-128 (10 rounds) + hardware CLMUL/portable GHASH + linear `AccessPlan` session |
| [`aead/aes256_gcm.omg`](native/aead/aes256_gcm.omg), [`aead/aes256_gcm_session.omg`](native/aead/aes256_gcm_session.omg) | `seal(...)`, `seal_secret(...)`, `open(...)`, `open_witnessed(...)`, `open_secret(...)`, linear `Sender` | FIPS 197 4-block bitsliced AES-256 (14 rounds) + hardware CLMUL/portable GHASH + linear `AccessPlan` session |
| [`curve25519/x25519.omg`](native/curve25519/x25519.omg) | `start(...)`, `public_key(...)`, `exchange(...)`, `scalarmult_secret(...)`, `exchange_secret(...)`, `diffie_hellman_secret(...)`, `close(move key)` | RFC 7748 X25519 over proved `Field25519`; rejects low-order points; end-to-end `Secret<u64>` Montgomery ladder + Fermat inversion |
| [`curve25519/ed25519.omg`](native/curve25519/ed25519.omg) | `from_seed(...)`, `public_key(...)`, `sign(...)`, `sign_secret(...)`, `sign_with_seed_secret(...)`, `verify(...)`, `close(move key)` | RFC 8032 Ed25519; strict canonical decoding, small-order rejection, and end-to-end `Secret<T>` signing (SHA-512 + comb scalar mul + scalar arithmetic) |
| [`p256/ecdh.omg`](native/p256/ecdh.omg) | `start(...)`, `public_key(...)`, `exchange(...)`, `exchange_secret(...)`, `diffie_hellman(...)`, `diffie_hellman_secret(...)`, `close(move key)` | NIST SP 800-56A ECDH P-256 over proved canonical Montgomery $\mathbb{F}_p$ & complete RCB projective arithmetic; rejects off-curve & infinity points; end-to-end `Secret<u64>` exchange |
| [`p256/ecdsa.omg`](native/p256/ecdsa.omg) | `start(...)`, `public_key(...)`, `sign(...)`, `sign_digest(...)`, `sign_secret(...)`, `sign_digest_secret(...)`, `sign_k_secret(...)`, `verify(...)`, `verify_digest(...)`, `verify_digest_der(...)`, `decode_der_signature(...)`, `encode_der_signature(...)`, `close(move key)` | FIPS 186-5 / RFC 6979 deterministic ECDSA P-256 (SHA-256) with strict minimal ASN.1 DER, SEC 1 key verification, and `Secret<u64>` EC + Fermat scalar-inversion signing |
| [`p384/ecdh.omg`](native/p384/ecdh.omg) | `start(...)`, `public_key(...)`, `exchange(...)`, `exchange_secret(...)`, `public_key_from_secret(...)`, `diffie_hellman(...)`, `diffie_hellman_secret(...)`, `close(move key)` | NIST SP 800-56A ECDH P-384 over proved 12×32-bit canonical Montgomery $\mathbb{F}_p$ & complete RCB projective arithmetic; rejects off-curve & infinity points; end-to-end `Secret<u64>` exchange |
| [`p384/ecdsa.omg`](native/p384/ecdsa.omg) | `start(...)`, `public_key(...)`, `sign(...)`, `sign_digest(...)`, `sign_secret(...)`, `sign_digest_secret(...)`, `sign_k_secret(...)`, `verify(...)`, `verify_digest(...)`, `verify_digest_der(...)`, `decode_der_signature(...)`, `encode_der_signature(...)`, `close(move key)` | FIPS 186-5 / RFC 6979 deterministic ECDSA P-384 (SHA-384) with strict minimal ASN.1 DER, SEC 1 key verification, and end-to-end `Secret<u64>` EC + Fermat scalar-inversion signing |
| [`pq/ml_kem768.omg`](native/pq/ml_kem768.omg) | `generate(...)`, `import_validated(...)`, `encapsulate_deterministic(...)`, `decapsulate(...)`, `decapsulate_secret(...)`, `close(move key)` | FIPS 203 ML-KEM-768 with §7.2/§7.3 validation, branchless implicit rejection, and end-to-end `Secret<T>` decapsulation via [`pq/ml_kem768_secret.omg`](native/pq/ml_kem768_secret.omg) |
| [`pq/ml_dsa65.omg`](native/pq/ml_dsa65.omg) | `generate(...)`, `from_bytes(...)`, `sign_deterministic(...)`, `sign_hedged(...)`, `prepare_sign_secret(...)`, `commit_attempt_secret(...)`, `respond_attempt_secret(...)`, `verify_pure(...)`, `close(move key)` | FIPS 204 ML-DSA-65 (deterministic, hedged, `externalMu`, and end-to-end `Secret<T>` Keccak + polynomial signing via [`pq/ml_dsa65_secret.omg`](native/pq/ml_dsa65_secret.omg) with caller-owned declassification) |
| [`pq/x25519_mlkem768.omg`](native/pq/x25519_mlkem768.omg) | `generate(...)`, `import_validated(...)`, `client_share(...)`, `encapsulate_deterministic(...)`, `decapsulate(...)`, `decapsulate_secret(...)`, `close(move key)` | RFC 10024 `X25519MLKEM768` (`0x11EC`) hybrid PQ KEM (ML-KEM first, 1216B/1120B/64B) with end-to-end `Secret<T>` decapsulation |
| [`hpke/hpke.omg`](native/hpke/hpke.omg) | `derive_keypair(...)`, `setup_base_sender_deterministic(...)`, `setup_base_recipient(...)`, `sender_seal(...)`, `sender_seal_secret(...)`, `recipient_open(...)`, `recipient_open_witnessed(...)`, `recipient_open_secret(...)`, `recipient_commit_seq(...)`, `sender_export(...)`, `recipient_export(...)`, `close_sender(...)`, `close_recipient(...)` | RFC 9180 HPKE Base Mode (`DHKEM(X25519, HKDF-SHA256)` + `HKDF-SHA256` + `AES-256-GCM` / `ChaCha20Poly1305`) with role-separated linear handles, proved failure zeroization, and end-to-end `Secret<u8>` seal/open |

### `{crypto_entropy}` (`reaches {system}/random::Random`)

| Module | Entry points | Role |
| --- | --- | --- |
| [`entropy/random.omg`](entropy/random.omg) | `fill_random_bytes`, `fill_array16`, `fill_array32`, `clear_array`, `clear_slice` | Fail-closed Linux `getrandom` byte generation (zero FFI, zero dynamic linkage) |
| [`entropy/keygen.omg`](entropy/keygen.omg) | `generate_aead_key`, `generate_aead_key_secret`, `generate_aes128_key`, `generate_xchacha20_nonce`, `generate_x25519_keypair`, `generate_ed25519_keypair`, `generate_p256_ecdh_keypair`, `generate_p256_ecdsa_keypair`, `generate_p384_ecdh_keypair`, `generate_p384_ecdsa_keypair`, `generate_ml_kem768_keypair`, `encapsulate_ml_kem768`, `generate_ml_dsa65_keypair`, `sign_ml_dsa65_hedged`, `generate_x25519_mlkem768_keypair`, `encapsulate_x25519_mlkem768`, `generate_hpke_keypair`, `generate_hpke_ephemeral_ikm` | End-to-end OS-random keygen, KEM/hybrid encapsulation, HPKE seeding, and hedged PQ signing |

### `{crypto_openssl}` (`reaches ForeignCodeExecution`)

Requires Linux x86-64 and `libcrypto.so.3` with versioned `OPENSSL_3.0.0` symbols.

| Module | Entry points | Role |
| --- | --- | --- |
| [`openssl/digest.omg`](openssl/digest.omg) | `sha256`, `sha384`, `sha512`, `websocket_challenge` | Hosted OpenSSL 3 digests (check `Digest.length` before reading `Digest.bytes`) |
| [`openssl/session.omg`](openssl/session.omg) | `start`, `seal`, `open`, `close`, `erase` | Managed ephemeral AEAD sender (`RAND_priv_bytes`, budget `1..2²⁴`, `OPENSSL_cleanse`) |
| [`openssl/aead.omg`](openssl/aead.omg) | `seal_with_nonce`, `open` | Explicit-nonce OpenSSL 3 AES-256-GCM and ChaCha20-Poly1305 interoperability API |
| [`openssl/mac.omg`](openssl/mac.omg) | `sign_sha256`, `accept_sha256`, `sha256`, `verify_sha256`, `stun_integrity`, `verify_stun_integrity` | Hosted HMAC-SHA-256 and STUN RFC 8489 `MESSAGE-INTEGRITY` |
| [`openssl/stun.omg`](openssl/stun.omg) | `derive_sha256`, `derive_legacy`, `clear` | RFC 8489 STUN/TURN long-term credential key derivation |

## Verification and benchmarks

Toolchain: [Omega `c4a630c048fa`](https://github.com/CathedralOS/Omega/tree/c4a630c048faaecd036aa098799f96b38782daa8) with its matching core library, GNU Make 4.2+, and GNU `timeout`. From a sibling Omega checkout built with `cargo build --locked --release -p omega`:

```console
export OMEGA_LIBRARY_ROOT="$PWD/../Omega/source/library"
export OMEGA="$PWD/../Omega/target/release/omega"
make -j2 qualify
```

| Target | What it runs |
| --- | --- |
| `make verify-workspace` | Checks formatting and proof-verifies all three packages (`native`, `entropy`, `openssl`) with zero warnings |
| `make verify-native` | Native + Psi vectors, AEAD, Curve25519, NIST P-256 & P-384, RSA, ML-KEM-768, ML-DSA-65, X25519MLKEM768, HPKE Base Mode, `{crypto_entropy}` live OS-random tests, reference models, and 32×1 MB SHA-256 |
| `make verify-openssl` | OpenSSL 3 digests, AEAD, managed sessions, MAC, STUN/TURN, and isolated null-provider refusal |
| `make verify-differential` | Native vs. OpenSSL 3 across hashes, HMAC-SHA-256/384/512, HKDF-SHA-256/384/512, PBKDF2-HMAC-SHA256, KMAC, 131 ChaCha20-Poly1305, 131 AES-128-GCM, 131 AES-256-GCM, X25519, Ed25519, 16 P-256 ECDH/ECDSA-SHA256 DER, and 16 P-384 ECDH/ECDSA-SHA384 DER cases |
| `make verify-rejections` | All 108 `tests/compile_fail/` misuse cases (including 8 AES-128-GCM, 10 P-256, 10 P-384 ECDH/ECDSA, 2 AArch64 DIT, and 4 `Secret<T>` non-interference rejections) and exact diagnostic checks |
| `make verify-faults` | Isolated Omega fault providers testing OpenSSL wrapper error paths without `libcrypto` |
| `make verify-comparison` | Byte-for-byte hash check of reviewed constant-time MAC comparison binaries on x86-64 and ARM64 |
| `make verify-constant-time` | Pure-Omega binary disassembly gate across 18 x86-64 + ARM64 binaries (267 policy entries, 0 divisions, 0 indirect branches, 0 `msr DIT, #0`, 96 enforced / 101 total AArch64 `PSTATE.DIT` + `sb` secret frames verified) |
| `make verify-timing-check` | Pure-Omega `dudect`-style Welch *t*-test empirical timing audit (`tools/timing_check/`) with leaky negative control and 20 primitives (`|t| < 4.50`, run live on both x86-64 and ARM64 CI) |
| `make fuzz` | Pure-Omega deterministic seeded property & adversarial fuzz suite (`tests/fuzz/`) covering hashes, MACs, AEADs, Curve25519, NIST P-256, NIST P-384, ML-KEM-768, and ML-DSA-65 |
| `make benchmark` | 24 deterministic checksum-pinned workloads (SHA-2/3, HMAC, ChaCha20 portable vs. SIMD, AEAD, Curve25519, PQ, HPKE) |
| `make compare-benchmarks BASELINE=before.csv` | Pure-Omega comparator checking workload identity, checksums, and 25% regression ceiling |
| `make -j2 qualify` | Everything above + ARM64 cross-builds + `readelf` zero-linkage checks on 35 binaries + `--every-validator` byte-for-byte PCC verification |

Further reading: [SECURITY.md](SECURITY.md) · [docs/architecture.md](docs/architecture.md) · [docs/verification.md](docs/verification.md) · [docs/proof-boundaries.md](docs/proof-boundaries.md) · [docs/qualification.md](docs/qualification.md) · [AGENTS.md](AGENTS.md)
