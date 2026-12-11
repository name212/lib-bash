_INC_MK_LIB_BASH_ROOT_DIR_SLASH := $(dir $(realpath $(lastword $(MAKEFILE_LIST))))
_INC_MK_LIB_BASH_ROOT_DIR := $(_INC_MK_LIB_BASH_ROOT_DIR_SLASH:/=)

include $(_INC_MK_LIB_BASH_ROOT_DIR)/makefile-agents/makefile-common/include.mk.inc
include $(_INC_MK_LIB_BASH_ROOT_DIR)/run-tests.mk
include $(_INC_MK_LIB_BASH_ROOT_DIR)/lib-bash.mk
