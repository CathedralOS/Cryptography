OMEGA ?= omega
.PHONY: verify
verify:
	$(OMEGA) source format --check openssl/*.omg tests/*/*.omg
	timeout 120 $(OMEGA) --check --verify tests/digests/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify tests/authentication/build.omg </dev/null
	timeout 120 $(OMEGA) --check --verify tests/unavailable/build.omg </dev/null
	timeout 120 $(OMEGA) build --build-dir build/digests tests/digests/build.omg </dev/null
	timeout 120 $(OMEGA) build --build-dir build/authentication tests/authentication/build.omg </dev/null
	timeout 120 $(OMEGA) build --build-dir build/unavailable tests/unavailable/build.omg </dev/null
	timeout 10 build/digests/vectors </dev/null
	timeout 10 build/authentication/authentication </dev/null
	OPENSSL_CONF="$(CURDIR)/tests/no-digests.cnf" timeout 10 build/unavailable/unavailable </dev/null
