# Security boundaries

## Deployment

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

Use a trusted cryptographic random source for keys. No component here
generates keys, stretches passwords, encrypts data, verifies signatures or
provides replay protection. A bare digest is useful only with an independently
trusted expected value. Authenticate the complete framed message, including
protocol version and context as appropriate. Reject malformed tag lengths
before entering the fixed-size verification APIs.

Treat input lengths and verification outcomes as observable. Tag comparisons
read every word and combine differences before deciding. There is no general
constant-time guarantee across machines, compilers or the interpreter.
The native implementation may leave key material and intermediate state in
stack frames, registers or compiler-generated copies. Omega supplies no
guaranteed erasure here. If a deployment requires secure erasure, hardware
key isolation or certified side-channel resistance, use a provider that
meets those requirements. Do not use production secrets in test programs.

The fixed-size MAC key wrappers borrow existing storage. They prevent
accidental exchange of typed keys and tags across algorithms but permit
explicit access to their bytes. The owner must manage the original
storage and its lifetime. Hosted digest and HMAC calls cleanse their
4096-byte input staging buffers on both success and failure. Hosted HMAC
also cleanses its key staging buffer. These guarantees apply to the named
buffers on normal return, including provider errors.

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
