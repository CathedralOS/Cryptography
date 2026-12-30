OMEGA ?= omega
SOURCES := openssl/*.omg openssl/ffi/*.omg native/*.omg native/*/*.omg tests/*/*.omg
SUITES := digests authentication unavailable native long differential

.PHONY: verify format-check verify-native verify-openssl verify-differential interpreted $(SUITES)
verify: verify-native verify-openssl verify-differential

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

verify-openssl: digests authentication unavailable
	timeout 10 build/digests/vectors </dev/null
	timeout 10 build/authentication/authentication </dev/null
	OPENSSL_CONF="$(CURDIR)/tests/no-digests.cnf" timeout 10 build/unavailable/unavailable </dev/null

verify-differential: differential
	timeout 20 build/differential/differential </dev/null
