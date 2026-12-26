export PATH := $(HOME)/.blood/bin:$(PATH)
export OKIRO_STATE_DIR := $(CURDIR)/.blood/state
export OKIRO_SOCKET := $(CURDIR)/.blood/okiro.sock
export BAR_NAME := okiro-test

.PHONY: lint test build proofs

lint:
	blood check
	blood lint src/*.blood

test: lint
	blood test

build:
	blood build -o okiro

proofs:
	blood test -k "proof"
