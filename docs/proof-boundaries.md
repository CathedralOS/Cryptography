# Where the functional proofs stop

Start with the [checked properties](verification.md#what-omega-checks).
These examples explain why the SHA-2 implementation uses direct byte
observations, fixed output positions and a separate executable model.
The library and CI use [Omega c4a630c048fa](https://github.com/CathedralOS/Omega/tree/c4a630c048faaecd036aa098799f96b38782daa8).
Recheck the examples when evaluating a newer compiler.

## Observing a byte

The core [little-endian load](https://github.com/CathedralOS/Omega/blob/c4a630c048faaecd036aa098799f96b38782daa8/source/library/core/collections/byte_observation.omg)
requires space for eight bytes. Its declaration supplies no postcondition
relating the returned bits to indexed input bytes. The following goal
produced an incomplete proof diagnostic (code 36) on the pinned compiler.

```omega
use {omega}/language/core/collections/byte_observation.omg as bytes;

machine read(source: @[u8; 8]) -> u64
    ensures (result & 255) == (source[0] as u64)
{
    |bytes|::load_u64_le(@source[..], 0)
}
```

To repeat, add the import and machine to a service-free consumer, call
`read` with an eight-byte array and run `omega --check --verify` on the
consumer plan. A direct `u8` read with `ensures result == source[0]`
checks successfully. Both SHA-2 word parsers now take individual bytes.
Their contracts state the big-endian sum in mathematical integers.
For SHA-256, [`load_word`](../native/hash/sha2/compress32.omg) also
connects that sum to the indexed source bytes and the cell just written.
The load loop tracks an arbitrary initial index. Before each write,
the chosen slot is either outside the prefix or already represents the
corresponding four bytes. Each write extends this prefix by one. At
position 16 the chosen slot must be inside it.
The [MAC comparison](../native/mac/comparison.omg) also uses individual
bytes and specifies equality over the original arrays.

[Omega #30415](https://github.com/CathedralOS/Omega/pull/30415) fixed a
separate lowering error for computed const arguments such as
`cell::<Offset + 2>(bytes, result)` in mathematical definitions. It
preserves the requirement that the argument be a closed integer.
The comparison predicates here use an ordinary mathematical offset, so
their proofs also work on the pinned version.

## Remembering writes across a loop

In [the earlier SHA-256 encoder](https://github.com/CathedralOS/Cryptography/blob/b22bb53b1885972f1139c29bc5b5363ef0e0dcb0266f500641724057637ed532/native/hash/sha256.omg),
`encode` and its nested `word` advanced an index after writing four bytes.
To reproduce the first-byte obligation, add the following two clauses
after the index requirement in **both** machines and check
`tests/native/build.omg`.

```omega
ensures word_index > 0 || destination[0] == (((chaining_words[0] >> 24) & 255) as u8)
ensures word_index == 0 || destination[0] == old(destination[0])
```

The checker could not establish that later iterations preserve the
first byte. The [32-bit](../native/hash/sha2/encode32.omg) and
[64-bit](../native/hash/sha2/encode64.omg) encoders have fixed-size
outputs, so each helper now returns an array with every position checked.
Enumerating all possible block positions for a variable-length
message would be impractical.

## Checking the finished schedule

In [the expansion loop](../native/hash/sha2/compress32.omg), `expand_word`
checks the stored word against the incoming words at offsets 2, 7, 15
and 16. Both recursive heads require the erased index `preserved` to
precede the next write. Both guarantee that the selected word equals
its value on entry. This also covers the base case at position 64.
Adding `schedule[position - 1] = scheduled;` after the intended store
prevented verification of the preservation clause.

`prepare_schedule` tracks two independently chosen indices. The initial
index passes through loading and expansion, so its final word represents
the four original bytes. A second index selects any expanded word.
Four erased arguments name its sources and `sources` fixes their exact
offsets. As soon as a write brings that word into the prefix, the loop
must establish the recurrence and keep it true through position 64.
The final equation reads all five cells from the completed array.

The compression call selects words 0 and 16. Using this result in every
round still requires instantiating the facts at the index that round
reads. To exercise the recurrence check independently of the executable
store, change the middle source offset in `sources` from 7 to 6 and
pass 10 instead of 9 at the compression call. The `expand_word`
postcondition then fails to verify with incomplete code 36.

## Checking the round constants and initial vectors

At the call to `begin_rounds`, the checker sees the actual constant
array. The [specification](../native/hash/sha2/constants32.omg) lists
the first 64 primes in order and the integer part of each cube root.
Let `scale = 2^32` and `root = whole * scale + word`. For each slot,
the checker proves both inequalities in mathematical integers.

```text
root³ ≤ prime × scale³ < (root + 1)³
```

The same file defines square-root bounds for the SHA-256 and SHA-224
initial chaining states: `root² ≤ prime × scale² < (root + 1)²` for
SHA-256 (primes 2 through 19) and `root² ≤ prime × 2¹²⁸ < (root + 1)²`
over the second 32 fractional bits for SHA-224 (primes 23 through 53).
Both public `start` machines prove those square-root postconditions
alongside their concrete hex words.

These bounds determine the integer part and the 32 fractional bits
without rounding. The proof takes the prime list as input. Primality
and completeness of that list are outside its scope.
Changing the final word from `0xc67178f2` to `0xc67178f3` failed the
requirement for rounds 56 through 63 at the call from `compress`.

## Transferring the working words and partial-block state

The [SHA-256 loop](../native/hash/sha2/compress32.omg) checks its two
entry cases separately. At position zero the working words equal the
incoming state. On each recursive call the previous position, eight
operands, selected constant and schedule word travel as erased arguments.
The caller must establish that the two selected words match the arrays
at the preceding index, advance the position by one and establish all
eight equations. The last round passes its result directly to
`finish`, which requires position 63 and checks all eight additions.

`compress_with_schedule` carries `represents(schedule, block, selected)`
and `expanded(schedule, target, ...)` across `prepare_schedule` and
`begin_rounds` for arbitrary erased witness indices. On the pinned
compiler, forwarding those same two postconditions into `begin_rounds`
as explicit `requires` clauses still fails with incomplete code 36 when
`schedule` is re-borrowed from `@mutable [u32; 64]` to `@[u32; 64]`,
and executable contract propositions cannot invoke recursive machines to
state a single closed-form 64-round functional specification.

In [sha256.omg](../native/hash/sha256.omg), `update` dispatches
terminally between empty appends, partial-block appends (`input.length <
64 - start_pending`), and full-block feeds. Empty and partial-block
appends prove that all eight chaining words are unchanged; `stage_partial_from_zero`
and `stage_partial_append` prove that every staged input byte lands at
its exact pending slot and that every earlier pending byte retains its
value. Full-block streaming chunk invariance across arbitrary multi-block
splits remains outside the executable contract subset and is checked by
the [reference consumer](../tests/reference/main.omg) and its independent
[whole-message calculation](../tests/reference/sha256.omg). HMAC and
HKDF inherit that streaming boundary.

## Padding bytes

The [padding helpers](../native/hash/sha2/padding32.omg) accept erased
indices so callers can select a byte without adding a runtime read.
`begin` guarantees the marker at the pending count. Any selected
byte before it retains its original value, and any selected byte after
it is zero. Starting `clear_prefix` at zero establishes a zero at any
selected position below 56. The [length writer](../native/hash/sha256.omg)
preserves three selected positions below 56 while writing the length.

With fewer than 56 pending bytes, `single_block` carries the three
observations through the length write. Its caller selects byte 0,
the marker and byte 55. For 56 through 63 pending bytes, the caller
selects bytes 0 and 63 in the first block and byte 0 in `second_block`.
Both final-block transitions in `pad` call `compress_witnessed` at
witness indices `(15, 63)` and prove `length_at_end(tail, total * 8)`
at exit.

In isolated checks, changing the marker to 0x81 or stopping either
clearing loop one byte early failed verification. Passing a zero count
to the length writer blocked both final block proofs with incomplete
code 36, and writing `0` instead of `input[slot - start_pending]` in
`stage_byte_append` failed both staging postconditions. The 64-bit
SHA-512 family ([constants64.omg](../native/hash/sha2/constants64.omg),
[compress64.omg](../native/hash/sha2/compress64.omg),
[padding64.omg](../native/hash/sha2/padding64.omg), and
[sha512.omg](../native/hash/sha512.omg)) proves the matching 80-round
cube-root constants, 64-bit square-root IVs, schedule recurrence,
partial-block staging, and 128-bit padding contracts. Relating the
final encoded digest back to a recursive whole-message specification
still requires recursive specification functions in executable contracts.

## Mutable byte-slice element stores

On the pinned compiler ([Omega PR #30708](https://github.com/CathedralOS/Omega/pull/30708),
[PR #30739](https://github.com/CathedralOS/Omega/pull/30739), and
[PR #30750](https://github.com/CathedralOS/Omega/pull/30750)), indexed scalar
writes over arbitrary-length dynamic mutable byte slices (`@mutable [u8]`)
verify through both tail-recursive loops and interprocedural slice forwarding.
[`chacha20_poly1305.omg`](../native/aead/chacha20_poly1305.omg),
[`aes256_gcm.omg`](../native/aead/aes256_gcm.omg), and
[`hpke.omg`](../native/hpke/hpke.omg) use `clear_slice_witnessed`,
`open_witnessed`, and `recipient_open_witnessed` to prove
`plaintext[target] == 0` for any arbitrary `target < plaintext.length` on
every authentication, length, or sequence-overflow failure, and propagate
that postcondition through `open` and `recipient_open`.

Loop-carried element-to-element copies (`destination[index] = block[index]`
with `ensures destination[target] == block[target]`) still require array-index
congruence (`index == target => block[index] == block[target]`) in Stage 06.
Consequently, [`hkdf_sha256.omg`](../native/kdf/hkdf_sha256.omg) proves that
rejected lengths leave every byte of `output` untouched (`derive_nonempty`,
where no store occurs on the rejection exit) and proves exact written counts
on `emit`, while byte-for-byte HKDF output agreement is checked by the RFC
5869, reference, and OpenSSL differential test suites.

## Native placement of a borrowed view

In the reference consumer, `splits` advances the cut position.
`one_split` owns a fresh linear stream and `check_prefix` borrows it.
When the recursive machine itself owned the stream and formed a slice
directly from its tail, checking could succeed while the native build
refused the view with `UnsupportedOperationInScalarFunction`. The same
shape reproduced with a linear record containing a fixed byte array and
a counter, without a hash. Keeping the shared view in the borrowed
helper works on both supported targets. The
[native view rules](https://github.com/CathedralOS/Omega/blob/c4a630c048faaecd036aa098799f96b38782daa8/wiki/spec/terminal-psi/byte_views.md#work-and-native-realization)
require a compiler to reject placements it cannot realize. Recheck
native builds as well as contracts when moving these calls.

## Exact large-prime modular arithmetic (Poly1305 $2^{130}-5$)

Open `embed(...)` linear equations in Stage 06 require constant
coefficients below $2^{127}$ (`i128` carrier); writing a single equation
with modulus $2^{130}-5$ directly triggers incomplete code 36.
[`poly1305.omg`](../native/aead/poly1305.omg) closes this gap without
weakening the theorem by splitting the exact congruence modulo $2^{130}-5$
into two linked integer halves (`mod_p_low` over the low 52 bits with
explicit `mid_carry`, and `mod_p_high` over the high 78 bits with
`quotient * 2^78`), where every coefficient is at most $2^{78} < 2^{127}$
and the linear combination $\text{low} + 2^{52} \cdot \text{high}$ is
identically $\text{eval}(a) - \text{eval}(b) = q \cdot (2^{130}-5)$.
Branchless single-bit carry extraction (`split26_bit`) uses
`(word >= 67108864) as u64`, and `ct_select_reduced` bundles all five
limbs into one record select. On `linux_x86_64`, `chacha20::block`, `poly1305::absorb_block`, and
`poly1305::finalize` compile with zero conditional branches and zero
`div`/`idiv` instructions. Both public and end-to-end `Secret<u64>`
(`poly1305::aead_tag_secret`, AArch64 `PSTATE.DIT` + `sb`) paths are
paired with observable `native/wipe.omg` erasure and audited on emitted
binaries by `tools/constant_time/`.

## Exact Field25519 ($2^{255}-19$) and Ed25519 scalar arithmetic

[`native/curve25519/field.omg`](../native/curve25519/field.omg) uses 10
alternating 26/25-bit unsigned `u64` limbs so every schoolbook product
stays below $2^{60} < 2^{64}$ without `u128`. Exact congruence modulo
$2^{255}-19$ is proved across `carry_reduce_witnessed`,
`normalize_witnessed`, and branchless `canonicalize_witnessed` via a
5-pair (51-bit) exact integer telescope (`mod_p_pair0`..`mod_p_pair4`,
all weights $\le 2^{51} < 2^{64}$), together with `canonical_mod_p`
($0 \le x < 2^{255}-19$). Emitted `linux_x86_64` code for `field.omg`,
`scalar.omg`, `x25519.omg`, and `ed25519.omg` contains zero `div`/`idiv`
instructions; the only branches inside `field.omg::mul` and
`canonicalize_witnessed` are Omega's fixed-size inline struct-copy loops.
High-level group-law algebraic identities (elliptic curve associativity
and Fermat's little theorem $z^{p-1} \equiv 1$) are validated by RFC 7748,
RFC 8032, Wycheproof edge cases, and bidirectional OpenSSL 3 differential
tests rather than proved in Stage 06.

## Post-Quantum modular arithmetic (ML-KEM-768 and ML-DSA-65)

[`native/pq/ml_kem768_poly.omg`](../native/pq/ml_kem768_poly.omg) /
[`ml_kem768.omg`](../native/pq/ml_kem768.omg) and
[`native/pq/ml_dsa65_poly.omg`](../native/pq/ml_dsa65_poly.omg) /
[`ml_dsa65_pack.omg`](../native/pq/ml_dsa65_pack.omg) /
[`ml_dsa65.omg`](../native/pq/ml_dsa65.omg) encode canonical
coefficient range at the element type level (`CoeffQ` with
`requires self.value < 3329` / `requires self.value < 8380417`), so every
polynomial read and write across NTT, INTT, multiplication, sampling, and
encoding is statically proved canonical without runtime range branches or
`% q` division fallbacks.

- **ML-KEM-768 ($q = 3329$):** `mul_mod_q_witnessed` and `div_6658_exact`
  prove exact branchless zero-`div` Barrett reduction via the identities
  $1{,}290{,}167 \cdot 3329 + 1{,}353 = 2^{32}$ and
  $645{,}083 \cdot 6658 + 4{,}682 = 2^{32}$, establishing
  $(q_{\text{out}} \cdot m + r_{\text{out}}) \cdot 2^{32} + s = x \cdot 2^{32}$
  with $0 \le s < 2^{32}$ (uniquely forcing $s = 0$ in $\mathbb{Z}$).
  `ct_select_u8` and `select_byte_at` prove branchless implicit rejection
  selection between $K'$ and $J(z \| c)$.
- **ML-DSA-65 ($q = 2^{23} - 2^{13} + 1 = 8{,}380{,}417$):**
  `mul_mod_q_witnessed` uses three Solinas folds ($2^{23} = q + 8191$) to
  prove the exact unscaled Euclidean identity
  $q_{\text{out}} \cdot 8380417 + r_{\text{out}} = \text{left} \cdot \text{right}$
  with zero `div` instructions and zero branches. `power2round` proves
  $r_1 \cdot 2^{13} + (r_0 + 4096) = r + 4096$, and `decompose` uses the
  Solinas identity $2^{19} = 2\gamma_2 + 512$ to prove exact unscaled
  reconstruction $r_1 \cdot 523776 + (r_0 + \gamma_2) + w \cdot q = r + \gamma_2$.
- **Boundary:** Algebraic ring identities ($\text{INTT}(\text{NTT}(f)) = f$
  and signature/KEM algebraic correctness) and rejection-sampling
  termination distributions are validated against official NIST ACVP
  FIPS 203 and FIPS 204 test vectors rather than proved in Stage 06. Emitted
  `linux_x86_64` and `linux_arm64` binaries for `tests/pq` contain zero
  `div`/`idiv`/`udiv`/`sdiv` instructions and zero dynamic linkage.

## Bitsliced AES-256-GCM, checked SIMD, constant-time audit, and upstream tracking

- **Hardware-accelerated + 4-block parallel bitsliced AES-128-GCM & AES-256-GCM with hardware CLMUL GHASH, SHA-256, and ARMv8.2 SHA-3 acceleration ([`native/aead/aes_hw.omg`](../native/aead/aes_hw.omg), [`aes256.omg`](../native/aead/aes256.omg), [`aes_gctr.omg`](../native/aead/aes_gctr.omg), [`ghash.omg`](../native/aead/ghash.omg), [`aes128_gcm.omg`](../native/aead/aes128_gcm.omg), [`aes128_gcm_session.omg`](../native/aead/aes128_gcm_session.omg), [`aes256_gcm.omg`](../native/aead/aes256_gcm.omg), [`aes256_gcm_session.omg`](../native/aead/aes256_gcm_session.omg), [`native/hash/sha2/compress32_hw.omg`](../native/hash/sha2/compress32_hw.omg), [`native/hash/keccak_hw.omg`](../native/hash/keccak_hw.omg)):**
  Implements FIPS 197 AES-128 (10 rounds) and AES-256 (14 rounds) with runtime
  inline-`cpuid` x86-64 AES-NI dispatch (`aesenc`/`aesenclast` on both public
  `[u8; 16]` and `Secret<u8>` `[Secret<u8>; 16]` lanes, plus 4-block pipelined
  GCTR, zero dynamic linkage), direct AArch64 ARMv8 AES (`aese`/`aesmc`, public
  and `Secret<u8>`, verified live on Apple Silicon under `PSTATE.DIT` in
  `tests/aarch64_dit/`), and a secrecy-polymorphic (`<const S: Secrecy>`)
  4-block parallel bitsliced fallback (`BitPlanes<S>`, Boyar–Peralta 115-gate
  S-box, SWAR 8×8 transpose). Likewise, `native/hash/sha2/compress32.omg`
  dispatches via inline-`cpuid` (`ShaNi`) on `linux_x86_64` to checked
  `sha256rnds2`/`sha256msg1`/`sha256msg2` while keeping `compress_witnessed`
  100% formally proved on the portable path, `compress32_hw.omg` exports
  direct AArch64 `compress_arm64_hw` (`sha256h`/`sha256h2`/`sha256su0`/`sha256su1`),
  and `keccak_hw.omg` exports direct ARMv8.2 SHA-3 (`eor3`/`rax1`/`bcax`)
  Keccak-f[1600] (`permute_arm64_hw` and `permute_secret_arm64_hw`, verified
  live on Apple Silicon and ARM64 CI under `PSTATE.DIT` + `sb` in `tests/aarch64_dit/`).
  On `linux_x86_64`, `ghash_aead` / `ghash_aead_secret` / `ghash_aead_secret_ct`
  dispatch via inline `cpuid` (`Pclmulqdq`) to checked `asm machine`
  `vclmul_step` (`vpclmulqdq`) with proved branchless BearSSL `bmul64` fallback;
  direct `gf128_mul_hw` / `gf128_mul_secret_hw` entry points also support
  hardware `pmull` on AArch64 targets that statically guarantee `Feature::Pmull`
  without introducing `libc::getauxval` dynamic linkage. Proves 4-block and tail
  GCTR counter-overflow impossibility (`MAX_GCTR_BYTES = 2^36 - 32`), 16-byte
  constant-time tag comparison, linear `AccessPlan` nonce-safe `Sender<'storage>`
  lifecycles, and total plaintext/key zeroization. Algebraic S-box and GCM
  equivalence against FIPS 197 / NIST SP 800-38D is checked by exhaustive
  256-byte S-box checks, official test vectors, and 131 bidirectional OpenSSL 3
  differential tests for both AES-128-GCM and AES-256-GCM.
- **Checked, proved SIMD ChaCha20 ([`native/aead/chacha20_simd.omg`](../native/aead/chacha20_simd.omg)):**
  Uses Omega's checked `asm machine` 4-lane vector operations (`vpaddd`,
  `vpxor_u32x4`, `vpor_u32x4`, `vpslld`, `vpsrld`, `vpshufd`, `vstore_le_u32x4`)
  with `reaches none` and zero `Unsafe`, lowering to SSE2 on `linux_x86_64`,
  NEON on `linux_arm64`, and catalog semantics in Psi, and emitting zero
  conditional branches, zero divisions, and zero register-indexed memory
  accesses on both targets. Every vector primitive, 4-lane rotation,
  quarter-round half-step (`simd_quarter_half_16_12`, `simd_quarter_half_8_7`),
  diagonal alignment (`align_diagonals`, `unalign_diagonals`),
  `add_initial_simd`, and 16-byte little-endian store carries formally proved
  per-lane `ensures` contracts ([Omega #30696](https://github.com/CathedralOS/Omega/issues/30696) /
  [PR #30714](https://github.com/CathedralOS/Omega/pull/30714)). `block_simd` is
  wired directly into `chacha20::xor_blocks` and `chacha20_poly1305` while
  retaining portable `chacha20::block` for differential and benchmark checks
  (shared checksum `6419318`).
- **Automated disassembly gate ([`tools/constant_time/`](../tools/constant_time/)):**
  `make verify-constant-time` (run inside `make qualify` and CI) builds the
  pure-Omega ELF64/x86-64/ARM64 decoder with `--every-validator` on both
  targets (zero Python, zero `objdump`, zero dynamic linkage) and audits all
  18 native crypto executables (`comparison`, `native_aead`, `curve25519`,
  `pq`, `native_vectors`, `hpke`, `secret_vectors`, `p256`, and `p384` on both `linux_x86_64`
  and `linux_arm64`) for zero whole-binary `div`/`idiv`/`udiv`/`sdiv`, zero
  indirect branches/calls, and zero `msr DIT, #0` clears while enforcing tight
  per-symbol branch and register-indexed memory budgets across 267 secret and
  core policy entries — including hardware x86-64 AES-NI (`aes_hw.omg`) and
  SHA-NI (`compress32_hw.omg`), secrecy-polymorphic 4-block bitsliced AES-128 &
  AES-256 routines, portable `bmul64` and x86-64 `vpclmulqdq` hardware GHASH, secrecy-polymorphic
  `chacha20` & `curve25519/scalar`, `chacha20_simd::block_simd` &
  `block_simd_secret`, 100% of ML-KEM-768 and ML-DSA-65 NTT/INTT/basemul loops
  (`ml_kem768_poly::block_loop`, `ml_kem768_poly::pair_loop`,
  `ml_dsa65_poly::block_loop`), `x25519_mlkem768.omg`, `hpke.omg`, `p256/*.omg`,
  `p384/*.omg`, `hmac_sha384.omg`, `hkdf_sha384.omg`, `hkdf_sha512.omg`,
  `pbkdf2_hmac_sha256.omg`, `argon2id.omg`, `blake3_modes.omg`, `secret.omg`,
  all opt-in `*_secret` routines (with hardware-enforced AArch64 `mrs x9, DIT` /
  `msr DIT, #1` / `sb` / `msr DIT, x9` frames mechanically verified across 96
  enforced / 101 total secret-executing ARM64 routines under guaranteed
  `FEAT_DIT` + `FEAT_SB` target policy), and `wipe.omg::write_cell` /
  `wipe.omg::wipe` / `wipe.omg::wipe_secret_remaining`.
- **Observable erasure boundary ([`native/wipe.omg`](../native/wipe.omg)):**
  All nine linear key/context handle `close` consumers (`aead/session.omg`,
  `aead/aes256_gcm_session.omg`, `curve25519/x25519.omg`,
  `curve25519/ed25519.omg`, `pq/ml_kem768.omg`, `pq/ml_dsa65.omg`,
  `pq/x25519_mlkem768.omg`, and `hpke/hpke.omg` `close_sender` /
  `close_recipient`), ephemeral secret buffers (Poly1305 one-time keys,
  AES-256 round keys, HKDF PRKs, HPKE/KEM intermediates), dynamic AEAD failure
  wipes, and `{crypto_entropy}` seeds pair proved zeroization with
  [`native/wipe.omg`](../native/wipe.omg), which uses Omega's
  `FieldAccess::External { read: None, write: true, exposure: Exported }` write
  policy over checked byte recasts so zero stores to the supplied slice cannot
  be elided on normal return. The ordinary zero loop remains alongside `wipe`
  where functional zero postconditions are proved; compiler spills, register
  copies, and abnormal exits remain outside its scope.
- **Upstream compiler fixes landed (included in pinned `c4a630c048fa`):**
  - [Omega PR #31380](https://github.com/CathedralOS/Omega/pull/31380) — Fixed Stage 05 `try_eval_const_int_expr` ignoring `const_bindings` and added overflow-safe call-by-value constant folding (`push_inlined_arg_substitutions`) plus redundant `Truth` premise stripping in `lower_match_proposition`, allowing 64-byte recursive transparent contract equations (`bytes_equal_from::<64>`, `big_endian_words_from`, `prefix_bytes_from`) to lower and verify in milliseconds.
  - [Omega PR #31364](https://github.com/CathedralOS/Omega/pull/31364) — Extended Stage 05 contract lowering (across both `source-rust/` and `source/`) to lower recursive value- and record-returning transparent mathematical equations (`machine ... -> T = ...;`) and `|proof|::Identity` checks in executable contracts, completing the ratified mathematical-definition surface ([Omega #30624](https://github.com/CathedralOS/Omega/issues/30624) / `#31133`).
  - [Omega PR #31319](https://github.com/CathedralOS/Omega/pull/31319) — Gated Psi bytecode VM secret deoptimization per machine instead of per module so pure-public machines stay on the fast VM path when `crypto_native` declares `Secret<T>` storage (2.3x–4x Psi speedup for downstream consumers).
  - [Omega PR #31263](https://github.com/CathedralOS/Omega/pull/31263) — Added target-aware dead-branch pruning for `BooleanConstant`, `BooleanNot`, `BooleanEqual`, and foreign-ISA `CpuSupports` conditionals across Stage 00 (`LiveBlocks`), `provider-admission`, and Psi (`capabilities.rs` + `runtime_cpu_supports`), and registered `OperationKind::PackedIntegerTernary` in `00_admit/machine.rs` secret-lane tracking so single-module cross-target hardware crypto dispatch (`aesenc`/`aese`/`sha256*`) compiles cleanly across x86-64, ARM64, and Psi.
  - [Omega PR #31251](https://github.com/CathedralOS/Omega/pull/31251) — Fixed `abstract_inlining` silently dropping `callee.secret_values` (`scalars` and `packed_types`) when inlining a secret callee into a caller (caught by our AArch64 DIT+SB binary gate on `aes256_gcm::seal_secret_valid`), and forbade inlining secret callees into callers with opaque boundary calls, suspensions, authored DIT/SB ops, or hardware entries.
  - [Omega PR #31248](https://github.com/CathedralOS/Omega/pull/31248) — Fixed Stage 05 mathematical definitions parameterized by `<const S: |secret|::Secrecy>` and admitted data-oblivious 128-bit hardware packed crypto instructions (`aesenc`/`aese`/`pclmulqdq`/`pmull`/`vclmul_step`/`sha256*`/`eor3`/`bcax`/`rax1`) on `Secret` lanes across both `source-rust/` and `source/`, closing the core hardware-crypto secret gap in [Omega #30626](https://github.com/CathedralOS/Omega/issues/30626).
  - [Omega PR #31194](https://github.com/CathedralOS/Omega/pull/31194), [PR #31195](https://github.com/CathedralOS/Omega/pull/31195), [PR #31200](https://github.com/CathedralOS/Omega/pull/31200), [PR #31215](https://github.com/CathedralOS/Omega/pull/31215), and [PR #31218](https://github.com/CathedralOS/Omega/pull/31218) (implementing [Omega #31016](https://github.com/CathedralOS/Omega/issues/31016) / ratified spec [PR #31149](https://github.com/CathedralOS/Omega/pull/31149)) — Independent AArch64 `Feature::Dit` and `Feature::Sb` target policies, shared checked processor timing-state model, automatic `mrs x9, DIT` / `str x9, [sp, #slot]` / `msr DIT, #1` / `sb` prologue and `ldr x9, [sp, #slot]` / `msr DIT, x9` epilogue lowering on AArch64 secret machines, checked AArch64 EL0 `mrs`/`msr DIT`/`sb` inline assembly with LIFO CFG timing-state verification, suspension-boundary DIT enforcement, mandatory final-emission `03_emit` machine-code CFG timing-state verification, and independent TCB #2 native PCC verifier checks. All secret binaries (`tests/secret`, `tests/aarch64_dit`, `tools/timing_check`, `tests/entropy`, `tests/fuzz`) guarantee `Feature::Dit` + `Feature::Sb` on `linux_arm64` and `macos_arm64`; `tests/aarch64_dit` verifies live hardware `PSTATE.DIT` bit-24 activation and exact caller restoration across secret primitives on real ARM64 silicon, and `tests/compile_fail/dit_*.omg` verify compile-time refusal of `msr DIT, #0` and unrestored DIT intervals.
  - [Omega PR #31153](https://github.com/CathedralOS/Omega/pull/31153) — Restored Stage 05 admission of non-kernel contract predicates and scalar helpers while preserving `#31129`'s executable machine refusal and non-exportability checks.
  - [Omega PR #31149](https://github.com/CathedralOS/Omega/pull/31149) — Ratified checked target timing-state specification (`PSTATE.DIT` / `sb` on AArch64 EL0 and platform-admitted DOITM on x86-64; compiler lowering tracked in [Omega #31016](https://github.com/CathedralOS/Omega/issues/31016)).
  - [Omega PR #31142](https://github.com/CathedralOS/Omega/pull/31142) — Admitted DOIT/DIT-safe packed SIMD operations on `Secret` lanes (`chacha20_simd::block_simd_secret` and `hchacha20_simd_secret`).
  - [Omega PR #31116](https://github.com/CathedralOS/Omega/pull/31116) + [Omega PR #31018](https://github.com/CathedralOS/Omega/pull/31018) — Admitted `LayoutStorage` + `AccessPolicy` (`FieldAccess::External`) on refined `data` types with `requires` clauses and fixed Psi typed-view alignment checks, enabling direct `CoeffQ::Observable` wiping in `ml_kem768.omg` and `ml_dsa65.omg`.
  - [Omega PR #31113](https://github.com/CathedralOS/Omega/pull/31113) — Fixed `FactTransportAccounting` false rejections on widened arithmetic paths.
  - [Omega #30622](https://github.com/CathedralOS/Omega/issues/30622) (spec [PR #30769](https://github.com/CathedralOS/Omega/pull/30769), implementation `#30770`–`#30775`, [PR #30907](https://github.com/CathedralOS/Omega/pull/30907), [PR #30965](https://github.com/CathedralOS/Omega/pull/30965)) — First-class constant-time secret handling (`Classified<T, S>`, `Secret<T>`, `select`, `Declassification` reach, Format 341 Psi secret carriers, data-oblivious x86-64/ARM64 lowering with DIT/DOIT gating, `--every-validator` parity, and secret fixed-array / borrowed primitive carrier coexistence).
  - [Omega PR #30635](https://github.com/CathedralOS/Omega/pull/30635) — Fixed `FactTransportAccounting` false `SilentSubstitution` rejections on widened integer constants and inlined exact-operation machine namespaces.
  - [Omega #30623](https://github.com/CathedralOS/Omega/issues/30623) ([PR #30651](https://github.com/CathedralOS/Omega/pull/30651), [PR #30657](https://github.com/CathedralOS/Omega/pull/30657)) — Enabled observable `FieldAccess::External` writes over checked scalar recasts (`native/wipe.omg`).
  - [Omega #30625](https://github.com/CathedralOS/Omega/issues/30625) ([PR #30708](https://github.com/CathedralOS/Omega/pull/30708)) — Single-step dynamic `@mutable [u8]` scalar store readback and disjoint-slot preservation.
  - [Omega #30696](https://github.com/CathedralOS/Omega/issues/30696) ([PR #30714](https://github.com/CathedralOS/Omega/pull/30714)) — Indexed per-lane scalar postconditions over checked SIMD integer writes.
  - [Omega #30689](https://github.com/CathedralOS/Omega/issues/30689) ([PR #30720](https://github.com/CathedralOS/Omega/pull/30720)) — Kept transferred obligations off `ConditionalBranch*` terminators during `view_descriptor_loads` and raised early-exit `if_convert` loop caps, eliminating all secret conditional branches in ML-KEM-768 and ML-DSA-65 NTT/INTT/basemul loops on both x86-64 and ARM64.
  - [Omega PR #30734](https://github.com/CathedralOS/Omega/pull/30734) — Accepted concrete zero-length fixed arrays (`[u8; 0]`) as unreachable element origins in `TargetOperationCorrespondence` placed-backing geometry validation while keeping schema checks fail-closed.
  - [Omega PR #30739](https://github.com/CathedralOS/Omega/pull/30739) — Propagated proved callee indexed `ensures` postconditions across forwarded `@mutable [u8]` slice calls (`Stored::ViewPayload`).
  - [Omega PR #30750](https://github.com/CathedralOS/Omega/pull/30750) — Canonicalized exact forwarded incoming-view loop element cells in Stage 06 so tail-recursive dynamic `@mutable [u8]` zeroization loops (`clear_slice_witnessed`) verify for arbitrary slice lengths.
- **Remaining proof-scope boundaries (non-blocking):**
  - Bounded recursive transparent mathematical `machine` equations now work directly in executable contracts ([Omega #30624](https://github.com/CathedralOS/Omega/issues/30624) closed via `#30754` / `#31133`, extended in [PR #31364](https://github.com/CathedralOS/Omega/pull/31364) and [PR #31380](https://github.com/CathedralOS/Omega/pull/31380)) and are used directly in [`comparison.omg`](../native/mac/comparison.omg) (`bytes_equal_from::<32>`/`<64>`), [`encode32.omg`](../native/hash/sha2/encode32.omg), and [`encode64.omg`](../native/hash/sha2/encode64.omg). Unbounded arbitrary-length multi-block streaming chunk invariance, whole-cipher algebraic identities (64/80-round SHA-2, S-box/GCM, curve group laws, NTT ring algebra), and loop-carried element-to-element slice copies remain outside Stage 06's bounded fragment and are validated by independent reference models, official NIST/RFC/Wycheproof vectors, and OpenSSL 3 differential suites.
  - Note on [Omega #30626](https://github.com/CathedralOS/Omega/issues/30626): checked 128-bit packed crypto ISA instructions (`vclmul_step`, AES, SHA-256, SHA-3 `eor3`/`rax1`/`bcax`) are landed and verified on both public and `Secret` lanes ([PR #31248](https://github.com/CathedralOS/Omega/pull/31248)); static zero-linkage AArch64 Linux feature detection without `libc::getauxval` (currently `ghash.omg`/`aes256.omg`/`compress32.omg` use inline `cpuid` on x86-64 and direct `*_arm64_hw` entry points for statically guaranteed AArch64 features) and `ADCS` big-integer carry chains remain optional future compiler enhancements.
