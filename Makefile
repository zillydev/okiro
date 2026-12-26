export PATH := $(HOME)/.blood/bin:$(PATH)
export OKIRO_STATE_DIR := $(CURDIR)/.blood/state
export OKIRO_SOCKET := $(CURDIR)/.blood/okiro.sock
export BAR_NAME := okiro-test-nonexistent
export OKIRO_DRY_PMSET := 1
export OKIRO_NO_SOUND := 1

.PHONY: lint test build proofs

lint:
	blood check
	blood lint src/*.blood
	sh -n scripts/install-pmset-helper.sh
	clang -Wall -Wextra -Werror -fsyntax-only native/sketchybar_mach.c

test: lint
	blood test

build:
	blood build -o okiro

proofs:
	blood test -k "proof"
