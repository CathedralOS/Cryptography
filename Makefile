OMEGA ?= omega
SOURCES := build.omg openssl/*.omg openssl/ffi/*.omg native/*.omg native/*/*.omg native/hash/sha2/*.omg entropy/*.omg examples/*/*.omg tests/*/*.omg benchmarks/*.omg benchmarks/compare/*.omg tools/constant_time/*.omg tools/timing_check/*.omg
SUITES := digests authentication aead unavailable native native_aead curve25519 p256 p384 rsa pq hpke secret entropy fuzz long reference differential
EXAMPLES := native_mac hosted_records

.PHONY: verify format-check verify-native verify-openssl verify-differential verify-faults interpreted $(SUITES)
verify: verify-workspace verify-native verify-openssl verify-differential verify-faults verify-rejections verify-examples

.PHONY: verify-workspace
verify-workspace: format-check
	timeout 300 $(OMEGA) --check --verify build.omg </dev/null

.PHONY: verify-examples $(EXAMPLES)
verify-examples: $(EXAMPLES)
$(EXAMPLES): format-check
	timeout 120 $(OMEGA) --check --verify examples/$@/build.omg </dev/null
	timeout 120 $(OMEGA) build --build-dir build/examples/$@ examples/$@/build.omg </dev/null
	timeout 10 build/examples/$@/$@ </dev/null

# An unrelated rejection (including a parser or build failure) is not a pass.
# Use the ordinary consumer plans and require the pinned compiler diagnostic.
HOSTED_REJECTIONS := reset read forge borrow erase_live abandon double_close limit_zero limit_high
NATIVE_REJECTIONS := reuse phase forge_reader width wrong_variant wrong_tag reader blake3_reset blake3_state \
	sha224_wrap sha224_unwrap sha256_reset sha512_variant sha3_mode shake_rewind shake_suffix \
	native_aead_forge native_aead_reset native_aead_read native_aead_abandon native_aead_double_close \
	native_aead_limit_zero native_aead_limit_high native_aead_borrow \
	aes_gcm_forge aes_gcm_reset aes_gcm_read aes_gcm_abandon aes_gcm_double_close \
	aes_gcm_limit_zero aes_gcm_limit_high aes_gcm_borrow \
	x25519_forge x25519_read x25519_abandon x25519_double_close x25519_borrow \
	ed25519_forge ed25519_read ed25519_abandon ed25519_double_close ed25519_borrow \
	p256_ecdh_forge p256_ecdh_read p256_ecdh_abandon p256_ecdh_double_close p256_ecdh_borrow \
	p256_ecdsa_forge p256_ecdsa_read p256_ecdsa_abandon p256_ecdsa_double_close p256_ecdsa_borrow \
	p384_ecdh_forge p384_ecdh_read p384_ecdh_abandon p384_ecdh_double_close p384_ecdh_borrow \
	p384_ecdsa_forge p384_ecdsa_read p384_ecdsa_abandon p384_ecdsa_double_close p384_ecdsa_borrow \
	ml_kem768_forge ml_kem768_read ml_kem768_abandon ml_kem768_double_close ml_kem768_borrow \
	ml_dsa65_forge ml_dsa65_read ml_dsa65_abandon ml_dsa65_double_close ml_dsa65_borrow \
	hybrid_kem_forge hybrid_kem_read hybrid_kem_abandon hybrid_kem_double_close hybrid_kem_borrow \
	hpke_sender_forge hpke_recipient_forge hpke_sender_read hpke_sender_reset hpke_sender_abandon \
	hpke_sender_double_close hpke_sender_borrow hpke_role_confusion \
	secret_branch secret_hidden_release secret_mut_reclassify secret_index
AARCH64_DIT_REJECTIONS := dit_clear_imm0 dit_unrestored
REJECTIONS := $(HOSTED_REJECTIONS) $(NATIVE_REJECTIONS) $(AARCH64_DIT_REJECTIONS)
.PHONY: verify-rejections $(REJECTIONS)
verify-rejections: $(REJECTIONS)

build/reject-%/build.omg: format-check
	mkdir -p $(@D)
	cp tests/compile_fail/$*.omg $(@D)/main.omg
	cp tests/$(PLAN)/build.omg $@

# The checker exits 1 on a normal rejection. Fail even if a compiler
# crash or timeout happened to print the expected diagnostic first.
TARGET_FLAG =
REJECTION_CHECK = timeout 120 $(OMEGA) --check --verify $(TARGET_FLAG) $< </dev/null >build/reject-$@/diagnostic 2>&1
$(REJECTIONS): %: build/reject-%/build.omg
ifneq (,$(findstring n,$(firstword -$(MAKEFLAGS))))
	$(REJECTION_CHECK)
else
	$(info $(REJECTION_CHECK))
	$(shell $(REJECTION_CHECK))
	$(if $(filter 1,$(.SHELLSTATUS)),,$(error $@: expected compiler exit 1, got $(.SHELLSTATUS). See build/reject-$@/diagnostic))
endif
	grep -F "error: $(DIAGNOSTIC)" build/reject-$@/diagnostic
	grep -F "/build/reject-$@/main.omg:" build/reject-$@/diagnostic
$(HOSTED_REJECTIONS): PLAN = aead
$(NATIVE_REJECTIONS): PLAN = native
$(AARCH64_DIT_REJECTIONS): PLAN = aarch64_dit
$(AARCH64_DIT_REJECTIONS): TARGET_FLAG = --target linux_arm64
reset blake3_reset sha256_reset sha512_variant sha3_mode shake_rewind shake_suffix native_aead_reset aes_gcm_reset hpke_sender_reset: DIAGNOSTIC = this machine is not authorized to write this field
read blake3_state native_aead_read aes_gcm_read x25519_read ed25519_read p256_ecdh_read p256_ecdsa_read p384_ecdh_read p384_ecdsa_read ml_kem768_read ml_dsa65_read hybrid_kem_read hpke_sender_read: DIAGNOSTIC = this machine is not authorized to read this field
forge forge_reader sha224_wrap native_aead_forge aes_gcm_forge x25519_forge ed25519_forge p256_ecdh_forge p256_ecdsa_forge p384_ecdh_forge p384_ecdsa_forge ml_kem768_forge ml_dsa65_forge hybrid_kem_forge hpke_sender_forge hpke_recipient_forge: DIAGNOSTIC = only an authorized issuer in the data declaration's access plan may construct it
sha224_unwrap: DIAGNOSTIC = while checking storage in \`main\`: while checking DecomposeStructuralValue: only an authorized consumer in the carrier's access plan may decompose it
borrow erase_live native_aead_borrow aes_gcm_borrow x25519_borrow ed25519_borrow p256_ecdh_borrow p256_ecdsa_borrow p384_ecdh_borrow p384_ecdsa_borrow ml_kem768_borrow ml_dsa65_borrow hybrid_kem_borrow hpke_sender_borrow: DIAGNOSTIC = storage is observed outside its live exclusive reference
abandon native_aead_abandon aes_gcm_abandon x25519_abandon ed25519_abandon ml_kem768_abandon ml_dsa65_abandon hybrid_kem_abandon: DIAGNOSTIC = normal edge cannot implicitly dispose storage without an authorized disposition
hpke_sender_abandon p256_ecdh_abandon p256_ecdsa_abandon p384_ecdh_abandon p384_ecdsa_abandon: DIAGNOSTIC = a linear value is still held when this path leaves its storage, and nothing consumes it
limit_zero native_aead_limit_zero aes_gcm_limit_zero: DIAGNOSTIC = cannot prove requires contract for call start from main: 0 in RecordBudget
limit_high native_aead_limit_high aes_gcm_limit_high: DIAGNOSTIC = cannot prove requires contract for call start from main: |session|::MAX_RECORDS + 1 in RecordBudget
reuse reader double_close native_aead_double_close aes_gcm_double_close x25519_double_close ed25519_double_close ml_kem768_double_close ml_dsa65_double_close hybrid_kem_double_close hpke_sender_double_close: DIAGNOSTIC = unestablished storage: owned storage is used after its value was transferred or consumed
p256_ecdh_double_close p256_ecdsa_double_close p384_ecdh_double_close p384_ecdsa_double_close: DIAGNOSTIC = unestablished storage: while checking storage in \`main\`: while checking MoveStructuralValue: owned storage is used after its value was transferred or consumed
phase width: DIAGNOSTIC = cannot prove requires clause 1 of a data type
wrong_variant: DIAGNOSTIC = cannot prove ensures contract for exit from wrong_width
wrong_tag: DIAGNOSTIC = the parameter it is passed for expects the \`@Tag\` data type but got \`@Tag\`, and these are incompatible data types because their declarations differ
hpke_role_confusion: DIAGNOSTIC = the parameter it is passed for expects the \`@mutable RecipientContext\` data type but got \`@mutable SenderContext\`, and these are incompatible data types because their declarations differ
secret_branch: DIAGNOSTIC = cannot branch with \`match\` or \`transition\` on a classified scalar; use \`select\` or explicitly \`declassify\` first
secret_hidden_release: DIAGNOSTIC = machine \`main\` reaches \`none\` but its operation \`external instruction\` contributes
secret_mut_reclassify: DIAGNOSTIC = cannot cast a mutable public borrow to a mutable classified borrow; handback would expose secret writes as public
secret_index: DIAGNOSTIC = array or slice index cannot be a classified scalar
dit_clear_imm0: DIAGNOSTIC = assembly \`msr DIT, #0\` is forbidden; restore the saved state with \`msr DIT, Xt\`
dit_unrestored: DIAGNOSTIC = assembly exits with an unrestored DIT interval; restore with \`msr DIT, Xt\` before exiting

format-check:
	$(OMEGA) source format --check $(SOURCES)

# Always rebuild from the current source. Every suite has its own output
# directory so parallel invocations cannot run another suite's binary.
$(SUITES): format-check
	timeout 300 $(OMEGA) --check --verify tests/$@/build.omg </dev/null
	timeout 300 $(OMEGA) build --build-dir build/$@ tests/$@/build.omg </dev/null

interpreted: format-check
	timeout 120 $(OMEGA) run tests/native/build.omg </dev/null
	timeout 240 $(OMEGA) run tests/native_aead/build.omg </dev/null
	timeout 300 $(OMEGA) run tests/secret/build.omg </dev/null

verify-native: native native_aead curve25519 p256 p384 rsa pq hpke secret entropy fuzz long reference interpreted
	timeout 20 build/native/native_vectors </dev/null
	timeout 20 build/native_aead/native_aead </dev/null
	timeout 20 build/curve25519/curve25519 </dev/null
	timeout 20 build/p256/p256 </dev/null
	timeout 20 build/p384/p384 </dev/null
	timeout 20 build/rsa/rsa </dev/null
	timeout 20 build/pq/pq </dev/null
	timeout 20 build/hpke/hpke </dev/null
	timeout 20 build/secret/secret_vectors </dev/null
	timeout 20 build/entropy/entropy </dev/null
	timeout 30 build/fuzz/fuzz </dev/null
	timeout 20 build/reference/reference </dev/null
	timeout 20 build/long/million </dev/null

verify-openssl: digests authentication aead unavailable
	timeout 10 build/digests/vectors </dev/null
	timeout 10 build/authentication/authentication </dev/null
	timeout 10 build/aead/records </dev/null
	OPENSSL_CONF="$(CURDIR)/tests/no-digests.cnf" timeout 10 build/unavailable/unavailable </dev/null

verify-differential: differential
	timeout 20 build/differential/differential </dev/null

verify-faults: format-check
	mkdir -p build/fault-fixture/ffi
	cp tests/faults/*.omg openssl/digest.omg openssl/mac.omg openssl/stun.omg openssl/aead.omg openssl/session.omg build/fault-fixture/
	cp openssl/ffi/evp.omg openssl/ffi/authentication.omg openssl/ffi/cipher.omg build/fault-fixture/ffi/
	timeout 120 $(OMEGA) --check --verify build/fault-fixture/build.omg </dev/null
	timeout 120 $(OMEGA) build --build-dir build/faults build/fault-fixture/build.omg </dev/null
	timeout 10 build/faults/faults </dev/null

.PHONY: build-arm64 benchmark
build-arm64: format-check
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/native/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/native tests/native/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/native_aead/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/native_aead tests/native_aead/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/curve25519/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/curve25519 tests/curve25519/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/p256/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/p256 tests/p256/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/p384/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/p384 tests/p384/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/rsa/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/rsa tests/rsa/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/pq/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/pq tests/pq/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/hpke/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/hpke tests/hpke/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/secret/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/secret tests/secret/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/aarch64_dit/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/aarch64_dit tests/aarch64_dit/build.omg </dev/null
	timeout 300 $(OMEGA) --check --verify --target linux_arm64 tests/entropy/build.omg </dev/null
	timeout 300 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/entropy tests/entropy/build.omg </dev/null
	timeout 300 $(OMEGA) --check --verify --target linux_arm64 tests/fuzz/build.omg </dev/null
	timeout 300 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/fuzz tests/fuzz/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/reference/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/arm64/reference tests/reference/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/long/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/long tests/long/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 benchmarks/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/arm64/benchmarks benchmarks/build.omg </dev/null

benchmark: format-check
	timeout 120 $(OMEGA) --check --verify benchmarks/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --build-dir build/benchmarks benchmarks/build.omg </dev/null
	timeout 60 build/benchmarks/measure </dev/null >build/benchmarks/results.csv
	cat build/benchmarks/results.csv

.PHONY: verify-comparison build-comparator compare-benchmarks
verify-comparison: format-check
	mkdir -p build/comparison-source
	cp tests/comparison/*.omg native/mac/comparison.omg build/comparison-source/
	timeout 120 $(OMEGA) build --every-validator --build-dir build/comparison build/comparison-source/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/arm64/comparison build/comparison-source/build.omg </dev/null
	sha256sum build/comparison/comparison build/arm64/comparison/comparison >build/comparison-sha256.txt
	cmp tests/comparison/reviewed.sha256 build/comparison-sha256.txt
	timeout 10 build/comparison/comparison </dev/null
	cp build/comparison/omega-symbols.tsv build/comparison-x86-64.txt
	cp build/arm64/comparison/omega-symbols.tsv build/comparison-arm64.txt

build-comparator: format-check
	timeout 120 $(OMEGA) build --every-validator --build-dir build/compare benchmarks/compare/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/arm64/compare benchmarks/compare/build.omg </dev/null

CANDIDATE ?= build/benchmarks/results.csv
PAIRED_REPORT := build/compare/measurements.txt
compare-benchmarks: build-comparator
	test -n "$(BASELINE)"
	test -n "$(CANDIDATE)"
	test ! "$(BASELINE)" -ef "$(CANDIDATE)"
	test ! "$(BASELINE)" -ef "$(PAIRED_REPORT)"
	test ! "$(CANDIDATE)" -ef "$(PAIRED_REPORT)"
	paste -d'|' -- "$(BASELINE)" "$(CANDIDATE)" >"$(PAIRED_REPORT)"
	timeout 10 build/compare/compare <"$(PAIRED_REPORT)"

.PHONY: build-constant-time verify-constant-time
build-constant-time: format-check
	timeout 120 $(OMEGA) --check --verify tools/constant_time/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --build-dir build/constant_time tools/constant_time/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/arm64/constant_time tools/constant_time/build.omg </dev/null
	sha256sum build/constant_time/constant_time build/arm64/constant_time/constant_time >build/constant-time-sha256.txt

verify-constant-time: build-constant-time verify-comparison native native_aead curve25519 p256 p384 pq hpke secret build-arm64
	timeout 20 build/constant_time/constant_time </dev/null >build/constant-time-audit.txt
	cat build/constant-time-audit.txt

.PHONY: build-timing-check verify-timing-check
build-timing-check: format-check
	timeout 120 $(OMEGA) --check --verify tools/timing_check/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --build-dir build/timing_check tools/timing_check/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/arm64/timing_check tools/timing_check/build.omg </dev/null

verify-timing-check: build-timing-check
	timeout 120 build/timing_check/timing_check </dev/null

PURE_BINARIES := build/native/native_vectors build/native_aead/native_aead build/curve25519/curve25519 build/p256/p256 build/p384/p384 build/rsa/rsa build/pq/pq build/hpke/hpke build/secret/secret_vectors build/entropy/entropy build/fuzz/fuzz build/reference/reference build/long/million build/examples/native_mac/native_mac build/faults/faults build/comparison/comparison build/constant_time/constant_time build/timing_check/timing_check \
                 build/arm64/native/native_vectors build/arm64/native_aead/native_aead build/arm64/curve25519/curve25519 build/arm64/p256/p256 build/arm64/p384/p384 build/arm64/rsa/rsa build/arm64/pq/pq build/arm64/hpke/hpke build/arm64/secret/secret_vectors build/arm64/aarch64_dit/aarch64_dit build/arm64/entropy/entropy build/arm64/fuzz/fuzz build/arm64/reference/reference build/arm64/long/million build/arm64/comparison/comparison build/arm64/constant_time/constant_time build/arm64/timing_check/timing_check

# Compile representative consumers again with all stage validators enabled.
# Compare the resulting files to the ordinary binaries under test.
.PHONY: qualify
qualify: verify build-arm64 verify-comparison build-comparator verify-constant-time build-timing-check
	LC_ALL=C readelf -d $(PURE_BINARIES) >build/native-linkage.txt
	grep -Fxc 'There is no dynamic section in this file.' build/native-linkage.txt | grep -Fx '$(words $(PURE_BINARIES))'
	LC_ALL=C readelf -lW $(PURE_BINARIES) >build/native-segments.txt
	grep -Ec '^[[:space:]]*(INTERP|DYNAMIC)[[:space:]]' build/native-segments.txt | grep -Fx 0
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/native tests/native/build.omg </dev/null
	cmp build/native/native_vectors build/validated/native/native_vectors
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/native_aead tests/native_aead/build.omg </dev/null
	cmp build/native_aead/native_aead build/validated/native_aead/native_aead
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/curve25519 tests/curve25519/build.omg </dev/null
	cmp build/curve25519/curve25519 build/validated/curve25519/curve25519
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/p256 tests/p256/build.omg </dev/null
	cmp build/p256/p256 build/validated/p256/p256
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/p384 tests/p384/build.omg </dev/null
	cmp build/p384/p384 build/validated/p384/p384
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/rsa tests/rsa/build.omg </dev/null
	cmp build/rsa/rsa build/validated/rsa/rsa
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/pq tests/pq/build.omg </dev/null
	cmp build/pq/pq build/validated/pq/pq
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/hpke tests/hpke/build.omg </dev/null
	cmp build/hpke/hpke build/validated/hpke/hpke
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/secret tests/secret/build.omg </dev/null
	cmp build/secret/secret_vectors build/validated/secret/secret_vectors
	timeout 300 $(OMEGA) build --every-validator --build-dir build/validated/entropy tests/entropy/build.omg </dev/null
	cmp build/entropy/entropy build/validated/entropy/entropy
	timeout 300 $(OMEGA) build --every-validator --build-dir build/validated/fuzz tests/fuzz/build.omg </dev/null
	cmp build/fuzz/fuzz build/validated/fuzz/fuzz
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/reference tests/reference/build.omg </dev/null
	cmp build/reference/reference build/validated/reference/reference
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/aead tests/aead/build.omg </dev/null
	cmp build/aead/records build/validated/aead/records
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/differential tests/differential/build.omg </dev/null
	cmp build/differential/differential build/validated/differential/differential
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64 tests/native/build.omg </dev/null
	cmp build/arm64/native/native_vectors build/validated/arm64/native_vectors
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_aead tests/native_aead/build.omg </dev/null
	cmp build/arm64/native_aead/native_aead build/validated/arm64_aead/native_aead
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_curve25519 tests/curve25519/build.omg </dev/null
	cmp build/arm64/curve25519/curve25519 build/validated/arm64_curve25519/curve25519
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_p256 tests/p256/build.omg </dev/null
	cmp build/arm64/p256/p256 build/validated/arm64_p256/p256
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_p384 tests/p384/build.omg </dev/null
	cmp build/arm64/p384/p384 build/validated/arm64_p384/p384
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_rsa tests/rsa/build.omg </dev/null
	cmp build/arm64/rsa/rsa build/validated/arm64_rsa/rsa
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_pq tests/pq/build.omg </dev/null
	cmp build/arm64/pq/pq build/validated/arm64_pq/pq
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_hpke tests/hpke/build.omg </dev/null
	cmp build/arm64/hpke/hpke build/validated/arm64_hpke/hpke
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_secret tests/secret/build.omg </dev/null
	cmp build/arm64/secret/secret_vectors build/validated/arm64_secret/secret_vectors
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_aarch64_dit tests/aarch64_dit/build.omg </dev/null
	cmp build/arm64/aarch64_dit/aarch64_dit build/validated/arm64_aarch64_dit/aarch64_dit
	timeout 300 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_entropy tests/entropy/build.omg </dev/null
	cmp build/arm64/entropy/entropy build/validated/arm64_entropy/entropy
	timeout 300 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64_fuzz tests/fuzz/build.omg </dev/null
	cmp build/arm64/fuzz/fuzz build/validated/arm64_fuzz/fuzz
	# Keep timed batches separate from parallel compilation and tests.
	$(MAKE) benchmark
	# Exercise the comparator on a real report. Its self-tests include
	# regressions. Use compare-benchmarks with separate reports to time changes.
	paste -d'|' build/benchmarks/results.csv build/benchmarks/results.csv >build/compare/control.txt
	timeout 10 build/compare/compare <build/compare/control.txt
	sha256sum build/benchmarks/measure build/arm64/benchmarks/measure build/compare/compare build/arm64/compare/compare >build/benchmark-sha256.txt
	sha256sum build/native/native_vectors build/native_aead/native_aead build/curve25519/curve25519 build/p256/p256 build/p384/p384 build/rsa/rsa build/pq/pq build/hpke/hpke build/secret/secret_vectors build/entropy/entropy build/fuzz/fuzz build/reference/reference build/aead/records build/differential/differential build/arm64/native/native_vectors build/arm64/native_aead/native_aead build/arm64/curve25519/curve25519 build/arm64/p256/p256 build/arm64/p384/p384 build/arm64/rsa/rsa build/arm64/pq/pq build/arm64/hpke/hpke build/arm64/secret/secret_vectors build/arm64/aarch64_dit/aarch64_dit build/arm64/entropy/entropy build/arm64/fuzz/fuzz build/arm64/reference/reference build/arm64/long/million >build/consumer-sha256.txt
	cat build/consumer-sha256.txt
