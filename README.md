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
