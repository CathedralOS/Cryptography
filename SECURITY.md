# Security boundaries

## Deployment

Production qualification is pending. Follow the [release checklist](docs/qualification.md)
to identify the reviewed revision, platform, and provider before deployment.

The `{crypto_openssl}` package targets Linux x86-64. The `{crypto_native}` and
`{crypto_entropy}` packages target Linux x86-64 and Linux ARM64. Select the
package explicitly in the consumer's build plan; no package silently switches
implementations or delegates extra authority. In hosted applications where
policy requires a maintained provider, prefer `{crypto_openssl}` and enforce
deployment policy outside these packages. Never retry a failed operation with a
different algorithm, configuration, or provider.

* `{crypto_openssl}` runs with process privileges (`reaches ForeignCodeExecution`).
  Trust the dynamic loader, `libcrypto.so.3`, provider modules, and process
  configuration. OpenSSL may read configuration and load modules; a missing
  library or symbol prevents program startup. The package uses the default
  OpenSSL library context and makes no FIPS mode assertion.
* `{crypto_native}` (`reaches none`) uses checked Omega code, including the
  matching Omega core library, with zero FFI and zero dynamic linkage. Treat
  the compiler, proof checker, code generator, runtime, and hardware as
  trusted.
* `{crypto_entropy}` (`reaches {system}/random::Random`) reads OS entropy
  through direct Linux `getrandom` syscalls with zero FFI and zero dynamic
  linkage. Trust the Linux kernel CSPRNG. Any entropy failure terminates key
  generation fail-closed and zeroes partial caller-owned key storage.
* All `{crypto_native}` keyed primitives (HMAC, KMAC256, HKDF, ChaCha20-Poly1305,
  AES-256-GCM, X25519, Ed25519, ML-KEM-768, and ML-DSA-65) are new
  implementations. Require independent review of the code, target binaries, and
  protocol integration before using them to protect production secrets. There
  is no certification or complete functional correctness proof. The
  [verification notes](docs/verification.md) and
  [proof boundaries](docs/proof-boundaries.md) distinguish proved contracts
  from tested behavior.

## Secrets, keys, and protocols

Use a trusted cryptographic random source for keys and nonces. `{crypto_native}`
expects the caller to supply keys and randomness (or use `{crypto_entropy}` to
provision them from OS entropy). `{crypto_openssl}` can generate ephemeral
session keys via `RAND_priv_bytes`. None of the packages stretch passwords,
manage key distribution/PKI, or provide replay protection.

* **Digests and MACs:** A bare digest is useful only with an independently
  trusted expected value. Authenticate the complete framed message, including
  protocol version and context. Reject malformed tag lengths before entering
  fixed-size verification APIs. Bind the algorithm to the protocol context —
  HMAC-SHA-512 and KMAC256 both produce 64-byte tags (their typed APIs
  distinguish them, raw byte slices do not).
* **Key exchange and signatures (`{crypto_native}`):**
  * **X25519 (RFC 7748):** `exchange` performs contributory key agreement,
    rejects low-order peer points that produce the all-zero shared secret, and
    clears output storage on failure. Always derive symmetric keys from the
    shared secret with a KDF (such as HKDF-SHA-256) bound to both public keys
    and protocol context.
  * **Ed25519 (RFC 8032):** `verify` enforces strict canonical point and scalar
    decoding ($y < p$, $S < L$, rejecting negative zero and small-order public
    keys) to prevent signature malleability and small-order forgery.
  * **ML-KEM-768 (FIPS 203):** `encapsulate_deterministic` and
    `import_validated` enforce FIPS 203 §7.2/§7.3 modulus and hash validation;
    `decapsulate` implements branchless implicit rejection ($J(z \| c)$).
  * **ML-DSA-65 (FIPS 204):** `verify_pure` enforces strict $\infty$-norm
    bounds and canonical hint encodings; prefer hedged signing
    (`sign_ml_dsa65_hedged` in `{crypto_entropy}`) when fresh OS randomness is
    available.
* **Timing and erasure boundaries:** Tag comparisons and secret arithmetic in
  `{crypto_native}` are audited on emitted x86-64 and ARM64 machine code by
  [`tools/constant_time/`](tools/constant_time/) (182 policy entries across 18
  binaries, including X25519/Ed25519 and NIST P-256/P-384 scalar multiplication and
  signing, 100% of ML-KEM-768 and ML-DSA-65 NTT/INTT/basemul/decryption/signing
  loops, `native/secret.omg`, all opt-in `*_secret` routines including 4-lane
  checked SIMD `Secret<u32>` ChaCha20/HChaCha20, and `native/wipe.omg`, with
  zero `div`/`idiv`/`udiv`/`sdiv`, zero indirect branches/calls, and zero S-box
  tables in AES-256-GCM). Omega provides first-class `Secret<T>` /
  `Classified<T, S>` data-oblivious lowering including packed SIMD over
  `Secret` lanes
  ([Omega #30622](https://github.com/CathedralOS/Omega/issues/30622),
  [Omega PR #31142](https://github.com/CathedralOS/Omega/pull/31142)), exposed
  across opt-in `*_secret` APIs and [`native/secret.omg`](native/secret.omg).
  Native `close` consumers, ephemeral Poly1305 one-time keys, AES-256 round
  keys and 4-block bit-plane schedules (`RoundKeys64` via
  `BitPlanes64::Observable`) / keystream blocks, AES-GCM `H` and `J0` masks,
  Ed25519 expanded seeds and nonces, ML-KEM-768 / ML-DSA-65 ephemeral keys,
  nonces, and secret polynomials (`CoeffQ` via `CoeffQ::Observable`), HKDF
  PRKs, dynamic AEAD failure paths, and `{crypto_entropy}` seeds pair proved
  zeroization with [`native/wipe.omg`](native/wipe.omg), which uses Omega's
  `FieldAccess::External` write policy over checked byte recasts and direct
  `LayoutStorage` views (`BitPlanes64` for AES-256 schedules and refined
  `CoeffQ` for ML-KEM-768 / ML-DSA-65 polynomials via
  [Omega PR #31116](https://github.com/CathedralOS/Omega/pull/31116)) so stores
  to the supplied storage cannot be elided on normal return; hosted OpenSSL
  wrappers call `OPENSSL_cleanse` on staging buffers and closed keys. Neither
  mechanism can erase compiler spills, register copies, abnormal exits,
  hardware caches, crash dumps, or swapped memory. Treat input lengths and
  verification outcomes as observable.
* **Live hash states:** SHA-2, SHA-3, SHAKE, and BLAKE3 access policies
  restrict issuance, mutation, and consumption. Never log a live hash state or
  accept a serialized stream as a substitute for hashing original data.

## Authenticated records

Both `{crypto_native}` (`aead/session.omg` for ChaCha20-Poly1305 and
`aead/aes256_gcm_session.omg` for AES-256-GCM) and `{crypto_openssl}`
(`openssl/session.omg`) provide linear `AccessPlan`-enforced `Sender<'storage>`
sessions:

* Use a distinct key per algorithm, protocol, sender, and direction.
  Authenticate an unambiguous encoding of version, purpose, and record identity
  as associated data. Enforce replay policy and rate limits externally. Never
  negotiate an algorithm by trying multiple decryptions.
* Each managed sender owns an exclusive borrow of a 32-byte key. Its access
  plan restricts issuance to `start`, mutation to `seal`, and consumption to
  `close`. Each reservation emits a strictly monotonic 96-bit nonce (four zero
  bytes followed by a big-endian 64-bit counter starting at zero). Reservations
  consume a budget slot even if input validation or a provider call fails, up
  to the library policy ceiling of 2²⁴ attempts per sender.
* Use a fresh sender after a fork, VM snapshot restore, process migration that
  could duplicate state, or restart. No sender state can safely be resumed from
  a copy.
* The lower-level explicit-nonce APIs (`chacha20_poly1305::seal`,
  `aes256_gcm::seal`, `openssl/aead::seal_with_nonce`) delegate nonce
  uniqueness and key rotation to the caller. Reusing a nonce under one key
  compromises confidentiality and authenticity. Never reuse a fixed nonce from
  known-answer tests with a real key.
* Every `open` operation verifies the 16-byte authentication tag before releasing
  plaintext and zeroes the plaintext buffer on any authentication failure.
  Check the returned status on every call and avoid returning detailed error
  distinctions to an untrusted peer.

## Maintenance and reporting

Keep foreign declarations package-private under `openssl/ffi`. Keep foreign
test oracles confined to test programs. Preserve `{crypto_native}`'s empty
service set (`reaches none`) and `{crypto_entropy}`'s single-service ceiling
(`Random`). Never weaken proofs, `AccessPlan` restrictions, or constant-time
budgets in `tools/constant_time/`. Review all compiler and provider updates
against `make -j2 qualify`.

Report suspected security defects privately to the repository maintainers.
Include the affected revision, compiler, platform, provider version, and a
minimal reproducer using synthetic inputs. Never share live credentials,
private keys, raw user captures, or confidential messages.
