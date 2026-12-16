# redditq: compile and test.
#
#   make compile   byte-compile every file; a warning is an error
#   make test      run all the tests
#   make check     both
#
# The Devvit app in devvit/ has its own build: cd devvit && npm test.

EMACS ?= emacs
NEWER := --eval '(setq load-prefer-newer t)'
LOAD := -L .
SRC := $(wildcard redditq*.el)
TESTS := $(sort $(wildcard test/*-test.el))

.PHONY: check compile test clean

check: compile test

compile: clean
	$(EMACS) -Q --batch $(LOAD) \
	  --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile $(SRC)
	rm -f *.elc

test:
	$(EMACS) -Q --batch $(NEWER) $(LOAD) -L test \
	  $(foreach t,$(TESTS),--eval "(require '$(basename $(notdir $(t))))") \
	  -f ert-run-tests-batch-and-exit

clean:
	rm -f *.elc test/*.elc
