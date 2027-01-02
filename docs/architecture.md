# Architecture and Source Guide

Choose the package at build time. The [native plan](../native/build.omg) (`{crypto_native}`) imports no provider (`reaches none`). The [entropy plan](../entropy/build.omg) (`{crypto_entropy}`) delegates only `{system}/random::Random` (direct Linux `getrandom`, zero FFI). The [hosted plan](../openssl/build.omg) (`{crypto_openssl}`) enables `ForeignCodeExecution` and registers OpenSSL 3 bindings. A consumer must delegate each authority explicitly in its `build.omg`. Neither `{crypto_native}` nor `{crypto_openssl}` calls the other; the [differential suite](../tests/differential/build.omg) brings them together to cross-check outputs.

## Package layout (`{crypto_native}`, `reaches none`)

| Directory / File | Modules | Role & key invariants |
| --- | --- | --- |
| [`native/secret.omg`](../native/secret.omg), [`native/wipe.omg`](../native/wipe.omg) | `secret.omg`, `wipe.omg` | Compiler-checked `Secret<T>` (`Classified<T, Secret>`) comparisons/selections (`equal_bytes`, `equal16/32/64_secret`, `is_all_zero`, `select_u8/u32/u64`, `cswap_secret_u64`, `select_bytes`) and observable `FieldAccess::External` zeroization (`wipe`, `wipe_secret`). |
| [`native/hash/`](../native/hash/) | `sha224.omg`, `sha256.omg`, `sha512.omg`, `sha3.omg`, `shake.omg`, `blake3.omg`, `blake3_modes.omg`, `keccak_secret.omg`, `domains.omg`, `sha2/*` (including `compress32_hw.omg`) | FIPS 180-4 SHA-2 (proved cube-root constants, square-root IVs, schedule recurrence, padding, and encoders; runtime x86-64 SHA-NI `sha256rnds2`/`sha256msg1`/`sha256msg2` + direct AArch64 ARMv8 SHA-2 `sha256h`/`sha256h2`/`sha256su0`/`sha256su1`; streaming `Secret<u64>` SHA-512 in `sha512.omg`/`compress64.omg`), FIPS 202 SHA-3/SHAKE (plus `Secret<u64>` Keccak-f[1600]/SHA3-512/SHAKE256 in `keccak_secret.omg`), and BLAKE3 1.8.2 (unkeyed, keyed MAC, and `derive_key`). |
| [`native/mac/`](../native/mac/) | `hmac_sha256.omg`, `hmac_sha384.omg`, `hmac_sha512.omg`, `kmac256.omg`, `hmac_pads.omg`, `comparison.omg` | Typed `Key<'s>`/`Tag` MACs across SHA-256/384/512 and KMAC256 with fixed-width constant-time comparison (`comparison.omg`) and opt-in `accept_secret`/`verify_secret` returning `Secret<bool8>`. |
| [`native/kdf/`](../native/kdf/) | `hkdf_sha256.omg`, `hkdf_sha384.omg`, `hkdf_sha512.omg`, `pbkdf2_hmac_sha256.omg`, `argon2id.omg` | RFC 5869 HKDF-SHA-256/384/512 (`derive` and `derive_secret`, proving rejected output lengths leave caller memory untouched), RFC 8018 PBKDF2-HMAC-SHA256 (`derive` and `derive_secret`), and RFC 9106 Argon2id (zero-allocation caller workspace, zero hardware divisions). |
| [`native/aead/`](../native/aead/) | `chacha20.omg`, `chacha20_simd.omg`, `poly1305.omg`, `chacha20_poly1305.omg`, `xchacha20_poly1305.omg`, `session.omg`, `aes_hw.omg`, `aes256.omg`, `ghash.omg`, `aes128_gcm.omg`, `aes128_gcm_session.omg`, `aes256_gcm.omg`, `aes256_gcm_session.omg` | Secrecy-polymorphic (`<const S: |secret|::Secrecy>`) ChaCha20, bitsliced AES-128/256, & GHASH cores, checked hardware x86-64 AES-NI (`aesenc`/`aesenclast`, public & `Secret<u8>`, 4-block pipelined GCTR) & direct AArch64 ARMv8 AES (`aese`/`aesmc`), proved 4-lane checked SIMD SSE2/NEON ChaCha20, XChaCha20-Poly1305, checked `vclmul_step` hardware `vpclmulqdq`/`pmull` + BearSSL `bmul64` GHASH, linear `AccessPlan` nonce-monotonic sessions, proved dynamic-slice failure zeroization, and symmetric `seal_secret` / `open_secret` across all AEADs and sessions. |
| [`native/curve25519/`](../native/curve25519/) | `field.omg`, `scalar.omg`, `x25519.omg`, `ed25519_table.omg`, `ed25519.omg` | Proved 10-limb `Field25519` ($2^{255}-19$) and secrecy-polymorphic `scalar.omg` (mod $L$), RFC 7748 X25519 (`exchange`, `exchange_secret`, `scalarmult_secret`), and RFC 8032 Ed25519 (`sign`, `sign_secret`, `verify`) with 2×4-way Niels comb precomputation, low-order/small-order rejection, and end-to-end `Secret<u64>` arithmetic. |
| [`native/p256/`](../native/p256/) | `field.omg`, `scalar.omg`, `point.omg`, `ecdh.omg`, `ecdsa.omg` | Proved 8×32-bit canonical Montgomery $\mathbb{F}_p$ and $\mathbb{Z}/n\mathbb{Z}$, complete Renes–Costello–Batina projective addition/doubling ($a = -3$), 16-entry constant-time fixed-window scalar multiplication, strict SEC 1 decoding, SP 800-56A ECDH (`exchange`, `exchange_secret`), and RFC 6979 ECDSA-SHA-256 (`sign`, `sign_secret`, `sign_k_secret`, strict minimal DER). |
| [`native/p384/`](../native/p384/) | `field.omg`, `scalar.omg`, `point.omg`, `ecdh.omg`, `ecdsa.omg` | Proved 12×32-bit canonical Montgomery $\mathbb{F}_p$ and $\mathbb{Z}/n\mathbb{Z}$, complete Renes–Costello–Batina projective arithmetic, 16-entry fixed-window scalar multiplication, strict SEC 1 decoding, SP 800-56A ECDH (`exchange`, `exchange_secret`), and RFC 6979 ECDSA-SHA-384 (`sign`, `sign_secret`, `sign_k_secret`, strict minimal DER). |
| [`native/rsa/`](../native/rsa/) | `bigint.omg`, `rsa.omg` | RFC 8017 RSA-2048/3072/4096 public verification (`RSASSA-PSS` with SHA-256/384/512 and `RSASSA-PKCS1-v1_5`) over verified multi-limb Montgomery exponentiation. |
| [`native/pq/`](../native/pq/) | `ml_kem768_poly.omg`, `ml_kem768.omg`, `ml_kem768_secret.omg`, `ml_dsa65_poly.omg`, `ml_dsa65_pack.omg`, `ml_dsa65.omg`, `ml_dsa65_secret.omg`, `x25519_mlkem768.omg` | FIPS 203 ML-KEM-768 (polynomial ring/NTT/sampling/codecs in `ml_kem768_poly.omg`, K-PKE/validation/linear handle in `ml_kem768.omg`, end-to-end `Secret<T>` decapsulation + FO re-encryption in `ml_kem768_secret.omg`), FIPS 204 ML-DSA-65 (ring/NTT/Power2Round/Decompose in `ml_dsa65_poly.omg`, SHAKE sampling & strict bit-packing codecs in `ml_dsa65_pack.omg`, KeyGen/Sign/Verify/linear handle in `ml_dsa65.omg`, `Secret<T>` signing core in `ml_dsa65_secret.omg`), and RFC 10024 `X25519MLKEM768` (`0x11EC`) hybrid KEM. |
| [`native/hpke/`](../native/hpke/) | `hpke.omg` | RFC 9180 HPKE Base Mode (`DHKEM(X25519, HKDF-SHA256)` + `HKDF-SHA256` + `AES-256-GCM` / `ChaCha20Poly1305`) with compile-time role separation (`SenderContext` vs. `RecipientContext`), `sender_seal`/`sender_seal_secret`, `recipient_open`/`recipient_open_secret`/`recipient_commit_seq`, and `*_export`/`*_export_secret`. |

## First-class `Secret<T>` and caller-owned declassification

All secret-handling cores inside `{crypto_native}` keep `reaches none` — there are zero calls to `|secret|::declassify` anywhere under `native/`. Secret scalars (`Secret<u8>`, `Secret<u32>`, `Secret<u64>`, `Secret<bool8>`) flow end-to-end through modular arithmetic, elliptic-curve ladders/windows, bitsliced AES, GHASH, Poly1305, ChaCha20, SHA-512, Keccak-f[1600], ML-KEM-768, and ML-DSA-65:

* On AArch64 (`linux_arm64`, `macos_arm64`), the compiler automatically wraps every machine operating on `Secret<T>` in `mrs X, DIT; msr DIT, #1; sb; ...; msr DIT, X` (verified both statically by [`tools/constant_time/`](../tools/constant_time/) and on live ARM64 silicon by [`tests/aarch64_dit/`](../tests/aarch64_dit/)).
* Where a protocol requires branching on a secret-derived predicate (ML-DSA-65 Fiat–Shamir rejection sampling or RFC 9180 §5.2 conditional `RecipientContext.seq` increment), `{crypto_native}` returns a sealed `Secret<bool8>` (with branchlessly zeroed failure outputs) and lets the caller own the explicit `|secret|::declassify` boundary (`reaches |secret|::Declassification`).

## Trace an OS-entropy operation (`{crypto_entropy}`)

* [`entropy/build.omg`](../entropy/build.omg) delegates only `{system}/random::Random` (direct Linux `getrandom` syscalls, zero FFI, zero dynamic linkage).
* [`entropy/random.omg`](../entropy/random.omg) fills caller-owned buffers fail-closed and zeroes partial output on error.
* [`entropy/keygen.omg`](../entropy/keygen.omg) provisions fresh keys across AEAD, X25519, Ed25519, P-256, P-384, ML-KEM-768, ML-DSA-65, X25519MLKEM768, and HPKE directly over `{crypto_native}`.

## Trace a hosted operation (`{crypto_openssl}`)

* [`openssl/session.omg`](../openssl/session.omg) owns issuance, key lifetime, nonce reservations, and exhaustion.
* [`openssl/aead.omg`](../openssl/aead.omg) stages output and checks provider results; plaintext is exposed only on authentication success.
* [`openssl/digest.omg`](../openssl/digest.omg), [`openssl/mac.omg`](../openssl/mac.omg), and [`openssl/stun.omg`](../openssl/stun.omg) handle bounds and protocol-specific formatting.
* [`openssl/ffi/`](../openssl/ffi/) declares the versioned `libcrypto.so.3` (`OPENSSL_3.0.0`) symbols; [`tests/faults/`](../tests/faults/) compiles the wrappers against synthetic Omega fault providers.

## Choose a check

| Change | Start here | Check |
| --- | --- | --- |
| Public names, imports, or authority | [Runnable consumers](../examples/) | `make verify-examples` |
| Domain, lifetime, access policy, or `Secret<T>` non-interference | [Rejected consumers](../tests/compile_fail/) | `make verify-rejections` |
| Native implementation | [Published vectors](../tests/native/), [secret suite](../tests/secret/), [reference models](../tests/reference/), [differential tests](../tests/differential/) | `make verify-native verify-differential` |
| Secret-touching machine code & AArch64 DIT+SB frames | [Pure-Omega ELF64/x86-64/ARM64 disassembly gate](../tools/constant_time/) | `make verify-constant-time` |
| Empirical timing non-leakage | [Pure-Omega Welch *t*-test harness](../tools/timing_check/) | `make verify-timing-check` |
| Hosted wrapper or ABI | [Real records](../tests/aead/), [null provider](../tests/unavailable/), [synthetic failures](../tests/faults/) | `make verify-openssl verify-faults` |

Finish with `make qualify`. See [docs/verification.md](verification.md) for proof coverage, [docs/proof-boundaries.md](proof-boundaries.md) for compiler proof limits, and [docs/qualification.md](qualification.md) for release criteria.
