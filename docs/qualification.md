# Release qualification

**Status — pending independent review.** A successful CI run records the
automated checks for one revision. Merging a pull request confers no audit
result, certification or approval for production deployment.

## Candidate scope

| Component | Test configuration | Boundary to review |
| --- | --- | --- |
| `{crypto_native}` (`reaches none`) | Linux x86-64 and Linux ARM64 | SHA-2, SHA-3, SHAKE, BLAKE3, HMAC, HKDF, KMAC, ChaCha20-Poly1305 (portable + checked SSE2/NEON SIMD), bitsliced AES-256-GCM, Field25519 / X25519, Ed25519, ML-KEM-768, ML-DSA-65, the pinned Omega core, and emitted machine code |
| `{crypto_entropy}` (`reaches Random`) | Linux x86-64 and Linux ARM64 | Direct Linux `getrandom` syscall integration, fail-closed keygen/encapsulation/hedged-signing wrappers, and zero dynamic linkage |
| `{crypto_openssl}` (`reaches ForeignCodeExecution`) | Linux x86-64, versioned `libcrypto.so.3` | EVP lifetimes and lengths, provider policy, entropy, AEAD, key cleanup, and error handling |
| Compatibility paths | Linux x86-64, OpenSSL 3 | SHA-1 for WebSocket and STUN, MD5 for legacy credentials. Verify trusted protocol selection and refusal on provider error. |

The ARM64 CI job executes the native hash/MAC/KDF vectors, native AEAD (ChaCha20-Poly1305 portable + NEON SIMD and AES-256-GCM), Curve25519/Ed25519, ML-KEM-768/ML-DSA-65, live OS-entropy keygen, reference checks, million-byte test, isolated tag comparisons, 24-workload benchmark, and report checker. The interpreter, differential tests, pure-Omega constant-time disassembly gate (auditing both x86-64 and ARM64 binaries), and fault providers run on the x86-64 host. Other targets, durable key storage, fork-safe session migration, hardware isolation, and a general constant-time guarantee are outside this candidate. Review [security boundaries](../SECURITY.md) and [proof and test coverage](verification.md) alongside the source.

## Evidence for each candidate

1. Record the repository commit, pinned Omega commit, and compiler binary
   digest. Use matching core sources. Rebuild from a clean checkout using
   the commands in the [README](../README.md). Run `make -j2 qualify`.
2. Require both `verify` and `native-arm64` to pass for that revision.
   When reviewing a PR, distinguish the tested merge commit from the head.
   Check the final main run again. Retain the workflow URL and logs,
   including every validator result and the ARM64 execution results.
3. Download the `qualification-evidence` artifact within 30 days. It records
   source and compiler identities, build paths, provider information, linked libraries
   of the hosted record test, consumer checksums, the 112-routine constant-time
   audit (`constant-time-audit.txt`), and benchmark samples.
   Archive it with the release record. The checksums identify test
   executables. They give no independent provenance for a release.
   Use the recorded absolute source and library roots to reproduce these
   files. The [path sensitivity experiment](verification.md#source-paths)
   explains why the paths matter.
   CI also publishes the uncompressed `consumer-sha256.txt` separately.
   Compare its artifact digest across runs to detect changes to the recorded
   executables without comparing ZIP metadata. ARM64 verifies its cross-built
   test binaries against `consumer-sha256.txt`, the comparison consumer against
   `comparison-sha256.txt`, and both the 24-workload benchmark and its report
   checker against `benchmark-sha256.txt`. Inspect `native-linkage.txt` and
   `native-segments.txt` (all 24 `PURE_BINARIES`), `constant-time-audit.txt`,
   and [review both comparison routines](verification.md#generated-comparisons).
   Compare baseline and candidate timings on the same idle host with
   [the benchmark checker](verification.md#benchmark-comparisons).
   Archive `platform-benchmarks` alongside the evidence. It contains
   median timings for both architectures across all 24 workloads, CPU
   descriptions, source identities, and checksums for the benchmark and report
   checker executables.
4. Reproduce the provider configuration on the intended host. Confirm
   the loaded library, version, entropy source and configuration.
   Exercise null-provider refusal. Review changes to the compiler, its
   dependencies, foreign ABI, CI actions and runner images since the
   last reviewed revision. Measure on deployment hardware and compare
   repeated samples with the deployment's performance budget.

## Independent review

The reviewer must be qualified in cryptographic implementation and
independent of the implementation work. Give them the exact revision and
the evidence above. Request a written assessment covering the following.

* Trace initial values, padding, domain separation, byte ordering, length
  carry, block boundaries, tag widths and key derivation limits to the
  cited standards. Check the imported core routines and the correspondence
  between checked code and deployed binaries.
* Inspect the handling of key material and generated tag comparisons for
  each target. Assess secret-dependent control flow, memory access, copies,
  cleanup and the scope of any timing claims on the intended hardware.
* Review all versioned foreign declarations against the supported headers.
  Confirm fail-closed behavior, tag verification before plaintext release,
  cleanup on every provider result, and the limits of the managed sender.
* Review the consuming protocol's authentication context, nonce uniqueness,
  key separation, rotation, replay controls and legacy algorithm policy.
  Record any excluded paths explicitly.

Track findings privately when sensitive. Record the affected revision,
severity, fix, regression test and independent retest. Resolve every
release-blocking finding before approval. Reopen review for any material
change to the assessed implementation, compiler, provider or target.

## Release decision record

Before publishing, the release owner records each item below. Missing
evidence leaves the candidate pending.

| Required record | Initial state |
| --- | --- |
| Immutable candidate commit, workflow URL, artifacts and reproduced builds | Attach for the selected revision |
| Supported deployments, provider policy and measured performance | Deployment owner pending |
| Independent reviewer, scope, report and closure of findings | Pending |
| Distribution rights, dependency notices and repository license | Maintainer decision pending |
| Maintainer responsible for private reports, fixes, support window and rollback | Pending |
| Reviewed release contents, signed tag, artifact digests and provenance | Pending |

If a release must be withdrawn, identify affected revisions and deployments,
stop further distribution, notify maintainers through the private reporting
channel and roll back to a reviewed build if one exists. Coordinate key
rotation with affected operators when warranted. Never restore a saved
sender counter or reuse a session key during rollback.
