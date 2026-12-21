#!/usr/bin/env bats
# bats file_tags=lint
# `just-runit secret` is the one documented form, on every platform. The
# bash `jrx` (and the deprecated `jbx`) is a symlink that takes no
# subcommands, so `jrx secret ...` there resolves `secret` as a script name
# and fails; a doc that shows it hands a Linux reader a broken command. The
# native Windows functions accept `just-runit secret` too, so nothing needs
# the short form. The changelog is history and is not scanned.

# shellcheck disable=SC2154  # PROJECT_ROOT is set by common-setup
load 'test_helper/common-setup'

setup() { _common_setup; }

PATTERN='\b(jrx|jbx) secret\b'

# _scanned -- the files a reader is shown a command in: the README, the docs
# (minus the changelog) and the shipped scripts, whose help text is docs too.
_scanned() {
	local f
	for f in "${PROJECT_ROOT}"/README.md "${PROJECT_ROOT}"/src/just_runit/*; do
		[[ -f ${f} ]] && printf '%s\n' "${f}"
	done
	find "${PROJECT_ROOT}/docs" -name '*.md' ! -name changelog.md
}

@test "secret form: the scan reads the README, the docs and the scripts" {
	run _scanned
	assert_success
	assert_line "${PROJECT_ROOT}/README.md"
	assert_line "${PROJECT_ROOT}/docs/just-runit.md"
	assert_line "${PROJECT_ROOT}/src/just_runit/secret.ps1"
}

@test "secret form: nothing shows jrx secret or jbx secret" {
	local bad
	bad="$(_scanned | xargs grep -nE "${PATTERN}" 2>/dev/null || :)"
	[[ -z ${bad} ]] || fail "write \`just-runit secret\`: the bash jrx/jbx take no subcommands:"$'\n'"${bad}"
}
