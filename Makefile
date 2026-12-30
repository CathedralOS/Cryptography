OMEGA ?= omega
SOURCES := openssl/*.omg openssl/ffi/*.omg native/*.omg native/*/*.omg native/hash/sha2/*.omg examples/*/*.omg tests/*/*.omg benchmarks/*.omg
SUITES := digests authentication aead unavailable native long differential
EXAMPLES := native_mac hosted_records

.PHONY: verify format-check verify-native verify-openssl verify-differential verify-faults interpreted $(SUITES)
verify: verify-native verify-openssl verify-differential verify-faults verify-rejections verify-examples

.PHONY: verify-examples $(EXAMPLES)
verify-examples: $(EXAMPLES)
$(EXAMPLES): format-check
	timeout 120 $(OMEGA) --check --verify examples/$@/build.omg </dev/null
	timeout 120 $(OMEGA) build --build-dir build/examples/$@ examples/$@/build.omg </dev/null
	timeout 10 build/examples/$@/$@ </dev/null

# An unrelated rejection (including a parser or build failure) is not a pass.
# Use the ordinary consumer plans and require the pinned compiler diagnostic.
REJECTIONS := reset read forge reuse phase width wrong_variant
.PHONY: verify-rejections $(REJECTIONS)
verify-rejections: $(REJECTIONS)
$(REJECTIONS): format-check
	mkdir -p build/reject-$@
	cp tests/compile_fail/$@.omg build/reject-$@/main.omg
	cp tests/$(PLAN)/build.omg build/reject-$@/build.omg
	-timeout 120 $(OMEGA) --check --verify build/reject-$@/build.omg </dev/null >build/reject-$@/diagnostic 2>&1
	grep -F "error: $(DIAGNOSTIC)" build/reject-$@/diagnostic
	grep -F "/build/reject-$@/main.omg:" build/reject-$@/diagnostic
reset read forge: PLAN = aead
reuse phase width wrong_variant: PLAN = native
reset: DIAGNOSTIC = this machine is not authorized to write this field
read: DIAGNOSTIC = this machine is not authorized to read this field
forge: DIAGNOSTIC = only an authorized issuer in the data declaration's access plan may construct it
reuse: DIAGNOSTIC = unestablished storage: owned storage is used after its value was transferred or consumed
phase width: DIAGNOSTIC = cannot prove requires clause 1 of a data type
wrong_variant: DIAGNOSTIC = cannot prove ensures contract for exit from wrong_width

format-check:
	$(OMEGA) source format --check $(SOURCES)

# Always rebuild from the current source. Every suite has its own output
# directory so parallel invocations cannot run another suite's binary.
$(SUITES): format-check
	timeout 120 $(OMEGA) --check --verify tests/$@/build.omg </dev/null
	timeout 120 $(OMEGA) build --build-dir build/$@ tests/$@/build.omg </dev/null

interpreted: format-check
	timeout 120 $(OMEGA) run tests/native/build.omg </dev/null

verify-native: native long interpreted
	timeout 20 build/native/native_vectors </dev/null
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
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 tests/long/build.omg </dev/null
	timeout 120 $(OMEGA) build --target linux_arm64 --build-dir build/arm64/long tests/long/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify --target linux_arm64 benchmarks/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/arm64/benchmarks benchmarks/build.omg </dev/null

benchmark: format-check
	timeout 120 $(OMEGA) --check --verify benchmarks/build.omg </dev/null
	timeout 120 $(OMEGA) build --every-validator --build-dir build/benchmarks benchmarks/build.omg </dev/null
	timeout 60 build/benchmarks/measure </dev/null >build/benchmarks/results.csv
	cat build/benchmarks/results.csv

# Compile representative consumers again with all stage validators enabled.
# Compare the resulting files to the ordinary binaries under test.
.PHONY: qualify
qualify: verify build-arm64
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/native tests/native/build.omg </dev/null
	cmp build/native/native_vectors build/validated/native/native_vectors
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/aead tests/aead/build.omg </dev/null
	cmp build/aead/records build/validated/aead/records
	timeout 120 $(OMEGA) build --every-validator --build-dir build/validated/differential tests/differential/build.omg </dev/null
	cmp build/differential/differential build/validated/differential/differential
	timeout 120 $(OMEGA) build --every-validator --target linux_arm64 --build-dir build/validated/arm64 tests/native/build.omg </dev/null
	cmp build/arm64/native/native_vectors build/validated/arm64/native_vectors
	# Keep timed batches separate from parallel compilation and tests.
	$(MAKE) benchmark
	sha256sum build/benchmarks/measure build/arm64/benchmarks/measure >build/benchmark-sha256.txt
	sha256sum build/native/native_vectors build/aead/records build/differential/differential build/arm64/native/native_vectors build/arm64/long/million >build/consumer-sha256.txt
	cat build/consumer-sha256.txt
