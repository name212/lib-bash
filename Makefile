include $(CURDIR)/makefile-agents/include.mk.full.inc
include $(CURDIR)/*.mk

export HELP_LIBRARIES_FIRST = true

##@ lib-bash. Build

build: export DEST_FILE = $(LIB_BASH_LIB_FILE)
build: export BUILD_AS_LIB = true
build:  ## Build libraries lib.sh, lib-bash.sh and lib-shebang.sh 
	@./hack/build.sh

##@ lib-bash. Self tests

tests/run: export LIB_FILE = $(LIB_BASH_LIB_FILE)
tests/run: export INCLUDE_DIR = src/include
tests/run: lib-bash/build/lib lib-bash/tests/run ## Run lib-bash unit tests
	@##~ RUN_ONLY=FILENAME - Run only one test file. Optional.

tests/keep-files/run: export KEEP_TEST_SCRIPTS = true
tests/keep-files/run: tests/run ## Run lib-bash unit tests with keeping temp test files

.PHONY: tests/run tests/keep-files/run repo/upgrade/common
