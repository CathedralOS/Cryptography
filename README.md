# Cryptography

Omega packages for CathedralOS applications. Choose a package explicitly in
the consumer's build plan. Both target Linux x86-64. The native package
also targets Linux ARM64.

| Package path | Import root | Authority | Operations |
| --- | --- | --- | --- |
| [openssl](openssl/) | `{crypto_openssl}` | `ForeignCodeExecution` | OpenSSL 3 AES-256-GCM, ChaCha20-Poly1305, ephemeral keys, SHA-256, SHA-384, SHA-512, WebSocket challenge, HMAC and STUN/TURN credentials |
| [native](native/) | `{crypto_native}` | `reaches none` | SHA-2, SHA-3, SHAKE, BLAKE3, HMAC-SHA-256, HMAC-SHA-512, HKDF-SHA-256, KMAC256, ChaCha20-Poly1305, X25519, Ed25519, ML-KEM-768 and ML-DSA-65 |

Use a maintained provider on hosted systems. A provider error must end the
operation. No package automatically switches implementations. The new native
code has local proofs and interoperability tests. It has not undergone an
independent cryptographic audit. Read [security and assurance](SECURITY.md)
before using it with secrets.

**Release status** — Independent cryptographic review is pending.
The [qualification checklist](docs/qualification.md) identifies the evidence
needed to designate a production release and the scope of the automated tests.

## Select a provider by name

The root [Omega workspace](build.omg) lists `crypto_native` and
`crypto_openssl`. Run `make verify-workspace` with the compiler and
library from [verification](#verification) to check both package roots.
When using a Git source, pin a full commit containing this catalog and
select the package explicitly with
`PackageSelection::Named { package: "crypto_openssl" }` or
`PackageSelection::Named { package: "crypto_native" }`.
Keep the same reach ceiling as in the corresponding example. Selecting
a provider does not enable foreign code execution.

## Start with a working consumer

| Task | Example | Build plan | Run from the repository root |
| --- | --- | --- | --- |
| Sign a message and reject an altered one | [Native HMAC](examples/native_mac/main.omg) | [No delegated services](examples/native_mac/build.omg) | `make native_mac` |
| Encrypt and authenticate one in-memory record | [Managed AES-GCM](examples/hosted_records/main.omg) | [OpenSSL 3](examples/hosted_records/build.omg) | `make hosted_records` |

Follow the [toolchain setup](#verification) first. Both examples exit
silently on success and trap on a failed check. When copying a build
plan, adjust its dependency path relative to the new consumer directory.
The HMAC example uses public fixture bytes. Provision a secret key for
real messages.

See the [source guide](docs/architecture.md) to trace an operation, find
the corresponding tests or change a provider binding.

## Native Omega

Register the [native package with no delegated services](examples/native_mac/build.omg).
The APIs take borrowed byte slices and use fixed local storage. They require
no foreign libraries, entropy source, allocator or process configuration.
The caller must establish the input bounds in each machine's `requires` clause.
Use the exported length domains in caller contracts to keep them in sync
with the implementation. For example, `message.length in |hmac|::MessageLength`
reserves space for the HMAC inner pad. Existing numeric bounds still work.

| Module under `{crypto_native}` | Calls | Result |
| --- | --- | --- |
| [hash/sha224.omg](native/hash/sha224.omg) | `hash(input)` | Typed 28-byte digest |
| [hash/sha256.omg](native/hash/sha256.omg) | `hash(input)`, `digest(input)` | Typed digest or 32 raw bytes |
| [hash/sha512.omg](native/hash/sha512.omg) | `hash(variant, input)` | SHA-384, SHA-512, SHA-512/224 or SHA-512/256 |
| [hash/sha3.omg](native/hash/sha3.omg) | `hash(variant, input)` | SHA3-224, SHA3-256, SHA3-384 or SHA3-512 |
| [hash/shake.omg](native/hash/shake.omg) | `expand(variant, input, output)` | SHAKE128 or SHAKE256, filling the caller's slice |
| [hash/blake3.omg](native/hash/blake3.omg) | `hash(input)` | Unkeyed BLAKE3 with the default 32-byte output |
| [mac/hmac_sha256.omg](native/mac/hmac_sha256.omg) | `sign(key, message)`, `accept(key, message, tag)` | Typed 32-byte tag or a Boolean |
| [mac/hmac_sha512.omg](native/mac/hmac_sha512.omg) | `sign(key, message)`, `accept(key, message, tag)` | Typed 64-byte tag or a Boolean |
| [mac/kmac256.omg](native/mac/kmac256.omg) | `sign(key, message, customization)`, `accept(key, message, customization, tag)` | Typed 64-byte tag or a Boolean |
| [kdf/hkdf_sha256.omg](native/kdf/hkdf_sha256.omg) | `derive(salt, input_key_material, info, output)` | Fills a mutable slice of 1–8160 bytes. Other lengths return false and leave the destination untouched. |
| [aead/chacha20_poly1305.omg](native/aead/chacha20_poly1305.omg) | `seal(...)`, `open(...)` | RFC 8439 ChaCha20-Poly1305 AEAD; clears plaintext on any failure or tag mismatch |
| [aead/chacha20_simd.omg](native/aead/chacha20_simd.omg) | `block_simd(key, counter, nonce)` | Checked 4-lane SIMD `asm machine` ChaCha20 block (SSE2 on x86-64, NEON on ARM64, catalog semantics in Psi) |
| [aead/session.omg](native/aead/session.omg) | `start(...)`, `seal(...)`, `open(...)`, `close(move sender)` | Linear `AccessPlan` nonce-safe AEAD sender with proved key and rejected-plaintext zeroization |
| [curve25519/x25519.omg](native/curve25519/x25519.omg) | `start(...)`, `public_key(...)`, `exchange(...)`, `close(move key)` | RFC 7748 X25519 over proved `Field25519` with low-order rejection and linear `SecretKey` zeroization |
| [curve25519/ed25519.omg](native/curve25519/ed25519.omg) | `from_seed(...)`, `public_key(...)`, `sign(...)`, `verify(...)`, `close(move key)` | RFC 8032 Ed25519 with strict canonical decoding, small-order rejection, and linear `SigningKey` zeroization |
| [pq/ml_kem768.omg](native/pq/ml_kem768.omg) | `generate(...)`, `import_validated(...)`, `encapsulate_deterministic(...)`, `decapsulate(...)`, `close(move key)` | FIPS 203 ML-KEM-768 with proved mod-3329 Barrett arithmetic, `CoeffQ` bounds, §7.2/§7.3 validation, branchless implicit rejection, and linear `DecapsulationKey` zeroization |
| [pq/ml_dsa65.omg](native/pq/ml_dsa65.omg) | `generate(...)`, `from_bytes(...)`, `sign_deterministic(...)`, `sign_hedged(...)`, `verify_pure(...)`, `close(move key)` | FIPS 204 ML-DSA-65 with proved mod-8380417 Solinas arithmetic, `CoeffQ` bounds, proved `Power2Round`/`Decompose`, strict norm/hint checks, and linear `SigningKey` zeroization |

For new protocols prefer the fixed-width typed API. Each MAC module has
its own `Key<'storage>` and `Tag`. A key borrows a 64-byte array for HMAC-SHA-512
or a 32-byte array for HMAC-SHA-256 and KMAC256. The key cannot be copied
as a value. `sign` returns a tag and `accept`
verifies it. KMAC takes the customization before the tag. Use
`sha256.hash` (Omega spelling `|sha256|::hash`) for a distinct `Digest`.
The raw byte APIs `authenticate` and `verify` remain available for protocol compatibility.

```omega
use {crypto_native}/mac/hmac_sha256.omg as hmac;

machine authentic(secret: @[u8; 32], message: @[u8], tag: @|hmac|::Tag) -> bool8
    requires message.length in |hmac|::MessageLength
    reaches none
{
    let key: |hmac|::Key<'_> = |hmac|::Key { bytes: secret };
    |hmac|::accept(@key, message, tag)
}
```

* SHA-256 accepts at most `MAX_BYTES` (2⁶¹ − 1 bytes). HMAC-SHA-256 accepts keys up to
  that limit and messages up to `MAX_MESSAGE` (64 fewer bytes).
* HMAC-SHA-512 accepts any key slice and reserves 128 bytes of the SHA-512
  byte count for the inner pad. Its `MAX_MESSAGE` is 2⁶⁴ − 129 bytes.
  For both HMACs use random keys and reject truncated or extended tags during parsing.
* HKDF always extracts before expanding. Its salt and input key material
  have the HMAC-SHA-256 key and message limits. The `MAX_INFO` bound reserves room
  for the previous block and counter. Empty salt implements the RFC 5869
  default. Use distinct, unambiguously encoded `info` values for distinct
  purposes, roles and output lengths. Derive only from high-entropy input.
* KMAC256 uses the fixed-output construction in SP 800-185 with L = 512 bits.
  Both parties must agree on the exact customization bytes. Empty customization
  is supported. `MAX_CUSTOMIZATION` is 2⁶¹ − 1 bytes. Use a separate key for
  each algorithm. Reject any verification returning false.

### Streaming SHA-224 and SHA-256

Create a linear `Stream` with `start()`. Append slices with `update` and
consume the stream exactly once using `finish` or `discard`. Empty updates
are valid. The sum of all slice lengths must be at most 2⁶¹ − 1 bytes.
The `sha256` module's `can_append(prior_bytes, additional_bytes)` proof
predicate expresses this limit for either algorithm. It can appear in
contracts that forward a slice to an existing stream.
Use the state as issued. SHA-2, SHA-3 and SHAKE permit inspection but
reserve construction, field writes and consumption for their API operations.
Code that used struct literals or changed fields directly must switch to
the streaming calls. Discard consumes the handle without promising memory erasure.
See [the streaming consumer](tests/native/stream.omg).

### Wider digests and extendable output

`sha512` and `sha3` take a module-specific `Variant` at `start` and support
the same update, finish and discard sequence. The exposed digest is
`bytes[..length]` with a zero tail. SHA-512/224 and SHA-512/256 use distinct
initial values, so taking a prefix of SHA-512 gives a different result.
The wide SHA-2 stream counts up to 2⁶⁴ − 1 bytes and writes a 128-bit bit count.
Its `sha512` module has a separate `can_append` predicate for that limit.

For SHAKE use `start` and `update` on an `Absorber`. Consume it with
`finish` to obtain a `Reader`. Repeated `read` calls continue the output
stream. Consume the reader with `close`. Longer outputs share the shorter
output as a prefix. Agree on an output length and purpose in the protocol.

### Streaming BLAKE3

Use `start`, `update` and either `finish` or `discard`. Consumers can read
`stream.total` and establish `can_append(stream.total, input.length)` before
each update. The limit for both one-shot and streamed input is 4 TiB minus
1 KiB. The [portable core](docs/architecture.md#trace-a-native-operation)
has a fixed-size tree stack and a bounded chunk counter. Only unkeyed
hashing is exposed. Use a MAC for message authentication.

## Hosted digests

Import [`{crypto_openssl}/digest.omg`](openssl/digest.omg). Follow the
[consumer build plan](tests/digests/build.omg) to admit and explicitly
delegate `ForeignCodeExecution`. Linux x86-64 requires `libcrypto.so.3` with
versioned `OPENSSL_3.0.0` symbols.

* Check `Digest.length` **before** reading the corresponding prefix of
  `Digest.bytes`. `sha256`, `sha384` and `sha512` return 32, 48 and 64 bytes
  respectively on success. On API failure the length and all 64 bytes are
  zero. SHA-256 also rejects inputs longer than 2⁶¹ − 1 bytes.
* `websocket_challenge` accepts exactly 60 bytes, the ASCII base64 nonce
  followed by the ASCII GUID. Base64 encode the successful 20-byte SHA-1
  result at the protocol layer. Use this only for the RFC 6455 handshake.
  It supplies no peer authentication.

## Hosted authenticated encryption

For temporary records within a single process use [session](openssl/session.omg).
See the [working consumer](examples/hosted_records/main.omg) for the full
sequence and the [record tests](tests/aead/main.omg) for error handling.

1. Provide exclusive 32-byte storage, an algorithm and a record budget
   between 1 and 2²⁴ to `start`. It generates a fresh key using
   `RAND_priv_bytes`. Handle `Unavailable` by ending the operation.
2. For a `Ready` sender, call `seal` with associated data and plaintext.
   A successful call produces the same number of ciphertext bytes as
   plaintext plus a separate 12-byte nonce and a 16-byte tag.
   Save all three and preserve the original length. Every attempt uses
   one slot, even on failure. Rotate to a new sender when exhausted.
3. Call `open` with the same sender, nonce, associated data, exact
   ciphertext slice and tag. Use only the original length of the output
   and only on `Success`. The sender can still open records after
   exhausting its encryption budget.
4. Consume the sender with `close` to cleanse the borrowed key. The sender
   can no longer open records. Protect any other copies of key material.
   Never fork, clone or roll back an active sender.

For externally provisioned protocol keys, [aead](openssl/aead.omg) exposes
`Key`, `Nonce`, `Tag`, `seal_with_nonce` and `open`. Only use the explicit
nonce API if the protocol guarantees a unique nonce for every encryption
under that key, including across processes and restarts. Call
`session.erase` on the key storage when finished.

Both APIs support AES-256-GCM and ChaCha20-Poly1305. Each record accepts
up to 4096 bytes of associated data and 4096 bytes of payload, including
empty inputs. Output buffers are 4096 bytes. Unused output bytes are
zero. On failure, `open` clears the plaintext and sealing clears the
ciphertext and tag. Managed sealing also clears the output nonce.
Reject every status other than `Success` and
avoid returning detailed error distinctions to an untrusted peer.
Read [key and record handling](SECURITY.md#authenticated-records) before use.

## Protocol authentication

For fixed 32-byte keys, `sign_sha256` borrows a `Sha256Key` and returns a
`SignResult`. Match `Signed` to obtain a `Sha256Tag`. Reject both
`MessageTooLong` and `ProviderFailure`. Pass a full typed tag to
`accept_sha256`. See the [typed consumer](tests/authentication/main.omg).

Use `{crypto_openssl}/mac.omg` for short messages. The same provider
and execution requirements apply. The package calls OpenSSL 3 HMAC
with an explicit output buffer. It accepts binary keys of 1 to 512 bytes
and messages up to 4096 bytes, including empty messages. Require a
suitable high-entropy key for the chosen protocol. Key distribution,
protocol framing and replay checks belong to the caller.

- `sha256` returns a full 32-byte tag. `verify_sha256` checks it.
- `stun_integrity` and `verify_stun_integrity` are for the interoperable
  20-byte HMAC-SHA1 MESSAGE-INTEGRITY attribute in STUN. Select the
  required algorithm from trusted transaction state. Never retry a
  failed SHA-256 check with this operation.
- A zero-length result or false verification always means refusal.
  Verify only full tags. The comparison uses OpenSSL CRYPTO_memcmp
  for equal public lengths. There is no timing guarantee for the rest
  of the protocol or the caller. The temporary key buffer is cleared
  with OPENSSL_cleanse. The package cannot erase caller-owned keys,
  compiler-created copies or provider storage.

`make verify` includes RFC 4231 and RFC 2202 cases 1 and 2, full and
truncated comparisons, wrong tags, buffer boundaries and null-provider
refusal. The suites use published fixtures, synthetic inputs and disposable
session keys.

## STUN and TURN long-term credentials

[stun.omg](openssl/stun.omg) implements the RFC 8489 long-term
credential key calculation with OpenSSL 3 EVP. It accepts a nonempty
visible ASCII username, realm and password. Colons are permitted only
in the password. The combined username, colon, realm, colon and password
must fit 512 bytes. Internationalized credentials and normalization are
outside this profile.

- `derive_sha256` writes 32 key bytes. Use the algorithm negotiated by
  the protocol and the independently provisioned identity and realm.
- `derive_legacy` writes 16 bytes using MD5 for explicit interoperability
  with classic STUN or TURN. Never retry with this algorithm on failure.
  Neither calculation is suitable for password storage. Use high-entropy,
  short-lived credentials and protect the channel and process.
- Both functions return the exact key length or zero. The caller supplies
  a mutable 512-byte output. Failure clears it. Supply only the returned
  prefix to the appropriate MAC operation. Call `clear` when done.

OPENSSL_cleanse clears the local concatenation buffer and output on
failure. The caller owns original input storage. Compiler, provider and
register copies may remain. No key memory locking is provided.

The [authentication tests](tests/authentication/main.omg) use synthetic
credentials. The classic result agrees with coturn's turnadmin key for
the same three inputs. The SHA-256 result agrees with the OpenSSL CLI.
The unavailable-provider test checks both calls with the null provider.

## Verification

Use [Omega 194d93dc1b9](https://github.com/CathedralOS/Omega/tree/194d93dc1b9b081a86451f043929d1c2e3c999fc)
with its matching core library, GNU Make 4.2 or newer and GNU `timeout`. Omega 0.1.0
lacks the required slice helpers. For sibling source checkouts, build
`cargo build --locked --release -p omega` from Omega, then run the following
from Cryptography.

```console
export OMEGA_LIBRARY_ROOT="$PWD/../Omega/source/library"
export OMEGA="$PWD/../Omega/target/release/omega"
make verify
```

With the matching compiler and library already configured, use `make verify`.
The [workflow](.github/workflows/verify.yml) pins the compiler revision.
Each target checks formatting, verifies contracts and rebuilds its programs.

| Target | Coverage |
| --- | --- |
| `make verify-examples` | Check, build and run both consumer examples |
| `make verify-native` | Native and interpreted vectors, tag rejection, [SHA-256, HMAC and HKDF reference checks](tests/reference/) and a million-byte workload |
| `make verify-openssl` | Digest, WebSocket, HMAC, credentials, authenticated encryption, key lifecycle, staging boundaries and a separate null-provider process |
| `make verify-differential` | Native results against OpenSSL for 257 short cases, 4097 seeded cases and large staging boundaries |
| `make verify-rejections` | Expected compiler errors for invalid hash states and widths, forged senders, key reads, counter resets, invalid budgets and ownership violations |
| `make verify-faults` | Isolated Omega providers simulate initialization, update, finalization, return-value and size errors |
| `make build-arm64` | Cross-compile the native vectors, reference suite, million-byte test and benchmark for the ARM64 CI runner |
| `make verify-comparison` | Check the [reviewed MAC comparison executables](docs/verification.md#generated-comparisons) for both architectures |
| `make benchmark` | Run the [Omega benchmark](benchmarks/main.omg) and report the median of five batches per workload as CSV |
| `make compare-benchmarks BASELINE=before.csv` | Check the latest benchmark against a saved report from the same machine. Optionally set `CANDIDATE=after.csv` |
| `make qualify` | Run all checks, repeat builds with compiler stage validators, compare binaries and emit SHA-256 checksums |

See [the verification notes](docs/verification.md) for the evidence
and performance measurements. The [proof boundaries](docs/proof-boundaries.md)
show how to reproduce the remaining gaps in SHA-2 verification.
