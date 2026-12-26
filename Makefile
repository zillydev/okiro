export PATH := $(HOME)/.blood/bin:$(PATH)
BLOOD ?= $(or $(shell command -v blood 2>/dev/null),$(HOME)/.blood/bin/blood)
export BAR_NAME := okiro-test-nonexistent
export OKIRO_DRY_PMSET := 1
export OKIRO_NO_SOUND := 1

.PHONY: lint test build proofs clean

lint:
	$(BLOOD) check
	$(BLOOD) lint src/*.blood
	@set -e; for file in scripts/*.sh scripts/proofs/*.sh; do sh -n "$$file"; done
	@if command -v shellcheck >/dev/null; then shellcheck -s sh scripts/*.sh scripts/proofs/*.sh; fi
	clang -Wall -Wextra -Werror -fsyntax-only native/*.c tests/*.c
	plutil -lint launchd/*.plist.in

define run_tests
	@set -eu; mkdir -p .blood; tmp=$$(mktemp -d .blood/tests.XXXXXX); \
	trap 'rm -rf "$$tmp"' EXIT; trap 'exit 1' HUP INT TERM; \
	OKIRO_CONFIG="$$PWD/$$tmp/config.json" OKIRO_LID_FILE="$$PWD/$$tmp/lid" OKIRO_STATUS_FILE="$$PWD/$$tmp/status" OKIRO_SOUND_LOG="$$PWD/$$tmp/sound.log" OKIRO_SOCKET="$$tmp/s" $(BLOOD) test $(1)
endef

test: lint
	$(call run_tests,)

build:
	@mkdir -p bin
	$(BLOOD) build --release -o bin/okiro

proofs: build
	$(call run_tests,-k proof)
	@set -e; for file in scripts/proofs/*.sh; do "$$file"; done

clean:
	rm -rf bin .blood
	rm -f ./okiro
