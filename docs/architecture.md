# Source guide

Choose the package at build time. The [native plan](../native/build.omg)
imports no provider. The [hosted plan](../openssl/build.omg) enables foreign
execution and registers the OpenSSL bindings. A consumer must delegate this
authority explicitly. Neither package calls the other. The
[differential consumer](../tests/differential/build.omg) brings them
together to compare results.

## Trace a native operation

* [HKDF](../native/kdf/hkdf_sha256.omg) extracts once and passes the
  previous block, context and counter separately to
  [HMAC](../native/mac/hmac_sha256.omg). HMAC feeds these slices through
  [SHA-256](../native/hash/sha256.omg) without building a combined buffer.
  The input domains follow this same chain. SHA-256 sets the byte limit,
  HMAC reserves 64 bytes for the inner pad and HKDF reserves another
  33 bytes for the previous block and counter.
* [HMAC-SHA-512](../native/mac/hmac_sha512.omg) uses the full SHA-512
  digest. Both HMAC modules hash keys longer than their own block first,
  then share the private [pad builder](../native/mac/hmac_pads.omg).
  The block size is fixed at compile time. Each module owns its key and
  tag types, input limits and choice of hash.
* [SHA-224](../native/hash/sha224.omg) shares the SHA-256 stream and
  [32-bit block transform](../native/hash/sha2/compress32.omg).
  The [round constant specification](../native/hash/sha2/constants32.omg)
  checks the table used by both variants against exact cube-root bounds.
  [SHA-512 and its variants](../native/hash/sha512.omg) share a
  [64-bit transform](../native/hash/sha2/compress64.omg). The stream
  modules choose the variant, buffer input and decide when to compress.
  The [32-bit padding helpers](../native/hash/sha2/padding32.omg)
  place the marker and clear the two possible zero ranges. The SHA-256 module
  issues its own initial state and a private alternate state for the
  SHA-224 wrapper. Both initial word sets are checked.
* The [32-bit encoder](../native/hash/sha2/encode32.omg) serializes eight
  words in order. SHA-224 keeps the first 28 bytes. The [64-bit encoder](../native/hash/sha2/encode64.omg)
  clears unused words and the low half of the fourth word for SHA-512/224
  before serializing all 64 bytes. Fixed positions let Omega check the
  complete byte layout against the supplied final words.
* [SHA-3](../native/hash/sha3.omg), [SHAKE](../native/hash/shake.omg) and
  [KMAC256](../native/mac/kmac256.omg) use the pinned Omega core's
  [Keccak sponge](https://github.com/CathedralOS/Omega/blob/194d93dc1b9b081a86451f043929d1c2e3c999fc/source/library/core/cryptography/sha3.omg).
  The [hash domains](../native/hash/domains.omg) describe cursor, phase and
  width constraints. Each access plan names its issuers, writers and
  consumers alongside the type. Only SHAKE finalization can issue a reader,
  even when another sponge already has a valid squeezing cursor.
* [BLAKE3](../native/hash/blake3.omg) uses the same [portable Omega core](https://github.com/CathedralOS/Omega/blob/194d93dc1b9b081a86451f043929d1c2e3c999fc/source/library/core/cryptography/blake3_portable.omg)
  on both targets. Its input loop stops at chunk counter `0xffffffff`.
  The wrapper allows at most that many 1,024-byte chunks. The final full
  block stays buffered until more input arrives, so the largest admitted
  message finishes with counter `0xfffffffe`. Recheck this bound, the
  fixed stack and the [official vectors](../tests/reference/blake3_vectors.omg)
  when updating Omega.
* Both MACs compare full tags using [fixed-width comparison](../native/mac/comparison.omg).
  The `matches` predicates describe byte equality in the original arrays.
  The `difference` machines reduce XOR differences with OR. Only the final
  result decides acceptance. See [checked properties](verification.md#what-omega-checks).
  Keep tag types separate at the protocol boundary.
* [Native ChaCha20-Poly1305](../native/aead/chacha20_poly1305.omg) combines
  pure-Omega [ChaCha20](../native/aead/chacha20.omg) (proved quarter-round
  ARX steps and counter-overflow impossibility) with pure-Omega
  [Poly1305](../native/aead/poly1305.omg) (proved 5×26-bit field arithmetic
  and canonical reduction modulo $2^{130}-5$). [Checked SIMD ChaCha20](../native/aead/chacha20_simd.omg)
  provides a 4-lane `asm machine` fast path (`vpaddd`, `vpxor_u32x4`, `vpor_u32x4`,
  `vpslld`, `vpsrld`, `vpshufd`, `vstore_le_u32x4`) lowering to SSE2 on x86-64,
  NEON on ARM64, and catalog semantics in Psi. [Native AEAD sessions](../native/aead/session.omg)
  wrap this in a linear `Sender<'storage>` enforced by `AccessPlan` with
  strictly monotonic nonce reservation, proved key wipe on `close`, and
  proved plaintext buffer zeroization on any authentication failure.
* [Native AES-256-GCM](../native/aead/aes256_gcm.omg) combines bitsliced
  constant-time [AES-256](../native/aead/aes256.omg) (Boyar–Peralta tower-field
  S-box, zero lookup tables, zero branches) with branchless table-free
  [GHASH](../native/aead/ghash.omg) over $\text{GF}(2^{128})$ and a linear
  `AccessPlan`-enforced [session](../native/aead/aes256_gcm_session.omg) with
  strictly monotonic nonce reservation and proved key/plaintext zeroization.
* [Field25519](../native/curve25519/field.omg), [X25519](../native/curve25519/x25519.omg),
  [scalars mod L](../native/curve25519/scalar.omg), and
  [Ed25519](../native/curve25519/ed25519.omg) implement pure-Omega elliptic
  curve key agreement and signatures over 10-limb 26/25-bit `u64` field
  arithmetic and proved SHA-512, with strict canonical decoding, low-order
  rejection, and linear `AccessPlan`-enforced `SecretKey` and `SigningKey`
  handles that prove key/seed zeroization on `close`.
* [ML-KEM-768](../native/pq/ml_kem768.omg) (FIPS 203) and
  [ML-DSA-65](../native/pq/ml_dsa65.omg) (FIPS 204) implement pure-Omega
  post-quantum KEM and signatures over SHA-3/SHAKE with type-enforced
  canonical polynomial coefficients (`CoeffQ`), branchless zero-`div` modular
  arithmetic (Barrett mod 3329 and Solinas mod $2^{23}-2^{13}+1$), proved
  NTT/INTT bounds, FIPS 203 §7.2/§7.3 key validation, branchless implicit
  rejection, proved `Power2Round`/`Decompose`, strict norm and canonical hint
  decoding, and linear `AccessPlan`-enforced `DecapsulationKey` and
  `SigningKey` handles that prove backing key zeroization on `close`.

## Trace an OS-entropy operation

* [`{crypto_entropy}`](../entropy/build.omg) delegates only `{system}/random::Random`
  (direct Linux `getrandom` syscalls, zero FFI, zero dynamic linkage).
  [random.omg](../entropy/random.omg) fills caller-owned buffers fail-closed
  and zeroes partial output on error; [keygen.omg](../entropy/keygen.omg)
  provisions fresh keys, ML-KEM-768 encapsulations, and hedged ML-DSA-65
  signatures directly over `{crypto_native}`.

## Trace a hosted operation

* [Session](../openssl/session.omg) owns issuance, key lifetime, nonce
  reservations and exhaustion. [AEAD](../openssl/aead.omg) stages output
  and checks provider results. Only successful authentication makes
  plaintext available to the caller.
* [Digests](../openssl/digest.omg), [MACs](../openssl/mac.omg) and
  [STUN credentials](../openssl/stun.omg) handle their own bounds and
  protocol-specific formatting.
* [FFI declarations](../openssl/ffi/) specify the trusted call signatures.
  [Bindings](../openssl/ffi/bindings.omg) select the target, library and
  versioned symbols. The [fault fixture](../tests/faults/) compiles the
  wrappers with the same declarations and substitutes Omega providers.

## Choose a check

| Change | Start here | Check |
| --- | --- | --- |
| Public names, imports or authority | [Runnable consumers](../examples/) | `make verify-examples` |
| Domain, lifetime or access policy | [Rejected consumers](../tests/compile_fail/) and a valid use in the matching suite | `make verify-rejections` |
| Native implementation | [Published vectors](../tests/native/), [executable reference](../tests/reference/) and [provider comparisons](../tests/differential/) | `make verify-native verify-differential` |
| Secret-touching machine code | [Pure-Omega constant-time disassembly gate](../tools/constant_time/) across x86-64 and ARM64 | `make verify-constant-time` |
| Hosted wrapper or ABI | [Real records](../tests/aead/), [null provider](../tests/unavailable/) and [synthetic failures](../tests/faults/) | `make verify-openssl verify-faults` |

Finish with `make qualify`. See the [verification record](verification.md)
for the limits of the proofs and the [qualification checklist](qualification.md)
for release evidence.
