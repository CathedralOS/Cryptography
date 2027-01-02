# Verification record

Run `make verify` from the repository root with the toolchain in the
[README](../README.md). A failed comparison traps and fails the target.
The interpreter runs only the service-free vector suite. All nine test
programs and both [examples](../examples/) are checked with
`omega --check --verify`, built and run natively on x86-64.

## What Omega checks

The following properties are checked on the code used by the test consumers.
The contracts appear next to the implementations. None require a runtime
proof search.

| Implementation | Checked properties |
| --- | --- |
| [SHA-256 schedule](../native/hash/sha2/compress32.omg) | In the completed array, `prepare_schedule` proves that an arbitrary initial word (0–15) represents its four big-endian block bytes and an arbitrary expanded word (16–63) satisfies the recurrence over the final words at offsets 2, 7, 15 and 16. `compress_with_schedule` carries both postconditions across schedule preparation and the 64-round loop; `compress` instantiates them at 0 and 16, and `pad` instantiates them at 15 and 63 on the final block. |
| [SHA-256 constants](../native/hash/sha2/constants32.omg) | The 64 round words passed into the round loop are the first 32 fractional bits of the cube roots of the listed primes, in order. Both SHA-256 (`start`) and SHA-224 (`start_sha224` / `sha224::start`) initial chaining states are proved directly from the first/second 32 fractional bits of the square roots of the FIPS 180-4 prime lists. The prime lists themselves are specification data. |
| [SHA-256 rounds](../native/hash/sha2/compress32.omg) | Round zero starts with the eight incoming chaining words. Every recursive call advances the index by one, identifies the constant and schedule word at the previous index, and checks all eight working words against the preceding round’s inputs. The reduced Ch and Maj expressions equal the direct Boolean definitions. Only round 63 can enter `finish`, where each addition uses the corresponding incoming word. |
| [SHA-224](../native/hash/sha224.omg) and [SHA-256 streams](../native/hash/sha256.omg) | Both public `start` calls guarantee their respective eight IV words against both the concrete FIPS literals and the square-root bounds. Updates advance the total by the input length, preserve all eight chaining words on empty and partial-block appends, preserve every earlier pending byte and stage every appended partial-block byte at its exact tail slot. Direct blocks start at aligned positions. A staged byte uses the absolute position modulo 64. Each word encoder returns four big-endian bytes. |
| [SHA-224 and SHA-256 padding](../native/hash/sha2/padding32.omg) | With fewer than 56 pending bytes, the completed final block preserves a selected pending byte, contains the marker, and has zero at a selected later position before the length. Otherwise, the marker is in the preceding block and an arbitrary position below 56 in the final block is zero. Both final-block transitions in `pad` prove `length_at_end` across `compress_witnessed` with all eight big-endian length bytes intact. |
| [SHA-512 compression](../native/hash/sha2/compress64.omg) and [constants](../native/hash/sha2/constants64.omg) | All 80 64-bit round constants are proved from exact integer cube-root bounds over the first 80 primes. `prepare_schedule` proves an arbitrary initial word (0–15) represents its eight big-endian block bytes and an arbitrary expanded word (16–79) satisfies the recurrence over the final words at offsets 2, 7, 15 and 16. `rounds` checks every working-word transfer from round 0 through round 79 into `finish`, and `compress_with_schedule` carries `represents` and `expanded` across compression. |
| [Wide SHA-2 streams](../native/hash/sha512.omg) and [padding](../native/hash/sha2/padding64.omg) | `start` proves SHA-512 and SHA-384 IVs directly from 64-bit square-root bounds and SHA-512/224 and SHA-512/256 against their FIPS 180-4 IVs. `update` preserves all eight chaining words on empty and partial-block appends, preserves earlier pending bytes and stages every new partial-block byte at its exact tail slot. `padding64` and `pad` prove the marker, zero fill, preserved pending prefix, and 16-byte bit length (`high = floor(n / 2^61) <= 7`, `low = 8 * (n mod 2^61)`) across `compress_witnessed`. |
| [SHA-2 output](../native/hash/sha2/encode32.omg) and [wide output](../native/hash/sha2/encode64.omg) | Recursive transparent `machine` equations (`big_endian_words_from`, `prefix_bytes_from`) prove that for arbitrary input words, all 32 or 64 output positions contain the corresponding big-endian byte and the SHA-224 prefix keeps exactly the first 28 supplied bytes. The wide truncation helper retains the specified words and clears every unused bit for widths 28, 32, 48 and 64. |
| [SHA-3](../native/hash/sha3.omg), [Keccak](../native/hash/keccak.omg), [ARMv8.2 SHA-3](../native/hash/keccak_hw.omg), and [SHAKE](../native/hash/shake.omg) | SHA-3 rate plus twice the output width is 200 bytes. Sponge operations respect phase and cursor bounds over standalone `keccak.omg` plus direct ARMv8.2 SHA-3 (`eor3`/`rax1`/`bcax`) public and `Secret<u64>` Keccak-f[1600] (`keccak_hw.omg`). Linear SHAKE readers are consumed on close. |
| [MAC comparison](../native/mac/comparison.omg) | Recursive transparent `bytes_equal_from::<32>` and `bytes_equal_from::<64>` postconditions prove that for arbitrary fixed arrays, `equal32` and `equal64` return true exactly when every corresponding byte is equal. |
| [KMAC256](../native/mac/kmac256.omg) | The encoded customization bit count fits in 64 bits and uses the minimal positive byte width. Padding ends on the sponge rate boundary, adding less than one block. |
| [HMAC pads](../native/mac/hmac_pads.omg) | Both SHA-256 (64-byte) and SHA-512 (128-byte) split key-prefix XOR writes from zero-suffix writes without per-byte branching. `pad_bytes` proves masks 0x36 and 0x5c and XOR difference 0x6a; `store_key_byte` proves each written key byte and preservation of prior slots; `fill_zero_only` and `fill_zero_suffix` prove exact 0x36/0x5c bytes at any suffix index while preserving every key-prefix byte. |
| [HKDF](../native/kdf/hkdf_sha256.omg), [HKDF-SHA-384](../native/kdf/hkdf_sha384.omg), [HKDF-SHA-512](../native/kdf/hkdf_sha512.omg), [PBKDF2](../native/kdf/pbkdf2_hmac_sha256.omg), [Argon2id](../native/kdf/argon2id.omg) | HKDF accepts 1–8160 (SHA-256), 1–12240 (SHA-384), and 1–16320 (SHA-512) output bytes and proves that any rejected length leaves every byte of `output` unchanged, with opt-in `derive_secret` paths. PBKDF2-HMAC-SHA256 proves positive iteration/length bounds and counter bounds with `derive_secret`. Argon2id (RFC 9106) enforces caller-workspace bounds, zero hardware divisions, and `Blake2bState` length invariants. |
| [BLAKE3](../native/hash/blake3.omg) and [modes](../native/hash/blake3_modes.omg) | The wrapper limits cumulative input to 4,398,046,510,080 bytes and updates add the supplied length to the counter. `blake3_modes.omg` adds BLAKE3 1.8.2 keyed MAC (`keyed_hash`) and `derive_key` with checked `ModeHasher` block/stack invariants. |
| [ChaCha20](../native/aead/chacha20.omg) | Proves the RFC 8439 `"expand 32-byte k"` ASCII little-endian constants, quarter-round half-step ARX equations (`quarter_half_16_12`, `quarter_half_8_7`), `add_initial` wrapping 32-bit state additions, 64-byte little-endian `serialize`, and counter-overflow impossibility across `xor_stream` / `xor_blocks` (`embed(input.length) - embed(offset) + embed(counter) * 64 <= 2^38`). |
| [Poly1305](../native/aead/poly1305.omg) | Proves RFC 8439 `r` clamping and 5×26-bit limb unpacking, exact schoolbook convolution modulo $2^{130}-5$, overflow-free `u64` limb bounds across `carry_reduce`, `normalize`, and branchless `canonicalize` via an exact two-half (52-bit / 78-bit) integer telescope, canonical output range `0 <= eval < 2^130 - 5`, branchless `split26_bit` / `ct_select_reduced`, and 16-byte AEAD length encoding. |
| [Native ChaCha20-Poly1305](../native/aead/chacha20_poly1305.omg) and [linear session](../native/aead/session.omg) | Pure `reaches none` RFC 8439 §2.8 AEAD with proved 16-byte XOR/OR tag comparison (`equal16`), proved arbitrary-length dynamic-slice plaintext zeroization on `open_witnessed` / `open` failure (`plaintext[target] == 0` for any `target < plaintext.length`) and fixed-record `session::open_witnessed`, `AccessPlan`-enforced linear `Sender<'storage>` (issuance, reads, writes, consumption), strictly monotonic counter reservation (`sender.next == old(sender.next) + 1`), proved 96-bit `record_nonce`, and proved 32-byte key zeroization on `close`. |
| [ChaCha20 SIMD](../native/aead/chacha20_simd.omg) | Checked 4-lane `asm machine` ChaCha20 block (`vpaddd`, `vpxor_u32x4`, `vpor_u32x4`, `vpslld`, `vpsrld`, `vpshufd`, `vstore_le_u32x4`), `reaches none`, zero `Unsafe`, with formally proved per-lane `ensures` contracts across every vector primitive, quarter-round half-step (`simd_quarter_half_16_12`, `simd_quarter_half_8_7`), diagonal alignment (`align_diagonals`, `unalign_diagonals`), `add_initial_simd`, and 16-byte little-endian row stores. Lowered to SSE2 on x86-64, NEON on ARM64, and catalog semantics in Psi with zero conditional branches, zero divisions, and zero register-indexed memory accesses, and wired directly into `chacha20::xor_blocks` and `chacha20_poly1305`. |
| [Native AES-128/256-GCM](../native/aead/aes256_gcm.omg), [AES-128-GCM](../native/aead/aes128_gcm.omg), and [linear sessions](../native/aead/aes256_gcm_session.omg) | Pure `reaches none` 4-block parallel `u64` bitsliced FIPS 197 AES-128 (10 rounds) & AES-256 (14 rounds) (Boyar–Peralta 115-gate S-box, bitsliced ShiftRows/MixColumns, self-inverse 8×8 SWAR transpose, pre-packed broadcast round keys, zero lookup tables) + secrecy-polymorphic NIST SP 800-38D GHASH over $\text{GF}(2^{128})$ (`vclmul_step` hardware `vpclmulqdq`/`pmull` + proved BearSSL `bmul64` fallback), proved GCTR 4-block and tail counter-overflow impossibility (`MAX_GCTR_BYTES = 2^36 - 32`), proved 16-byte XOR/OR tag comparison (`equal16`), proved arbitrary-length dynamic-slice plaintext zeroization on `open_witnessed` / `open` failure (`plaintext[target] == 0` for any `target < plaintext.length`), `AccessPlan`-enforced linear `Sender<'storage>` across both AES-128-GCM and AES-256-GCM, strictly monotonic counter reservation, and proved key zeroization on `close`. |
| [Field25519](../native/curve25519/field.omg) | Proves 10-limb alternating 26/25-bit unsigned `u64` bounds (zero overflow, no `u128`), exact 10-limb schoolbook multiplication equations modulo $2^{255}-19$, exact 5-pair (51-bit) congruence modulo $2^{255}-19$ across `carry_reduce_witnessed`, `normalize_witnessed`, and branchless `canonicalize_witnessed`, canonical output range `0 <= eval < 2^255 - 19`, branchless `cswap` and `ct_select`, canonical 32-byte `to_bytes` (`result[31] < 128`), and strict `from_bytes_canonical_y`. |
| [X25519](../native/curve25519/x25519.omg) | Proves RFC 7748 §5 scalar clamping (`result[0] == scalar[0] & 248`, `result[31] == (scalar[31] & 127) | 64`), reduced coordinate invariants across all 255 branchless Montgomery ladder steps, constant-time all-zero / low-order rejection with zeroed `SharedSecret` on failure, and `AccessPlan`-enforced linear `SecretKey<'storage>` with proved 32-byte key zeroization on `close`. |
| [Ed25519](../native/curve25519/ed25519.omg) and [scalars mod L](../native/curve25519/scalar.omg) | Proves strict canonical scalar range `is_canonical` ($0 \le S < L$), constant-time branchless `reduce32`/`reduce64`/`muladd_bytes` over $L$, complete extended twisted Edwards arithmetic over proved `Field25519` and `SHA-512`, strict canonical point decoding (rejecting $y \ge p$, non-curve points, and negative zero), small-order public key rejection, and `AccessPlan`-enforced linear `SigningKey<'storage>` with proved 32-byte seed zeroization on `close`. |
| [NIST P-256](../native/p256/field.omg), [scalars](../native/p256/scalar.omg), [points](../native/p256/point.omg), [ECDH](../native/p256/ecdh.omg), and [ECDSA](../native/p256/ecdsa.omg) | Proves 8×32-bit canonical Montgomery $\mathbb{F}_p$ (`canonical_mod_p`, $0 \le x < p$) and $\mathbb{Z}/n\mathbb{Z}$ (`canonical_mod_n`, $0 \le s < n$) arithmetic with zero `u128` and zero variable-time divisions, complete exception-free Renes–Costello–Batina projective point addition/doubling ($a = -3$), unrolled 4-bit constant-time `select_window` scalar multiplication, strict SEC 1 compressed/uncompressed on-curve decoding, SP 800-56A ECDH, FIPS 186-5 / RFC 6979 deterministic ECDSA (SHA-256) with strict minimal ASN.1 DER parsing/encoding (rejecting zero/non-minimal/negative/trailing-byte signatures), and `AccessPlan`-enforced linear `SecretKey<'storage>` and `SigningKey<'storage>` handles with observable + proved 32-byte key zeroization on `close`. |
| [NIST P-384](../native/p384/field.omg), [scalars](../native/p384/scalar.omg), [points](../native/p384/point.omg), [ECDH](../native/p384/ecdh.omg), and [ECDSA](../native/p384/ecdsa.omg) | Proves 12×32-bit canonical Montgomery $\mathbb{F}_p$ (`canonical_mod_p`, $0 \le x < p$) and $\mathbb{Z}/n\mathbb{Z}$ (`canonical_mod_n`, $0 \le s < n$) arithmetic with zero `u128` and zero variable-time divisions, straight-line zero-branch Fermat inversions (`sq2`..`sq94` / `@InvTable`), complete exception-free Renes–Costello–Batina projective point addition/doubling ($a = -3$), unrolled 4-bit constant-time `select_window` scalar multiplication, strict SEC 1 compressed/uncompressed on-curve decoding (49B/97B), SP 800-56A ECDH (48B shared secret), FIPS 186-5 / RFC 6979 deterministic ECDSA (SHA-384) with strict minimal ASN.1 DER parsing/encoding (up to 104B), and `AccessPlan`-enforced linear `SecretKey<'storage>` and `SigningKey<'storage>` handles with observable + proved 48-byte key zeroization on `close`. |
| [ML-KEM-768](../native/pq/ml_kem768.omg) | Type-enforced canonical `CoeffQ` (`< 3329`), proved zero-`div` branchless Barrett reduction (`mul_mod_q_witnessed`, `div_6658_exact`), proved NTT/INTT bounds, FIPS 203 §7.2/§7.3 key validation, proved branchless implicit rejection (`ct_select_u8`/`select_byte_at`), and `AccessPlan`-enforced linear `DecapsulationKey<'storage>` with proved 2400-byte zeroization on `close`. |
| [ML-DSA-65](../native/pq/ml_dsa65.omg) | Type-enforced canonical `CoeffQ` (`< 8380417`), proved exact unscaled zero-`div` Solinas reduction (`mul_mod_q_witnessed`), proved `power2round` and `decompose` reconstructions, proved NTT/INTT bounds, strict norm and canonical hint checks, and `AccessPlan`-enforced linear `SigningKey<'storage>` with proved 4032-byte zeroization on `close`. |
| [X25519MLKEM768](../native/pq/x25519_mlkem768.omg) | RFC 10024 (`0x11EC`) hybrid PQ KEM combining ML-KEM-768 and X25519 (ML-KEM first across 1216B client share, 1120B server share, and 64B shared secret), FIPS 203 §7.2/§7.3 key validation, X25519 low-order rejection with proved zeroed `SharedSecret` on failure, branchless ML-KEM implicit rejection, and `AccessPlan`-enforced linear `DecapsulationKey<'storage>` with observable + proved 2432-byte zeroization on `close`. |
| [HPKE Base Mode](../native/hpke/hpke.omg) | RFC 9180 Base Mode (`DHKEM(X25519, HKDF-SHA256)` + `HKDF-SHA256` + `AES-256-GCM` / `ChaCha20Poly1305`) with compile-time role separation via two distinct linear `AccessPlan` handles (`SenderContext<'storage>` vs. `RecipientContext<'storage>`), proved 12-byte `compute_nonce` XOR encoding, proved strictly monotonic `sender_seal_step` (`seq == old(seq) + 1`), proved RFC 9180 §5.2 `recipient_open` / `recipient_open_witnessed` (advances `seq` only on authentication success and provably zeroes every byte `plaintext[target] == 0` of any arbitrary-length dynamic plaintext slice on `SequenceOverflow`, `InvalidInput`, or `Rejected`), `Export` (`1..=8160` bytes), and observable + proved 76-byte context storage wipe on `close_sender` / `close_recipient`. |
| [OS entropy](../entropy/random.omg) and [keygen](../entropy/keygen.omg) | Reaches only `{system}/random::Random` (direct Linux `getrandom` syscalls, zero FFI, zero dynamic linkage); proves fail-closed caller buffer zeroization on any OS entropy failure across AEAD, X25519, Ed25519, ML-KEM-768, ML-DSA-65, X25519MLKEM768, and HPKE keygen/encapsulation/seeding. |
| [OpenSSL](../openssl/digest.omg) | Context operations require nonzero handles, updates fit the 4096-byte buffer and API results have either zero length or exactly the algorithm's width. |
| [Managed sender](../openssl/session.omg) | The sender carries a valid budget and a counter at most equal to that budget. Each reservation returns the old counter and increases it by exactly one. The nonce encoder requires a 24-bit index and checks the nine zero bytes and three big-endian index bytes. The access plan limits issuance, field access, mutation and consumption. |
| [MAC](../openssl/mac.omg) and [STUN](../openssl/stun.omg) | Hosted MAC and credential calls return zero length or the selected profile width. Successful raw MAC verification requires the full tag length. |
| [AEAD boundary](../openssl/ffi/cipher.omg) | Handles are nonzero, mode is 0 or 1, lengths fit their buffers and only the two 16-byte tag controls are admitted. These preconditions apply at calls into trusted code. |

Native entry points require no services. Ranked loops carry termination
obligations. The checker does not prove that all output bytes equal the
standards for every input, that every partition yields the same chaining
words, or that imported code obeys its ABI. A test changing XOR
to OR in Ch failed verification. Reducing the HKDF loop limit by one also
failed the end-offset proof. Both mutations were reverted.

The [proof boundaries](proof-boundaries.md) describe what the SHA-2
contracts establish. Swapping the second and third working words in the
recursive SHA-256 call blocked verification at the call with an incomplete
proof diagnostic (code 36). Tests still cover the full path from block
bytes through the schedule to the rounds, preservation of pending
bytes across iterations, and delivery of the final chaining
words to the encoder. For example,
changing the schedule read from position − 7 to position − 6 leaves the
index in bounds but fails the recurrence check. A swapped pair of input
bytes, a duplicated round term, a wrong working-word shift, a mismatched
final addend and a repeated length byte also failed verification in a
temporary copy. For SHA-512, changing the seventh working word failed
its postcondition. Repeating a length byte and moving a schedule read
by one each produced an incomplete proof diagnostic (code 36).
Replacing SHA-256 output byte 31 with byte 27 failed the postcondition
for the word starting at offset 28. The checker also rejected selecting
byte 28 instead of 27 for the end of SHA-224 and retaining the low half
of word four in SHA-512/224.
An unsupported proof goal blocks a build just as an
incorrect equation does. Only a successful check counts as evidence.

The comparison predicates expand down to indexed bytes in both input arrays.
The proof starts with the equivalence between zero XOR and byte equality.
Each OR is zero exactly when both inputs are zero. The checker composes
these facts through consecutive groups of 2, 4, 8, 16 and 32 bytes and
through both halves of a 64-byte tag. Reading one array twice, overlapping
two groups by one byte or duplicating the first half failed verification in
isolated copies. The result covers comparison of the supplied arrays.
It gives no guarantee about the calculation of a tag or execution time.

## Independent checks

* [Native vectors](../tests/native/) cover SHA-256 of the empty string and
  `abc`, [RFC 4231](https://www.rfc-editor.org/rfc/rfc4231) cases 1 and 3,
  and [RFC 5869](https://www.rfc-editor.org/rfc/rfc5869) A.1–A.3. They
  exercise altered keys, messages and each HMAC tag byte. HKDF lengths 0
  and 8161 must preserve the sentinel buffer. Lengths 1 and 8160 must
  preserve the byte after the requested output. The consumer for A.3
  checks the exported HKDF success condition against the numeric interval
  1–8160, independently of the `OutputLength` domain definition.
* [HMAC-SHA-512](../tests/reference/hmac_sha512_vectors.omg) checks all
  six full-width [RFC 4231](https://www.rfc-editor.org/rfc/rfc4231) vectors,
  an altered message and each altered tag byte. The typed and raw tags
  agree for the test key. Changing only its last byte fails verification.
  Contracts check the maximum message length and one byte beyond it.
  The interpreter also
  checks case 2. The API excludes case 5, which specifies truncation.
  A [rejected consumer](../tests/compile_fail/wrong_tag.omg) passes a
  KMAC256 tag of the same width to the typed HMAC-SHA-512 verifier.
* [KMAC256 vectors](../tests/native/kmac_vectors.omg) cover
  [NIST samples 4 and 5](https://csrc.nist.gov/CSRC/media/Projects/Cryptographic-Standards-and-Guidelines/documents/examples/KMAC_samples.pdf),
  changed customization and sample 4 with 125 ASCII A bytes as customization.
  The latter uses OpenSSL's 64-byte KMAC256 output and fills exactly one
  136-byte prefix block. Both MAC suites change each tag byte separately,
  then flip the same bit in two different words to check that the
  differences cannot cancel.
* The [bounded SHA-256 reference](../tests/reference/sha256.omg) implements
  FIPS 180-4 separately using a whole padded buffer, explicit big-endian
  byte operations, the direct Boolean equations and one schedule entry
  per round. A published 56-byte vector checks its two-block padding.
  The [consumer](../tests/reference/main.omg) tries every split of a
  deterministic message at each length from 0 through 260 and at 1,024
  bytes, with an empty update between parts. It compares all eight
  chaining words, the length and the live tail before finalization and
  compares every output byte. It also checks every prefix of 1,024
  single-byte updates. This is finite evidence over one message family.
  Both implementations share the Omega compiler.
* The [RFC 2104 and RFC 5869 model](../tests/reference/rfc.omg) concatenates
  the pad and message before hashing. The [consumer](../tests/reference/authentication.omg)
  checks seven key lengths against every message length from 0 to 130.
  It derives the pseudorandom key independently from the raw inputs, then
  computes all 255 blocks for each of three input sets. It checks 13
  output lengths through 8,160 bytes, both adjacent sentinels and the
  entire destination on rejection at zero and 8,161 bytes.
* [BLAKE3 vectors](../tests/reference/blake3_vectors.omg) compare the
  first 32 unkeyed bytes in all 35 [official 1.8.2 cases](https://github.com/BLAKE3-team/BLAKE3/blob/1.8.2/test_vectors/test_vectors.json)
  from 0 to 102,400 input bytes. They check one-shot hashing and 61-byte
  fragments interleaved with empty updates. The interpreted suite splits
  a message at 1,024 bytes with one byte left. Separate contract checks
  cover the exact maximum, an empty append there, and one byte over.
* [Differential tests](../tests/differential/) use nonuniform bytes,
  unaligned starts and every message length from 0 through 256. Key length
  is 256 minus message length. The tag oracle calls OpenSSL HMAC directly
  for SHA-256, SHA-384, and SHA-512, and verifies HKDF-SHA-256, HKDF-SHA-384,
  and HKDF-SHA-512 expansion against contiguous OpenSSL HMAC tags, PBKDF2-HMAC-SHA256
  against OpenSSL `PKCS5_PBKDF2_HMAC`, and 131 bidirectional cases each for
  ChaCha20-Poly1305, AES-128-GCM, and AES-256-GCM. SHA-256 also covers lengths
  4095, 4096, 4097, 8193 and 16385.
* The [seeded corpus](../tests/differential/corpus.omg) spans every
  supported hosted HMAC message length (0–4096), every key width (1–512)
  and HKDF output lengths 1–64. It compares split SHA-2 and SHA-3 digests,
  split SHAKE128 and SHAKE256 reads (1–512 bytes), HMAC, HKDF and KMAC256
  with empty customization against OpenSSL. It flips each possible bit of
  the full HMAC and KMAC tags across the corpus and checks rejection.
  All generated data is deterministic and public.
* [Hash domains](../native/hash/domains.omg) give SHA-3 and SHAKE input
  states a cursor strictly below the rate. A SHAKE reader requires a
  finalized sponge and permits a cursor exactly at the rate between
  reads. Wide digest records carry a 28, 32, 48 or 64 byte length.
  The SHA-3 and wide SHA-2 modules also prove the exact width associated
  with each variant. Initialization and updates preserve the variant,
  and both one-shot hashing and finalization guarantee its width.
  The SHA-256 stream carries the FIPS byte bound between calls.
* [Negative compilation tests](../tests/compile_fail/) use the regular
  consumer plans. Each program must exit the checker with status 1 and
  produce the expected diagnostic in its own source. Hosted cases cover
  sender issuance, secret reads, counter writes, reading or erasing key
  storage during an exclusive borrow, missing or repeated close, and budgets of zero or one above
  the maximum. Native cases cover double finalization, closing a SHAKE
  reader twice, the squeezing phase requirement, a 31-byte
  digest and an incorrect 28-byte postcondition for streamed SHA-512/256.
  Separate tests attempt to wrap SHA-256 as SHA-224, extract the nested
  state of a fresh SHA-224 stream, reset the SHA-256
  count and switch SHA-512 or SHA-3 variants. SHAKE rejects changing
  the domain separator, rewinding the cursor and constructing a reader
  directly from an otherwise valid finalized sponge.
  BLAKE3 consumers cannot reset the total or inspect the internal state.
  Review any diagnostic change before updating the expected wording.
* [Streaming vectors](../tests/native/stream.omg) check the complete
  `abc` digests for all wide SHA-2 and fixed SHA-3 variants, both
  directly and after split input, including lengths and zero tails.
  The SHAKE fixtures hash 512 bytes of OpenSSL output
  with SHA-256. Reads cross both the 136-byte and the 168-byte rate boundary.
* [Hosted vectors](../tests/digests/) check all declared digest bytes,
  zero tails, the RFC 6455 example and staging boundaries.
  [Authentication tests](../tests/authentication/) cover protocol HMACs,
  full-tag verification and STUN/TURN credential derivation. A
  [separate process](../tests/unavailable/) loads OpenSSL's null provider
  and checks that every operation fails with zero length and zero bytes.
* [Native ChaCha20-Poly1305 tests](../tests/native_aead/) run under the Psi
  interpreter, native x86-64, and native ARM64 (`--every-validator`, zero
  dynamic linkage). They verify RFC 8439 §2.3.2 ChaCha20 block, §2.5.2
  Poly1305 MAC, exact $2^{130}-5$ canonicalization boundary vectors
  ($p-1$, $p$, $p+1$, and 128-bit `acc + s` wraparound), §2.8.2 AEAD with
  every single tag-byte flip plus ciphertext and AAD tamper zeroization,
  Wycheproof-style block-boundary edge cases, and a 257-record linear
  `Sender` lifecycle (nonce carry, exhaustion wipe, and key wipe on `close`).
  [Differential tests](../tests/differential/main.omg) cross-seal and
  cross-open 131 ChaCha20-Poly1305 cases (lengths 0–128, 1024, and 4096)
  bidirectionally against OpenSSL 3 `EVP_chacha20_poly1305`. Eight
  [native AEAD compile-fail tests](../tests/compile_fail/) confirm that
  forging a `Sender`, resetting its counter, reading its key, observing
  borrowed key storage, abandoning, double-closing, or supplying a zero or
  oversized budget are all compile-time errors.
* [Curve25519 / Ed25519 tests](../tests/curve25519/) run natively on x86-64
  and ARM64 (`--every-validator`, zero dynamic linkage). They verify
  `Field25519` $p-1$/$p$/$p+1$ boundaries, Fermat inversion, RFC 7748 §5.2
  and §6.1 X25519 vectors, Wycheproof non-canonical $u \ge p$ and low-order
  point rejection, RFC 8032 §7.1 Ed25519 test vectors 1–3, Wycheproof
  malleability ($S \ge L$), non-canonical negative-zero and small-order
  public key rejection, and linear `SecretKey` / `SigningKey` zeroization on
  `close`. [Differential tests](../tests/differential/main.omg) cross-check
  16 X25519 keypairs/shared secrets and 16 Ed25519 keypairs/signatures
  (messages 0–480 bytes) directly against OpenSSL 3 `EVP_PKEY_X25519` and
  `EVP_PKEY_ED25519`. Ten [compile-fail tests](../tests/compile_fail/)
  confirm that forging, reading, observing borrowed storage, abandoning, or
  double-closing either `x25519::SecretKey` or `ed25519::SigningKey` is a
  compile-time error.
* [Post-Quantum ML-KEM-768 / ML-DSA-65 tests](../tests/pq/) run natively on
  x86-64 and ARM64 (`--every-validator`, zero dynamic linkage, zero
  `div`/`idiv`). They verify official NIST ACVP FIPS 203 (`ML-KEM-768`
  keyGen, encapsulation, valid and implicit-rejection decapsulation, and
  §7.2/§7.3 key checks) and FIPS 204 (`ML-DSA-65` keyGen, pure deterministic,
  pure hedged, and `externalMu` sigGen, and pass/fail sigVer) test vectors,
  exact NTT/INTT round-trips, single-bit ciphertext tamper implicit
  rejection ($J(z \| c)$), strict hint/norm/context rejections, and full
  2400-byte / 4032-byte key zeroization on linear `close`. Ten
  [compile-fail tests](../tests/compile_fail/) confirm that forging, reading,
  observing borrowed storage, abandoning, or double-closing either
  `ml_kem768::DecapsulationKey` or `ml_dsa65::SigningKey` is a compile-time
  error.
* [AEAD tests](../tests/aead/) cover zero-key AES-256-GCM vectors, the
  complete RFC 8439 section 2.8.2 example, empty and maximum records,
  oversized inputs, tampering, key and nonce mismatch, reservation on
  failure, zero outputs, reopening after exhaustion and key cleanup.
  Each algorithm also seals and opens records numbered 0 through 256,
  checking the carry into the second counter byte, then rejects the next
  reservation. A same-length alteration of the associated data must
  reject the record and zero the entire prefilled output.
  The null-provider suite checks
  both ciphers and key generation. The record lifecycle test generates
  an ephemeral key and never logs it.
* The [fault harness](../tests/faults/) builds an isolated copy of the
  real wrappers and ABI declarations with Omega test providers. It exercises
  a null descriptor, null context, failed initialization, first and second
  update failures, dirty output on failure, wrong sizes, failed tag
  controls, incorrect or missing byte counts (including empty headers and
  payloads), failed random generation and failed finalization. The tests
  inject record faults on both encryption and decryption. A failed final
  operation must report rejection on open and provider failure on seal.
  Other checks cover matching MAC bytes left by a failed operation,
  missing or unexpected counts, complete MAC staging-buffer cleanup and
  dirty bytes beyond a successful provider credential result.
  A successful synthetic key generation
  followed by two failed seals must exhaust a budget of two and clear
  both sets of outputs. It has no
  OpenSSL imports. This checks how the wrapper handles provider responses.
  It makes no claim about allocation or failure behavior inside OpenSSL.

The maximum-length HKDF fixture uses A.1's inputs. Reproduce the expected
digest of all 255 output blocks with OpenSSL 3 and GNU coreutils.

```console
openssl kdf -keylen 8160 -binary -kdfopt digest:SHA256 -kdfopt hexkey:0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b -kdfopt hexsalt:000102030405060708090a0b0c -kdfopt hexinfo:f0f1f2f3f4f5f6f7f8f9 HKDF | sha256sum
```

Expected SHA-256 is `06ce7419405a88a66ba5c9795579cb05130c85101924d187552a0f7f57deb091`.

### Deterministic property fuzzing and empirical timing audit

* `tests/fuzz/` — deterministic SplitMix64-seeded property and adversarial fuzz
  suite (`make fuzz`, executed on both x86-64 and ARM64 in CI) exercising
  randomized streaming vs one-shot hash/MAC splits, out-of-place/in-place/`open_secret`
  AEAD roundtrips and single-bit tamper zeroization, X25519 commutativity/bit-255/low-order
  points, Ed25519 non-canonical `S >= L` and `y >= p` rejection, ML-KEM-768 implicit
  rejection and malformed `ek` rejection, and ML-DSA-65 hedged signing/tamper rejection.
* `tools/timing_check/` — pure-Omega `dudect`-style Welch *t*-test empirical
  timing harness (`make verify-timing-check`) using `{system}/time/time_host.omg`
  monotonic ticks, randomized fixed-vs-random interleaving, preemption outlier
  cropping, a mandatory leaky negative control (`|t| >= 4.50`), and 18 audited
  public and end-to-end `Secret<T>` primitives (`|t| < 4.50`).

## Targets and measurement

Run `make qualify` for the complete automated check. It includes `make verify`,
the benchmark and cross-builds. It repeats the Linux x86-64 native, reference, AEAD and
differential consumer builds and the ARM64 native consumer build in separate
output directories with `--every-validator`. The pinned compiler reports
TargetOperationCorrespondence, FixedFrameCorrespondence and
FactTransportAccounting. Each repeat must match the ordinary executable
byte for byte. These checks cover the selected consumers under the same
toolchain, absolute source paths and host. They establish neither reproducibility across toolchains
nor a proof of the compiler or foreign libraries.

CI checks the four pure programs, benchmark and report checker for Linux ARM64, then
executes the cross-built binaries on a separate ARM64 runner. That job
checks the executable hashes, receives no repository write permissions
and compares the benchmark workloads against the x86-64 CSV. OpenSSL
bindings remain specific to Linux x86-64.

### Generated comparisons

`make verify-comparison` compiles the [small consumer](../tests/comparison/)
with an unmodified copy of the private comparison source. Both widths
exercise equal inputs and a difference in the last byte. The target checks
the two complete Linux executables against [reviewed hashes](../tests/comparison/reviewed.sha256).
It generates the full two-line manifest from the binaries and compares it
byte for byte, so a missing architecture fails the check.
The x86-64 consumer runs locally. CI runs the ARM64 consumer on ARM64.
The build also records the symbol maps for both targets. For the pinned
toolchain the code starts at file offset 4,096. The following ranges
include only the two comparison bodies and alignment padding.

| Target | `equal32` offset and size | `equal64` offset and size |
| --- | --- | --- |
| x86-64 | 4,384 + 592 | 4,976 + 1,184 |
| ARM64 | 4,288 + 584 | 4,872 + 1,160 |

Inspect the current bytes with GNU binutils for the corresponding target.

```console
objdump -D -b binary -m i386:x86-64 --start-address=4384 --stop-address=6160 build/comparison/comparison
aarch64-linux-gnu-objdump -D -b binary -m aarch64 --start-address=4288 --stop-address=6032 build/arm64/comparison/comparison
```

Both pairs use fixed byte reads, XOR and OR, a final equality result
and one return per routine. No conditional branch or call occurs inside
either pair. On a mismatch, locate both symbols again, review all loads,
addresses, branches and returns, and explain the change before updating
the hashes and offsets. This checks a specific build. Inlining in other
consumers and timing effects on hardware require separate review.

Qualification runs `readelf -d` and `readelf -lW` on every service-free
executable in `PURE_BINARIES`. It rejects dynamic sections, dynamic
segments and interpreter segments. See `build/native-linkage.txt` and
`build/native-segments.txt`. Omega checks the declared service reach separately.

### Automated constant-time disassembly gate

`make verify-constant-time` builds [`tools/constant_time/`](../tools/constant_time/)
with `--every-validator` for both `linux_x86_64` and `linux_arm64` (a static,
zero-linkage pure-Omega ELF64 and instruction decoder with zero Python, zero
`objdump`, and zero external subprocesses) and runs
`build/constant_time/constant_time` — including its built-in negative
self-test that injects `div`, `idiv`, `udiv`, `sdiv`, `je`, `jne`, `b.eq`,
`cbz`, `tbnz`, register-indexed loads, indirect branches/calls (`call`/`jmp`
r/m, `br`/`blr`), unaligned ARM64 slices, and invalid x86-64 opcodes — against
all 18 native crypto executables (`comparison`, `native_aead`, `curve25519`,
`pq`, `native_vectors`, `hpke`, `secret_vectors`, `p256`, and `p384` on both
`linux_x86_64` and `linux_arm64`), writing the audit report to
`build/constant-time-audit.txt`
(uploaded in CI's `qualification-evidence` artifact):

1. **Whole-binary division, indirect-branch, and `msr DIT, #0` ban:** fails on
   any x86-64 `div`/`idiv`, AArch64 `udiv`/`sdiv`, x86-64 indirect `call`/`jmp`
   (`0xFF /2`, `0xFF /4`), AArch64 `br`/`blr`, or AArch64 `msr DIT, #0`
   anywhere in the emitted `.text` of all 18 binaries.
2. **Branchless straight-line secret & core routines + AArch64 DIT+SB frames:**
   fails on any unexpected conditional branch (`jcc` on x86-64 excluding Omega's
   exact 17-instruction fixed-size inline struct-copy sequence;
   `b.cond`/`cbz`/`cbnz`/`tbz`/`tbnz` on ARM64) or missing AArch64 `mrs X, DIT`
   / `msr DIT, #1` / `sb` / `msr DIT, X` frame across **267** audited policy
   entries (including **96** enforced / **101** total AArch64 `PSTATE.DIT` +
   `sb` secret frames) covering MAC comparison (`equal32`, `equal64`),
   secrecy-polymorphic ChaCha20/HChaCha20 portable and checked `asm machine`
   SIMD (`block`, `block_secret`, `hchacha20`, `hchacha20_secret`,
   `run_double_rounds_core`, `block_simd`, `block_simd_secret`,
   `hchacha20_simd_secret`, `xor_bytes`, `xor_bytes_in_place`, `xor_stream`),
   XChaCha20-Poly1305 (`open_secret`), Poly1305 (`absorb_block`, `finalize`,
   `aead_tag_secret`), hardware x86-64 AES-NI (`aes_hw.omg`) and SHA-NI
   (`compress32_hw.omg`), secrecy-polymorphic 4-block parallel bitsliced AES-128 & AES-256 and
   secrecy-polymorphic hardware/portable GHASH (`gf128_mul_portable`,
   `gf128_mul_hw`, `gf128_mul_secret_hw`, `clmul64_secret`, `absorb_padded`,
   `absorb_padded_hw`, `absorb_padded_secret_pub`, `absorb_padded_secret_ct`),
   key/plaintext wipes including [`native/wipe.omg`](../native/wipe.omg),
   Field25519, secrecy-polymorphic Ed25519 scalars (`add_raw_mod_l_core`,
   `reduce32_loop_core`, `reduce64_loop_core`, `mul_loop_core`), Ed25519 &
   X25519, NIST P-256 & P-384 (public and `Secret<u64>` field, scalar, point,
   ECDH, ECDSA), 100% of ML-KEM-768 (`ml_kem768_poly`, `ml_kem768`,
   `ml_kem768_secret`) and ML-DSA-65 (`ml_dsa65_poly`, `ml_dsa65_pack`,
   `ml_dsa65`, `ml_dsa65_secret`) NTT/INTT/basemul/sampling/codec/signing/wipe
   routines, `X25519MLKEM768`, `HPKE`, [`native/secret.omg`](../native/secret.omg),
   SHA-2 32/64-bit compression (public & `Secret<u64>`), Keccak-f[1600]
   (`keccak_secret`), BLAKE3 & `blake3_modes`, SHA-3, HMAC-SHA-256/384/512,
   KMAC256, HKDF-SHA-256/384/512, PBKDF2-HMAC-SHA256, and Argon2id.
3. **No secret-indexed memory accesses:** fails on any non-memcpy x86-64 SIB
   load/store or ARM64 register-offset `LDR`/`STR` in straight-line secret
   arithmetic routines (`chacha20::{block,hchacha20,xor_stream}`, `chacha20_simd::block_simd`,
   `xchacha20_poly1305::open_secret`, end-to-end `Secret<u32>`/`Secret<u64>`
   cores (`chacha20::{block_secret,hchacha20_secret,run_secret_double_rounds}`,
   `aes256::{shift_rows64_secret,full_round64_secret,encrypt_block_secret}`,
   `ghash::{clmul64_secret,ghash_aead_secret}`, `poly1305::aead_tag_secret`,
   `field::mul_secret`, `x25519::{ladder_step_secret,scalarmult_secret}`,
   `hpke::expand_blocks_secret`),
   `poly1305::{absorb_block,finalize}`, `aes256::{pack_4blocks,unpack_4blocks,shift_rows64,full_round64,encrypt_planes64,sbox_byte,sub_word4,encrypt_block,wipe_planes64}`,
   `ghash::clmul64`, `field::*`, `scalar::{shift_add_bit_mod_l,add_raw_mod_l}`,
   `x25519::ladder_step`, `ed25519::{point_add,point_double,point_add_niels,public_key_from_seed,sign_with_seed,sha512_two,sha512_three}`,
   `ed25519_table::{ct_select_niels,select_lo,select_hi}`,
   and `wipe::{write_cell,wipe,wipe_secret_remaining}`).

[`native/aead/chacha20_simd.omg`](../native/aead/chacha20_simd.omg) is also
checked in [`tests/native_aead/main.omg`](../tests/native_aead/main.omg)
against RFC 8439 §2.3.2 and portable `chacha20::block` at counters `0`, `1`,
and `0xFFFFFFFF` under Psi (`omega run`), native x86-64 (SSE2, `--every-validator`),
and native ARM64 (NEON, `--every-validator`), emitting zero branches, zero
divisions, and zero register-indexed memory accesses on both architectures.

### Benchmark comparisons

`make benchmark` builds the Omega benchmark in the host environment with
`--every-validator`. Each CSV row reports one measured batch whose elapsed time
is the median of five trials. Every batch begins with eight warm-up calls
outside the timed region. The timed calls use a monotonic clock. The checksum
includes warm-up results and must match the pinned cross-architecture reference
for each of the 24 workloads (12 SHA-2/SHA-3/HMAC rows plus `chacha20_block`,
`chacha20_simd_block`, `chacha20_poly1305`, `aes256_gcm`, `x25519`,
`ed25519_sign`, `ml_kem768_encap`, `ml_kem768_decap`, `ml_dsa65_verify`,
`ml_dsa65_sign`, `x25519_mlkem768_decap`, and `hpke_seal_open`). On Linux x86-64,
`chacha20_simd_block` (SSE2) runs ~3.4× faster than portable `chacha20_block`
while matching the exact same checksum (`6419318`).

Qualification runs the timed batches after the parallel build and test
work finishes. Inputs and keys are public test data. Divide ticks by clock frequency for
elapsed seconds, then divide `bytes_per_call × calls` by elapsed seconds
for throughput. Compare repeated runs on the same idle hardware and
compiler. Shared CI runners establish no absolute performance guarantee.

On a stable host, save `build/benchmarks/results.csv` before changing
the implementation, run `make benchmark` again, then run
`make compare-benchmarks BASELINE=before.csv`. The [Omega checker](../benchmarks/compare/main.omg)
requires all 24 workloads in order, matching clock frequencies, and matching checksums.
The target joins each pair with a pipe character to preserve the boundary
between CSV rows. Each side must contain exactly six fields.
It prints the offending pair and exits unsuccessfully if a batch median
increases by more than 25%. Treat that threshold as a signal to repeat
the measurement and investigate. The automated qualification run exercises
the parser on its own report and tests the threshold with synthetic rows.
Only comparing separate reports measures a change.

Each target validates its own timed report before CI compares workloads.
Both x86-64 and ARM64 run all 24 workloads with the same algorithm names, byte
counts, call counts, and checksums. CI compares those four columns and retains
the timings and CPU descriptions in the `platform-benchmarks` artifact.

## Source paths

With Omega 91593256d64 and the sources in 1298458, moving an otherwise
unchanged tree between two equal-length paths changed the native vector
executable. A fresh checkout at the second path produced the same bytes
as the moved tree built there. Two clean source roots also differed on the
x86-64 differential and ARM64 native vector binaries. All functional checks
passed. Treat the absolute source and library paths as build inputs until
the compiler can provide path-independent output. Record them with the
checksums. Investigate any mismatch before accepting a reproduced build.

## Local measurement

The [long test](../tests/long/) hashes one million ASCII `a` bytes 32 times
and checks each complete NIST SHA-256 digest. After building, measure just
the executable with `time timeout 20 build/long/million`. Three consecutive
wall times in the Linux x86-64 cloud workspace were 0.227, 0.269 and 0.297
seconds with Omega 91593256d64. This includes process startup and input
initialization. The median is about 119 MB/s. Host load and compiler
revision affect these numbers.

With that compiler, `readelf -d build/native/native_vectors` showed no
dynamic section. Inspection with
`objdump -D -b binary -m i386:x86-64 build/native/native_vectors` showed
word XORs and ORs before the tag equality decision. Recheck generated code
when changing the compiler or target. This observation cannot establish
general side-channel resistance.
