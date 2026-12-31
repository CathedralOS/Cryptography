# Security boundaries

## Deployment

Production qualification is pending. Follow the [release checklist](docs/qualification.md)
to identify the reviewed revision, platform and provider before deployment.

The OpenSSL ABI targets Linux x86-64. The native vector suite targets
Linux x86-64 and Linux ARM64. Select the provider when designing
the consumer. In hosted applications prefer established, maintained providers
and enforce deployment policy outside these packages. Never retry a failed
provider operation with a different algorithm, configuration or package.

* OpenSSL runs with process privileges. Trust the loader, library, provider
  modules and process configuration. OpenSSL may read configuration and load
  modules. A missing library or symbol can prevent program startup. The package
  uses the default OpenSSL library context and makes no FIPS mode assertion.
* The native package uses checked Omega code, including the matching Omega
  core library. Treat the compiler, proof checker, code generator, runtime
  and hardware as trusted. The package does not select a host provider.
* The native keyed operations are new implementations. Require independent
  review of the code, target binaries and protocol integration before using
  them to protect production secrets. There is no certification or complete
  functional correctness proof. The [verification notes](docs/verification.md)
  distinguish proven contracts from tested behavior.

## Secrets and protocols

Use a trusted cryptographic random source for keys. The native package
expects the caller to supply keys. The hosted package can generate
ephemeral session keys and authenticate and encrypt records. Neither
package stretches passwords, verifies signatures or provides replay
protection. A bare digest is useful only with an independently
trusted expected value. Authenticate the complete framed message, including
protocol version and context as appropriate. Reject malformed tag lengths
before entering the fixed-size verification APIs. Bind the algorithm to
the protocol context. HMAC-SHA-512 and KMAC256 both use 64-byte tags.
Their typed APIs distinguish them, but a byte string carries no algorithm ID.

Treat input lengths and verification outcomes as observable. Tag comparisons
read every byte and combine differences before deciding. There is no general
constant-time guarantee across machines, compilers or the interpreter.
On normal return, native AEAD sender, X25519, Ed25519, ML-KEM-768 and
ML-DSA-65 key consumers explicitly [wipe](native/wipe.omg) the caller's
borrowed key or seed storage. Each zero store is observable under Omega's
`External` access rules. Stack spills, registers, other copies, crash dumps
and interrupted cleanup remain outside that guarantee.

If a deployment requires secure erasure, hardware
key isolation or certified side-channel resistance, use a provider that
meets those requirements. Do not use production secrets in test programs.

Treat live hash state as sensitive. SHA-2, SHA-3 and SHAKE access policies
restrict issuance, mutation and consumption. Callers can still read
buffered input and intermediate words. Never log a stream or accept a
serialized stream as a substitute for hashing the original data.

The fixed-size MAC key wrappers borrow existing storage. They prevent
accidental exchange of typed keys and tags across algorithms but permit
explicit access to their bytes. The owner must manage the original
storage and its lifetime. Hosted digest and HMAC calls cleanse their
4096-byte input staging buffers on both success and failure. Hosted HMAC
also cleanses its key staging buffer. These guarantees apply to the named
buffers on normal return, including provider errors.

## Authenticated records

Use a distinct key per algorithm, protocol, sender and direction. Authenticate
an unambiguous encoding of the version, purpose and record identity as
associated data. Enforce replay policy and rate limits externally. An
authentic record may still be stale. Never negotiate an algorithm by
trying multiple decryptions. Validate tag and nonce widths before parsing.

The managed sender owns an exclusive borrow of a fresh key. Its access
plan restricts issuance to `start`, mutation to `seal` and consumption to
`close`. Each reserved nonce has four zero bytes followed by an unsigned
64-bit big-endian counter starting at zero. Reservations count even if
input validation or a provider call later fails. Only successful calls
publish the nonce, ciphertext and tag. Check the status on every call.
The first successful reservation can legitimately use an all-zero nonce.
The hard limit of 2²⁴ attempts
per sender is a library policy. Set a lower budget where appropriate.
Use a fresh sender after a fork, snapshot restore, process migration that
could duplicate state, or restart. No sender state can safely be resumed
from a copy. The API provides no durable key store or recovery service.

The interoperability API delegates key generation, nonce allocation,
rotation and destruction to the caller. A repeated nonce under one key can
compromise confidentiality and authenticity. Never use a fixed nonce from
the known-answer tests with a real key. Protect externally supplied keys
and any copies separately.

The wrapper publishes decrypted bytes only after successful finalization
and exact output-length checks. The named input, candidate output and final
scratch buffers are cleansed on return. Generation failure and explicit
close cleanse the caller's 32-byte key buffer. None of these operations
erase other copies, crash dumps or swapped memory. The caller owns and
must protect successful plaintext output. Keep OpenSSL and the runtime
environment within the trusted boundary.

The hosted MAC comparison accepts only the selected 20-byte or 32-byte
profile. STUN credential derivation stages provider output privately and
copies exactly 16 or 32 bytes after checking the return code and count.
It clears the remaining caller storage and cleanses the named temporary
buffers. The caller remains responsible for clearing a successful key.

## Maintenance and reporting

Keep foreign declarations package-private under `openssl/ffi`. Keep foreign
test oracles confined to test programs. Preserve the native package's empty
service set. Keep protocol policy, certificates and keys out of wire codecs.
Review all compiler and provider updates against the full suite and inspect
generated tag comparisons on each supported target.

Report suspected security defects privately to the repository maintainers.
Include the affected revision, compiler, platform, provider version and a
minimal reproducer using synthetic inputs. Never share live credentials,
private keys, raw user captures or confidential messages.
