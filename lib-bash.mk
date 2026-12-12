ifndef SET_LIB_BASH_MAIN_FILE
  SET_LIB_BASH_MAIN_FILE = $(CURDIR)/main.sh
endif

LIB_BASH_MAIN_FILE = $(abspath $(SET_LIB_BASH_MAIN_FILE))

ifndef SET_LIB_BASH_LIB_FILE
  SET_LIB_BASH_LIB_FILE = $(CURDIR)/lib.sh
endif

LIB_BASH_LIB_FILE = $(abspath $(SET_LIB_BASH_LIB_FILE))

LIB_BASH_REMOTE_TMP_SYNC = /tmp/main.sh
LIB_BASH_REMOTE_DEST_SYNC_DIR = /root/sync
LIB_BASH_REMOTE_DEST_SYNC = $(LIB_BASH_REMOTE_DEST_SYNC_DIR)/main.sh
LIB_BASH_REMOTE_TMP_CONF = /tmp/sync-conf.env
LIB_BASH_REMOTE_DEST_CONF = $(LIB_BASH_REMOTE_DEST_SYNC_DIR)/conf.env

LIB_BASH_ROOT_DIR= $(_INC_MK_LIB_BASH_ROOT_DIR)

##@ lib-bash. Build

lib-bash/build/main: export DEST_FILE = $(LIB_BASH_MAIN_FILE)
lib-bash/build/main: ## Build main file
	@parent_dir="$${PARENT_BUILD_ROOT_DIR:-}"; \
	if [ -z "$$parent_dir" ] && [[ "$(_INC_MK_LIB_BASH_ROOT_DIR)" != "$(CURDIR)" ]]; then \
		parent_dir="$(_INC_MK_LIB_BASH_ROOT_DIR)"; \
	fi; \
	PARENT_BUILD_ROOT_DIR="$$parent_dir" "$(_INC_MK_LIB_BASH_ROOT_DIR)/hack/build.sh"

lib-bash/build/lib: export DEST_FILE = $(LIB_BASH_LIB_FILE)
lib-bash/build/lib: export BUILD_AS_LIB = true
lib-bash/build/lib: ## Build libraries lib.sh, lib-bash.sh and lib-shebang.sh
	@parent_dir="$${PARENT_BUILD_ROOT_DIR:-}"; \
	if [ -z "$$parent_dir" ] && [[ "$(_INC_MK_LIB_BASH_ROOT_DIR)" != "$(CURDIR)" ]]; then \
		parent_dir="$(_INC_MK_LIB_BASH_ROOT_DIR)"; \
	fi; \
	PARENT_BUILD_ROOT_DIR="$$parent_dir" "$(_INC_MK_LIB_BASH_ROOT_DIR)/hack/build.sh"

lib-bash/build/all: lib-bash/build/main lib-bash/build/lib ## Build main and libraries

##@ lib-bash. Submodule

lib-bash/upgrade/module: ## Upgrade lib-bash submodule in your repo
	@##~ CHECKOUT_TO=GIT_REF_OR_TAG - if passed checkout to passed ref, otherwise to latest tag
	@${INCLUDE_MAKEFILE_GIT_MODULE} \
	update_submodule_to_latest "$(_INC_MK_LIB_BASH_ROOT_DIR)" "lib-bash" "$${CHECKOUT_TO:-}"

##@ lib-bash. Deploy main and/or config to host

define INCLUDE_LIB_BASH_PORT_ARG
function port_arg_scp() { \
	local res="22"; \
	if [ -n "$$PORT" ]; then \
		res="$$PORT"; \
	fi; \
	echo -n "-P $$res"; \
}; \
function connect_args_ssh() { \
	local res="22"; \
	if [ -n "$$PORT" ]; then \
		res="$$PORT"; \
	fi; \
	echo -n "$$HOST -p $$res"; \
};
endef

define INCLUDE_LIB_BASH_DONE_MSG
${INCLUDE_ECHO} \
${INCLUDE_LIB_BASH_PORT_ARG} \
function done_msg_deploy() { \
	local script="$$1"; \
	local conf="$${2:-}"; \
	local connect_args="$$(connect_args_ssh)"; \
	local header_msg="Sync"; \
	local tail_msg="  --log-add-unix-seconds-to-file-path"; \
	if [ -n "$$conf" ]; then \
		header_msg="$$header_msg and config"; \
		local new_line=$$'\n'; \
		tail_msg="  --log-add-unix-seconds-to-file-path \\$${new_line}  --config '$$conf'"; \
	fi; \
	header_msg="$$header_msg copied to remote"; \
	echo_info "$$header_msg"; \
	echo_info "Connect to host:"; \
	echo "ssh -o ServerAliveInterval=5 -o ServerAliveCountMax=5 $${connect_args}"; \
	echo_info "Run it with sudo or root as:"; \
	echo "sudo $$script \\"; \
	echo "  --screen-enable-run-via-screen \\"; \
	echo "  --screen-records-dir /root/screen-sync \\"; \
	echo "  --log-file /root/host-sync.log \\"; \
	echo "$$tail_msg"; \
};
endef

_lib-bash/check/install/stty:
	@$(MAKE) check/installed/bin BIN_NAME=stty

_lib-bash/check/install/ssh:
	@$(MAKE) check/installed/bin BIN_NAME=ssh
	@$(MAKE) check/installed/bin BIN_NAME=scp

__lib-bash/check/host-passed:
	@${INCLUDE_ECHO} \
	if [ -z "$$HOST" ]; then \
		exit_with_err "host 'user@ip' not passed via HOST param"; \
	fi

lib-bash/deploy/sync/to-tmp: __lib-bash/check/host-passed _lib-bash/check/install/ssh ## Deploy main to remote host to /tmp dir
	@##~ HOST=USER@IP - Remote host to deploy. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@${INCLUDE_LIB_BASH_PORT_ARG} \
	port_arg="$$(port_arg_scp)"; \
	scp $${port_arg} "$(LIB_BASH_MAIN_FILE)" "$$HOST:$(LIB_BASH_REMOTE_TMP_SYNC)"

lib-bash/deploy/conf/to-tmp: __lib-bash/check/host-passed _lib-bash/check/install/ssh ## Deploy config to remote host to /tmp dir
	@##~ HOST=USER@IP - Remote host to deploy. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@##~ CONF=PATH    - Conf path. Optional
	@${INCLUDE_ECHO} \
	${INCLUDE_LIB_BASH_PORT_ARG} \
	port_arg="$$(port_arg_scp)"; \
	if [ -n "$$CONF" ]; then \
		if [ ! -f "$$CONF" ]; then \
			exit_with_err "Config file '$$CONF' is not file or not found"; \
		fi; \
		echo_info "Conf passed. Copy to $(LIB_BASH_REMOTE_TMP_CONF)"; \
		scp $${port_arg} "$$CONF" "$$HOST:$(LIB_BASH_REMOTE_TMP_CONF)"; \
	fi

lib-bash/deploy/cleanup/tmp: __lib-bash/check/host-passed _lib-bash/check/install/ssh ## Remove main and conf from /tmp on remote host
	@##~ HOST=USER@IP - Remote host to deploy. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@${INCLUDE_LIB_BASH_PORT_ARG} \
	connect_args="$$(connect_args_ssh)"; \
	if [ -n "$$HOST" ]; then \
		ssh $$connect_args "rm -f $(LIB_BASH_REMOTE_TMP_CONF) $(LIB_BASH_REMOTE_TMP_SYNC)"; \
	fi

__lib-bash/deploy/with-sudo-password: __lib-bash/check/host-passed _lib-bash/check/install/ssh _lib-bash/check/install/stty lib-bash/deploy/sync/to-tmp lib-bash/deploy/conf/to-tmp
	@${INCLUDE_LIB_BASH_DONE_MSG} \
	set -e; \
	connect_args="$$(connect_args_ssh)"; \
	stty -echo; \
	read -p "Sudo Password: " PASSD; \
	stty echo; \
	echo ""; \
	ssh $$connect_args "echo $$PASSD | sudo -S mkdir -p $(LIB_BASH_REMOTE_DEST_SYNC_DIR)"; \
	ssh $$connect_args "echo $$PASSD | sudo -S mv $(LIB_BASH_REMOTE_TMP_SYNC) $(LIB_BASH_REMOTE_DEST_SYNC)"; \
	dest_conf=""; \
	if [ -n "$$CONF" ]; then \
		dest_conf="$(LIB_BASH_REMOTE_DEST_CONF)"; \
		ssh $$connect_args "echo $$PASSD | sudo -S mv $(LIB_BASH_REMOTE_TMP_CONF) $(LIB_BASH_REMOTE_DEST_CONF)"; \
	fi; \
	done_msg_deploy "$(LIB_BASH_REMOTE_DEST_SYNC)" "$$dest_conf"

__lib-bash/deploy/no-sudo-password: __lib-bash/check/host-passed _lib-bash/check/install/ssh lib-bash/deploy/sync/to-tmp lib-bash/deploy/conf/to-tmp
	@${INCLUDE_LIB_BASH_DONE_MSG} \
	set -e; \
	connect_args="$$(connect_args_ssh)"; \
	dest_conf=""; \
	ssh $$connect_args "sudo mkdir -p $(LIB_BASH_REMOTE_DEST_SYNC_DIR)"; \
	ssh $$connect_args "sudo mv $(LIB_BASH_REMOTE_TMP_SYNC) $(LIB_BASH_REMOTE_DEST_SYNC)"; \
	if [ -n "$$CONF" ]; then \
		dest_conf="$(LIB_BASH_REMOTE_DEST_CONF)"; \
		ssh $$connect_args "sudo mv $(LIB_BASH_REMOTE_TMP_CONF) $(LIB_BASH_REMOTE_DEST_CONF)"; \
	fi; \
	done_msg_deploy "$(LIB_BASH_REMOTE_DEST_SYNC)" "$$dest_conf"

lib-bash/deploy/with-sudo-password: ## Deploy using sudo password (read from stdin) to /root/sync and cleanup /tmp
	@##~ HOST=USER@IP - Remote host to deploy. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@##~ CONF=PATH    - Conf path. Optional
	@$(call RUN_WITH_CLEANUP,__lib-bash/deploy/with-sudo-password,lib-bash/deploy/cleanup/tmp)

lib-bash/deploy/no-sudo-password: ## Deploy using passwordless sudo to /root/sync and cleanup /tmp
	@##~ HOST=USER@IP - Remote host to deploy. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@##~ CONF=PATH    - Conf path. Optional
	@$(call RUN_WITH_CLEANUP,__lib-bash/deploy/no-sudo-password,lib-bash/deploy/cleanup/tmp)

lib-bash/deploy/debug/no-sudo-password: lib-bash/build lib-bash/deploy/no-sudo-password ## Build and deploy using passwordless sudo
	@##~ HOST=USER@IP - Remote host to deploy. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@##~ CONF=PATH    - Conf path. Optional

lib-bash/deploy/debug/with-sudo-password: lib-bash/build lib-bash/deploy/with-sudo-password ## Build and deploy using sudo password
	@##~ HOST=USER@IP - Remote host to deploy. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@##~ CONF=PATH    - Conf path. Optional

lib-bash/deploy/cleanup/with-sudo-password: __lib-bash/check/host-passed _lib-bash/check/install/ssh lib-bash/deploy/cleanup/tmp ## Remove main and config from /root/sync and /tmp using sudo password
	@##~ HOST=USER@IP - Remote host to cleanup. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@${INCLUDE_LIB_BASH_PORT_ARG} \
	connect_args="$$(connect_args_ssh)"; \
	stty -echo; \
	read -p "Sudo Password: " PASSD; \
	stty echo; \
	echo ""; \
	ssh $$connect_args "echo $$PASSD | sudo -S sh -c 'rm -f $(LIB_BASH_REMOTE_DEST_SYNC); rm -f $(LIB_BASH_REMOTE_DEST_CONF); rmdir $(LIB_BASH_REMOTE_DEST_SYNC_DIR) || true'"

lib-bash/deploy/cleanup/no-sudo-password: __lib-bash/check/host-passed _lib-bash/check/install/ssh lib-bash/deploy/cleanup/tmp ## Remove main and config from /root/sync and /tmp using passwordless sudo
	@##~ HOST=USER@IP - Remote host to cleanup. Required
	@##~ PORT=PORT    - Port for connect. Optional, Default: 22.
	@${INCLUDE_LIB_BASH_PORT_ARG} \
	connect_args="$$(connect_args_ssh)"; \
	ssh $$connect_args "sudo sh -c 'rm -f $(LIB_BASH_REMOTE_DEST_SYNC); rm -f $(LIB_BASH_REMOTE_DEST_CONF); rmdir $(LIB_BASH_REMOTE_DEST_SYNC_DIR) || true'"

.PHONY: lib-bash/build/main lib-bash/build/lib lib-bash/build/all lib-bash/upgrade/module \
	_lib-bash/check/install/stty _lib-bash/check/install/ssh __lib-bash/check/host-passed \
	lib-bash/deploy/sync/to-tmp lib-bash/deploy/conf/to-tmp lib-bash/deploy/cleanup/tmp \
	__lib-bash/deploy/with-sudo-password __lib-bash/deploy/no-sudo-password \
	lib-bash/deploy/with-sudo-password lib-bash/deploy/no-sudo-password \
	lib-bash/deploy/debug/no-sudo-password lib-bash/deploy/debug/with-sudo-password \
	lib-bash/deploy/cleanup/with-sudo-password lib-bash/deploy/cleanup/no-sudo-password
