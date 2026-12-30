# Cryptography

Omega packages for reusable cryptographic operations in CathedralOS projects.
The first consumers are Network and Chromatic. Each package must identify its
provider, supported targets, authority boundary, known-answer tests and failure
behavior. Protocol policy stays with the consumer.

## Contribution requirements

Use established, maintained cryptographic providers for hosted targets. Keep
native bindings isolated and expose typed operations. Keep keys, certificates
and host policy out of pure wire codecs. Document what a successful call
guarantees. Never downgrade on provider failure. Do not commit credentials,
private keys, or captures from users.

## OpenSSL digests

`openssl` provides `{crypto_openssl}/digest.omg` for Linux x86-64 with
`libcrypto.so.3` and versioned OpenSSL 3 symbols. Consumers must explicitly
admit and delegate ForeignCodeExecution. See `tests/digests/build.omg`.
Native code runs with process privileges. Use a trusted loader, library,
provider and configuration. OpenSSL may read configuration and load modules.

- `sha256`, `sha384` and `sha512` accept byte slices. Read exactly the first
  32, 48 or 64 bytes of the returned Digest after checking its length.
- `websocket_challenge` is for RFC 6455 only. The 60 bytes are the ASCII
  base64 nonce followed by the ASCII GUID. Base64 encode the 20 result
  bytes in the protocol layer. This SHA-1 exchange provides no authentication.
- On any digest API failure the length and bytes are zero. Reject the result.
  A missing shared library or symbol can fail process startup.

Private bindings pass opaque pointer-sized values in the platform ABI.
Each invocation owns one EVP context, copies input through a 4096-byte
buffer, checks each provider result and frees the context before returning.
No pointers into caller storage are retained. These digests alone provide
neither signature verification nor a keyed authenticator.

Run `make verify` with Omega f0013bcf and OpenSSL 3. Native tests check
whole digests of empty input, abc, zero-filled buffers of 4095, 4096,
4097 and 16385 bytes, and the RFC 6455 example. Reproduce the boundary
vectors with e.g. `head -c 4097 /dev/zero | sha256sum`. A separate process
loads only OpenSSL's null provider and verifies failure without fallback.

## Protocol authentication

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
refusal. The tests use published sample keys only.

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
