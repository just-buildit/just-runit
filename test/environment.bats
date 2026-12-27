load 'test_helper/common-setup'
source 'src/just_runit/environment.sh'
_common_setup

@test 'set-bashrc help' {
	run set-bashrc -h
	# shellcheck disable=SC2154
	assert_output --regexp "${HELP_REGEX}"
}

@test 'set-bashrc unknown option -k' {
	run set-bashrc -k
	assert_output --regexp "$(
		echo "Invalid option: -k"
		# shellcheck disable=SC2154
		echo "${HELP_REGEX}"
	)"
}

@test 'set-bashrc no input' {
	printf 'above\n\nbelow\n' >"${HOME}/.bashrc"
	run set-bashrc
	# shellcheck disable=SC2154
	assert_failure 1
	assert_output --partial "Not enough arguments"
	assert_output --regexp "${HELP_REGEX}"
	assert_equal "$(cat "${HOME}/.bashrc")" $'above\n\nbelow'
}

@test 'set-bashrc entry' {
	run set-bashrc 'MY_NEW_LINE'
	run bash -c "awk '/^MY_NEW_LINE$/' ~/.bashrc | grep ."
	assert_success
}

@test 'set-bashrc key-value' {
	run set-bashrc 'MY_KEY' 'MY_VALUE'
	run bash -c "awk '/^export MY_KEY=MY_VALUE$/' ~/.bashrc | grep ."
	assert_success
}

@test 'unset-bashrc -h' {
	run unset-bashrc -h
	# shellcheck disable=SC2154
	assert_output --regexp "${HELP_REGEX}"
}

@test 'unset-bashrc unknown option -k' {
	run unset-bashrc -k
	assert_output --regexp "$(
		echo "Invalid option: -k"
		# shellcheck disable=SC2154
		echo "${HELP_REGEX}"
	)"
}

@test 'unset-bashrc no input' {
	printf 'above\n\nbelow\n' >"${HOME}/.bashrc"
	run unset-bashrc
	# shellcheck disable=SC2154
	assert_failure 1
	assert_output --partial "Not enough arguments"
	assert_output --regexp "${HELP_REGEX}"
	assert_equal "$(cat "${HOME}/.bashrc")" $'above\n\nbelow'
}

@test 'unset-bashrc entry' {
	printf '%s\n' above MY_NEW_LINE below >"${HOME}/.bashrc"
	unset-bashrc 'MY_NEW_LINE'
	assert_equal "$(cat "${HOME}/.bashrc")" $'above\nbelow'
}

@test 'unset-bashrc key-value' {
	printf '%s\n' above 'export MY_KEY=MY_VALUE' below >"${HOME}/.bashrc"
	unset-bashrc 'MY_KEY' 'MY_VALUE'
	assert_equal "$(cat "${HOME}/.bashrc")" $'above\nbelow'
}

@test 'unset-bashrc takes out the last line, and keeps a symlink a symlink' {
	echo ONLY >"${HOME}/real"
	ln -s real "${HOME}/.bashrc"
	unset-bashrc ONLY
	assert [ ! -s "${HOME}/real" ]
	printf 'a\n\nb.c\nbxc\n\n' >"${HOME}/real"
	unset-bashrc 'b.c'
	assert_equal "$(cat "${HOME}/real" && echo .)" $'a\n\nbxc\n\n.'
	[[ $(uname -s) == M* ]] || assert [ -L "${HOME}/.bashrc" ]
}

@test 'each test has its own home, config, data and state directories' {
	local d
	# shellcheck disable=SC2154
	for d in "${HOME}" "${XDG_CONFIG_HOME}" "${XDG_DATA_HOME}" "${XDG_STATE_HOME}"; do
		[[ ${d} == "${BATS_TEST_TMPDIR}"/* ]] || fail "${d} is not this test's own"
	done
}
