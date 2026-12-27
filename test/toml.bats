# shellcheck disable=SC2154  # BATS_TEST_TMPDIR, HELP_REGEX set by bats/common-setup
load 'test_helper/common-setup'
source 'src/just_runit/toml.sh'
_common_setup

# ---------------------------------------------------------------------------
# toml-strings
# ---------------------------------------------------------------------------

@test 'toml-strings extracts single value' {
	run bash -c 'source src/just_runit/toml.sh; toml-strings "\"curl\""'
	assert_success
	assert_output 'curl'
}

@test 'toml-strings extracts multiple values' {
	run bash -c 'source src/just_runit/toml.sh; toml-strings "\"curl\", \"wget\""'
	assert_success
	assert_output "$(printf 'curl\nwget')"
}

@test 'toml-strings returns nothing for empty input' {
	run bash -c 'source src/just_runit/toml.sh; toml-strings ""'
	assert_success
	assert_output ''
}

@test 'toml-strings skips empty quoted strings' {
	run bash -c 'source src/just_runit/toml.sh; toml-strings "\"\", \"wget\""'
	assert_success
	assert_output 'wget'
}

# ---------------------------------------------------------------------------
# toml-get-packages
# ---------------------------------------------------------------------------

@test 'toml-get-packages inline array' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"curl\", \"wget\"]\n" \
			| toml-get-packages runtime apt
	'
	assert_success
	assert_output "$(printf 'curl\nwget')"
}

@test 'toml-get-packages multiline array' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\n    \"curl\",\n    \"wget\",\n]\n" \
			| toml-get-packages runtime apt
	'
	assert_success
	assert_output "$(printf 'curl\nwget')"
}

@test 'toml-get-packages empty array returns nothing' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = []\n" \
			| toml-get-packages runtime apt
	'
	assert_success
	assert_output ''
}

@test 'toml-get-packages only reads the right section' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"curl\"]\n[dev.apt]\npackages = [\"git\"]\n" \
			| toml-get-packages runtime apt
	'
	assert_success
	assert_output 'curl'
	refute_output 'git'
}

@test 'toml-get-packages stops at next section header' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"curl\"]\n[dev.apt]\npackages = [\"git\"]\n" \
			| toml-get-packages dev apt
	'
	assert_success
	assert_output 'git'
	refute_output 'curl'
}

@test 'toml-get-packages handles version-pinned package' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"libzmq3-dev=4.3.4-1\"]\n" \
			| toml-get-packages runtime apt
	'
	assert_success
	assert_output 'libzmq3-dev=4.3.4-1'
}

@test 'toml-get-packages returns nothing when section absent' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[dev.apt]\npackages = [\"git\"]\n" \
			| toml-get-packages runtime apt
	'
	assert_success
	assert_output ''
}

# ---------------------------------------------------------------------------
# toml-get-cmd
# ---------------------------------------------------------------------------

@test 'toml-get-cmd inline array' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\ncmd = [\"echo\", \"hello\"]\n" \
			| toml-get-cmd runtime apt
	'
	assert_success
	assert_output "$(printf 'echo\nhello')"
}

@test 'toml-get-cmd multiline array' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\ncmd = [\n    \"sudo\",\n    \"apt-get\",\n    \"install\",\n]\n" \
			| toml-get-cmd runtime apt
	'
	assert_success
	assert_output "$(printf 'sudo\napt-get\ninstall')"
}

@test 'toml-get-cmd returns nothing when key absent' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"curl\"]\n" \
			| toml-get-cmd runtime apt
	'
	assert_success
	assert_output ''
}

# ---------------------------------------------------------------------------
# toml-get-tool-groups
# ---------------------------------------------------------------------------

@test 'toml-get-tool-groups inline array' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[tools.install-deps]\ngroups = [\"runtime\", \"dev\"]\n" \
			| toml-get-tool-groups install-deps
	'
	assert_success
	assert_output 'runtime,dev'
}

@test 'toml-get-tool-groups multiline array' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[tools.install-deps]\ngroups = [\n    \"runtime\",\n]\n" \
			| toml-get-tool-groups install-deps
	'
	assert_success
	assert_output 'runtime'
}

@test 'toml-get-tool-groups returns nothing when absent' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"curl\"]\n" \
			| toml-get-tool-groups install-deps
	'
	assert_success
	assert_output ''
}

@test 'toml-get-tool-groups reads the right tool section' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[tools.install-deps]\ngroups = [\"runtime\"]\n[tools.inspect]\ngroups = [\"dev\"]\n" \
			| toml-get-tool-groups inspect
	'
	assert_success
	assert_output 'dev'
	refute_output 'runtime'
}

# ---------------------------------------------------------------------------
# toml-discover-groups
# ---------------------------------------------------------------------------

@test 'toml-discover-groups finds apt groups' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"curl\"]\n[dev.apt]\npackages = [\"git\"]\n" \
			| toml-discover-groups
	'
	assert_success
	assert_output 'runtime,dev'
}

@test 'toml-discover-groups preserves file order' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[zzz.apt]\npackages = [\"a\"]\n[aaa.apt]\npackages = [\"b\"]\n" \
			| toml-discover-groups
	'
	assert_success
	assert_output 'zzz,aaa'
}

@test 'toml-discover-groups deduplicates groups across PMs' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.apt]\npackages = [\"curl\"]\n[runtime.pacman]\npackages = [\"curl\"]\n" \
			| toml-discover-groups
	'
	assert_success
	assert_output 'runtime'
}

@test 'toml-discover-groups ignores non-PM sections' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[tools.install-deps]\nsource = \"x\"\n[runtime.apt]\npackages = [\"curl\"]\n" \
			| toml-discover-groups
	'
	assert_success
	assert_output 'runtime'
}

@test 'toml-discover-groups ignores three-level sections' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[a.b.apt]\npackages = [\"curl\"]\n[runtime.apt]\npackages = [\"git\"]\n" \
			| toml-discover-groups
	'
	assert_success
	assert_output 'runtime'
}

@test 'toml-discover-groups accepts custom PM list' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[runtime.mypkg]\npackages = [\"curl\"]\n[dev.apt]\npackages = [\"git\"]\n" \
			| toml-discover-groups mypkg
	'
	assert_success
	assert_output 'runtime'
	refute_output 'dev'
}

@test 'toml-discover-groups returns empty when no PM sections' {
	run bash -c '
		source src/just_runit/toml.sh
		printf "[project]\nname = \"test\"\n" \
			| toml-discover-groups
	'
	assert_success
	assert_output ''
}

# ---------------------------------------------------------------------------
# -h / help for all functions
# ---------------------------------------------------------------------------

@test 'toml-strings -h shows usage' {
	run bash -c 'source src/just_runit/toml.sh; toml-strings -h'
	assert_success
	assert_output --regexp "${HELP_REGEX}"
}

@test 'toml-get-array -h shows usage' {
	run bash -c 'source src/just_runit/toml.sh; toml-get-array -h'
	assert_success
	assert_output --regexp "${HELP_REGEX}"
}

@test 'toml-get-packages -h shows usage' {
	run bash -c 'source src/just_runit/toml.sh; toml-get-packages -h'
	assert_success
	assert_output --regexp "${HELP_REGEX}"
}

@test 'toml-get-cmd -h shows usage' {
	run bash -c 'source src/just_runit/toml.sh; toml-get-cmd -h'
	assert_success
	assert_output --regexp "${HELP_REGEX}"
}

@test 'toml-get-tool-groups -h shows usage' {
	run bash -c 'source src/just_runit/toml.sh; toml-get-tool-groups -h'
	assert_success
	assert_output --regexp "${HELP_REGEX}"
}

@test 'toml-discover-groups -h shows usage' {
	run bash -c 'source src/just_runit/toml.sh; toml-discover-groups -h'
	assert_success
	assert_output --regexp "${HELP_REGEX}"
}

# ---------------------------------------------------------------------------
# CRLF
#
# A TOML file checked out on Windows has CRLF endings and `read` strips only
# the newline. The section test is an exact string compare and the group
# discovery regex is anchored at $, so a trailing CR made both fail silently:
# the file parsed to no output rather than to an error. Every fixture in this
# suite is written with printf, so LF was the only ending ever exercised until
# CI parsed the repo's own checked-out bootstrap.toml on Windows.
# ---------------------------------------------------------------------------

_crlf() { sed 's/$/\r/'; }

@test 'toml-get-packages reads a CRLF file' {
	local f="${BATS_TEST_TMPDIR}/inline.toml"
	printf '[runtime.apt]\npackages = ["curl", "wget"]\n' | _crlf >"${f}"
	run toml-get-packages runtime apt <"${f}"
	assert_success
	assert_line "curl"
	assert_line "wget"
}

@test 'toml-get-packages reads a CRLF multiline array' {
	local f="${BATS_TEST_TMPDIR}/multi.toml"
	printf '[runtime.apt]\npackages = [\n    "curl",\n    "wget",\n]\n' |
		_crlf >"${f}"
	run toml-get-packages runtime apt <"${f}"
	assert_success
	assert_line "curl"
	assert_line "wget"
}

@test 'toml-get-cmd reads a CRLF file' {
	local f="${BATS_TEST_TMPDIR}/cmd.toml"
	printf '[runtime.apt]\ncmd = ["echo", "hi"]\n' | _crlf >"${f}"
	run toml-get-cmd runtime apt <"${f}"
	assert_success
	assert_line "echo"
	assert_line "hi"
}

@test 'toml-discover-groups reads a CRLF file' {
	local f="${BATS_TEST_TMPDIR}/groups.toml"
	printf '[runtime.apt]\npackages = ["curl"]\n\n[dev.apt]\npackages = ["git"]\n' |
		_crlf >"${f}"
	run toml-discover-groups <"${f}"
	assert_success
	assert_output "runtime,dev"
}

@test 'toml-get-tool-groups reads a CRLF file' {
	local f="${BATS_TEST_TMPDIR}/tool.toml"
	printf '[tools.install-deps]\ngroups = ["runtime", "dev"]\n' | _crlf >"${f}"
	run toml-get-tool-groups install-deps <"${f}"
	assert_success
	assert_output "runtime,dev"
}

@test 'a CRLF section header does not leak the CR into a package name' {
	local f="${BATS_TEST_TMPDIR}/leak.toml"
	printf '[runtime.apt]\npackages = ["curl"]\n' | _crlf >"${f}"
	run toml-get-packages runtime apt <"${f}"
	assert_success
	# $'curl\r' would install nothing and report no error.
	assert_output "curl"
}

# ---------------------------------------------------------------------------
# toml-records -- the general reader setup-system validates a machine file
# with (just-runit#2).
# ---------------------------------------------------------------------------

@test 'toml-records: one record per key, kinds s, a, e and r' {
	run toml-records <<<$'top = 1\n[setup]\nname = "x"\nskip = ["a", "b"]\nnone = []'
	assert_success
	assert_output $'\ttop\tr\t1\nsetup\tname\ts\tx\nsetup\tskip\ta\ta\nsetup\tskip\ta\tb\nsetup\tnone\te\t'
}

@test 'toml-records: a # inside a string is not a comment' {
	run toml-records <<<$'[git]\n"core.editor" = "vi # still the value"  # this is'
	assert_success
	assert_output $'git\tcore.editor\ts\tvi # still the value'
}

@test 'toml-records: quoted keys and header segments are unquoted, dots kept' {
	run toml-records <<<$'[tools.setup-system.git]\n"init.defaultBranch" = "main"\n[base.apt."build-essential"]\nprovides = ["cc"]'
	assert_success
	assert_output $'tools.setup-system.git\tinit.defaultBranch\ts\tmain\nbase.apt.build-essential\tprovides\ta\tcc'
}

@test 'toml-records: a multi-line array, with comments and CRLF' {
	run toml-records < <(printf '[m.apt]\npackages = [\n  "rg", # one\n  "fzf",\n]\n' | _crlf)
	assert_success
	assert_output $'m.apt\tpackages\ta\trg\nm.apt\tpackages\ta\tfzf'
}

@test 'toml-records: a line that is not TOML is refused with its number' {
	run toml-records <<<$'[a]\nk = "v"\nnot toml'
	assert_failure
	assert_output --partial 'line 3: not a table header or KEY = VALUE: not toml'
}

@test 'toml-records: an array that never closes is refused' {
	run toml-records <<<$'[a]\nk = [\n"x",'
	assert_failure
	assert_output --partial 'line 2: the array k never closes'
}

@test 'toml-records: an array of tables is refused, not misread' {
	run toml-records <<<$'[[a]]\nk = "v"'
	assert_failure
	assert_output --partial 'an array of tables ([[a]]) is not supported'
}

# ---------------------------------------------------------------------------
# names
# ---------------------------------------------------------------------------

@test 'the names with underscores still work: input, arguments, status' {
	local old new f="${BATS_TEST_TMPDIR}/t.toml" n=0
	printf '[runtime.apt]\npackages = ["curl", "wget"]\ncmd = ["a"]\n[tools.inspect]\ngroups = ["dev"]\n' >"${f}"
	_same() {
		new="$("${1//_/-}" "${@:2}" <"${f}")" || return 1
		old="$("$@" <"${f}")" || return 1
		[ -n "${new}" ] && [ "${old}" = "${new}" ] || return 1
		n=$((n + 1))
	}
	_same toml_strings '"a", "b"'
	_same toml_get_array runtime apt packages
	_same toml_get_packages runtime apt
	_same toml_get_cmd runtime apt
	_same toml_get_tool_groups inspect
	_same toml_discover_groups
	_same toml_records
	assert_equal "${n}" 7
	run toml_records <<<'not toml'
	assert_failure
}

# jbx-shell.sh is POSIX sh, where a function name cannot hold a dash.
@test 'every documented library function is spelled with dashes' {
	run grep -nE '^## [a-z][a-z0-9-]*_' "${PROJECT_ROOT}"/docs/libraries/*.md
	assert_output --regexp '^[^
]*/jbx-shell\.md:[0-9]+:## jb_reload_marker$'
}
