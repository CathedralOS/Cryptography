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
