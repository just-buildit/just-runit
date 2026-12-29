# shellcheck disable=SC2154  # BATS_TEST_TMPDIR, PROJECT_ROOT set by common-setup
load 'test_helper/common-setup'
_common_setup

# undefined-functions-check -- every `_function` the shell calls is defined
# (#84). Tagged `lint`, like the other gates that need python3: `make lint`
# runs these through test-lint-gates.

# bats file_tags=lint

@test 'undefined-functions-check passes on this repo, having read its shell' {
	run make -s -C "${PROJECT_ROOT}" undefined-functions-check
	assert_success
	[[ ${output} =~ undefined-functions:\ ([0-9]+)\ calls ]] ||
		fail "no count in: ${output}"
	((BASH_REMATCH[1] >= 500)) || fail "read only ${BASH_REMATCH[1]} call(s)"
}

@test 'undefined-functions-check names the call from #84' {
	local f="${BATS_TEST_TMPDIR}/a.sh"
	printf '_there() { :; }\nif _there; then\n\t:\nfi\nif _on_native_windows; then\n\t:\nfi\n' >"${f}"
	run make -s -C "${PROJECT_ROOT}" undefined-functions-check \
		UNDEFINED_FUNCTIONS_FILES="${f}"
	assert_failure
	assert_output --partial "${f}:5: _on_native_windows is defined nowhere"
	refute_output --partial "_there"
}

@test 'undefined-functions-check fails when it read nothing' {
	run make -s -C "${PROJECT_ROOT}" undefined-functions-check \
		UNDEFINED_FUNCTIONS_FILES=/dev/null
	assert_failure
}
