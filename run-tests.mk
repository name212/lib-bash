##@ lib-bash. Run tests

lib-bash/tests/run: ## Run tests for lib or child projects
	@##~ LIB_FILE=PATH           - Path to file (lib) for prepend to result
	@##~                           tests script.
	@##~                           Required.
	@##~ INCLUDE_DIR=PATH        - Path to collect tests files
	@##~                           Test files should have suffix .test.sh
	@##~                           Required.
	@##~ KEEP_TEST_SCRIPTS=true  - If passed, will not remove result test files
	@##~                           and print test_file -> temp_result_test_file
	@##~                           after run.
	@##~                           Default: not passed
	@##~ RUN_ONLY=FILENAME       - if passed run only one test for one passed file
	@##~                           File name should base name with extension, like:
	@##~                           02_base_type_02_str_08_password.test.sh
	@##~                           Default: not passed
	@${INCLUDE_ECHO} \
	if [ -z "$$LIB_FILE" ]; then \
		exit_with_err "LIB_FILE for prepend to result temp test not passed"; \
	fi; \
	lb="$$LIB_FILE"; \
	if [ ! -s "$$lb" ]; then \
		exit_with_err "Lib file '$$lb' file not found or empty"; \
	fi; \
	if [ -z "$$INCLUDE_DIR" ]; then \
		exit_with_err "INCLUDE_DIR for collect tests files not passed"; \
	fi; \
	if [ ! -d "$$INCLUDE_DIR" ]; then \
		exit_with_err "INCLUDE_DIR '$$INCLUDE_DIR' is not dir"; \
	fi; \
	inc_dir="$$INCLUDE_DIR"; \
	echo_info "--- Run tests ---"; \
	if [ -n "$$RUN_ONLY" ]; then \
		echo_warn "Will run only '$$RUN_ONLY' test!"; \
		if [ ! -s "$${inc_dir}/$${RUN_ONLY}" ]; then \
			exit_with_err "Not found test file for '$$RUN_ONLY'"; \
		fi; \
	fi; \
	failed_tests=(); \
	declare -A files_to_remove=(); \
	for fl in $$(find "$$inc_dir" -name "*.test.sh" -type f | sort -V); do \
		bs=""; \
		if ! bs="$$(basename "$$fl")"; then \
			exit_with_err "Cannot get base name for '$$fl'"; \
		fi; \
		if [[ "$$RUN_ONLY" != "" && "$$RUN_ONLY" != "$$bs" ]]; then \
			continue; \
		fi; \
		echo_info "Run test '$$fl'"; \
		tmp_run_fl=""; \
		if ! tmp_run_fl="$$(mktemp -t "lib-bash-test.XXXXXXXX")"; then \
			exit_with_err "Cannot create temp file for run '$$fl'"; \
		fi; \
		files_to_remove["$$fl"]="$$tmp_run_fl"; \
		if ! chmod 700 "$$tmp_run_fl"; then \
			exit_with_err "Cannot chmod 700 '$$tmp_run_fl'"; \
		fi; \
		if ! cat "$$lb" > "$$tmp_run_fl"; then \
			exit_with_err "Cannot write lib file '$$lb' to temp file $$tmp_run_fl"; \
		fi; \
		echo "" >> "$$tmp_run_fl"; \
		echo "# Tests for '$$fl'" >> "$$tmp_run_fl"; \
		echo "" >> "$$tmp_run_fl"; \
		if ! cat "$$fl" >> "$$tmp_run_fl"; then \
			exit_with_err "Cannot write test file '$$fl' to temp file $$tmp_run_fl"; \
		fi; \
		if ! bash "$$tmp_run_fl"; then \
			echo_error "FAILED '$$fl'"; \
			failed_tests+=("$$fl"); \
		fi; \
		if [ -z "$${KEEP_TEST_SCRIPTS:-}" ]; then \
			rm -f "$$tmp_run_fl" || true; \
		fi; \
	done; \
	if [ -z "$${KEEP_TEST_SCRIPTS:-}" ]; then \
		echo_info "Remove temp test script files:"; \
		for d_tmp_name in "$${!files_to_remove[@]}"; do \
			d_tmp="$${files_to_remove[$$d_tmp_name]}"; \
			rm -fv "$$d_tmp"; \
		done; \
	else \
		echo_warn "Temp test script files was skipped (KEEP_TEST_SCRIPTS passed):"; \
		for d_tmp_name in "$${!files_to_remove[@]}"; do \
			d_tmp="$${files_to_remove[$$d_tmp_name]}"; \
			echo_warn "  $$d_tmp_name -> $$d_tmp"; \
		done; \
	fi; \
	if [[ "$${#failed_tests[@]}" == "0" ]]; then \
		echo_info "All tests passed!"; \
		exit 0; \
	fi; \
	echo_error "Tests FAILED:"; \
	for ftst in "$${failed_tests[@]}"; do \
		echo_error "  $$ftst"; \
	done; \
	exit 1

lib-bash/tests/keep-files/run: export KEEP_TEST_SCRIPTS = true
lib-bash/tests/keep-files/run: lib-bash/tests/run ## Run tests with keeping generated temp test files
	@##~ LIB_FILE=PATH           - Path to file (lib) for prepend to result tests script. Required.
	@##~ INCLUDE_DIR=PATH        - Path to collect tests files. Required.
	@##~ RUN_ONLY=FILENAME       - If passed run only one test for one passed file. Optional.

.PHONY: lib-bash/tests/run lib-bash/tests/keep-files/run
