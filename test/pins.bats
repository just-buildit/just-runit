# shellcheck disable=SC2154  # bats/common-setup export the harness vars
load 'test_helper/common-setup'
_common_setup

# SPEC#sha256=HASH: the hash travels with the name, so it can be written where
# the name is -- a command, an aliases.toml, a bootstrap.toml.

T=https://example.com/t.sh
ZERO="$(printf '0%.0s' {1..64})"

_pins() {
	FX="${BATS_TEST_TMPDIR}/fx"
	export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache" XDG_CONFIG_HOME="${BATS_TEST_TMPDIR}/config"
	mkdir -p "${FX}"
	echo 'echo one' >"${FX}/t.sh"
	_serve_fixtures "${FX}"
	SUM="$(_sum "${FX}/t.sh")"
}

_sum() { sha256sum "${1}" | cut -d' ' -f1; }

@test 'a hash in SPEC: the right one runs, another runs nothing' {
	_pins
	run just-runit "${T}#sha256=${SUM}"
	assert_success
	assert_output one
	run just-runit "${T}#sha256=${SUM^^}"
	assert_output one
	run just-runit "${T}#sha256=${ZERO}"
	assert_failure
	assert_output --partial 'checksum mismatch'
	refute_line one
}

@test 'a mistyped hash is refused before anything is fetched' {
	_pins
	local bad
	for bad in '#' '#sha256=' "#sha256:${SUM}" "#sha-256=${SUM}" "#sha256=${SUM}0" '#v2'; do
		run just-runit "${T}${bad}"
		assert_failure
		assert_output --partial "'${bad}' is not '#sha256='"
	done
	refute [ -s "${JB_FIXTURES_LOG}" ]
}

@test 'a hash that changed refetches the cached copy once' {
	_pins
	just-runit "${T}#sha256=${SUM}"
	echo 'echo two' >"${FX}/t.sh"
	local new
	new="$(_sum "${FX}/t.sh")"
	run just-runit "${T}#sha256=${new}"
	assert_success
	assert_output two
	run grep -c . "${JB_FIXTURES_LOG}"
	assert_output 2
	# The cached copy that is right is not fetched again.
	just-runit "${T}#sha256=${new}"
	run grep -c . "${JB_FIXTURES_LOG}"
	assert_output 2
}

@test 'a hash in an alias is checked, and -k does not replace it' {
	_pins
	just-runit ns add tools https://example.com
	printf '[aliases]\nt = "%s#sha256=%s"\n' "${T}" "${SUM}" >"${FX}/aliases.toml"
	run just-runit -n tools:t
	assert_output one
	printf '[aliases]\nt = "%s#sha256=%s"\n' "${T}" "${ZERO}" >"${FX}/aliases.toml"
	run just-runit -n tools:t
	assert_failure
	assert_output --partial 'checksum mismatch'
	run just-runit -n -k "sha256:${SUM}" tools:t
	assert_failure
	assert_output --partial 'checksum mismatch'
}

@test 'just-runit install checks a hash in bootstrap.toml and says why it failed' {
	_pins
	cd "${BATS_TEST_TMPDIR}"
	printf '[tools.t]\nsource = "%s#sha256=%s"\n' "${T}" "${SUM}" >bootstrap.toml
	run just-runit install
	assert_success
	printf '[tools.t]\nsource = "%s#sha256=%s"\n' "${T}" "${ZERO}" >bootstrap.toml
	run just-runit install
	assert_failure
	assert_output --partial 'checksum mismatch'
}

@test 'JRX_REQUIRE_HASH refuses what has neither a hash nor a full commit' {
	_pins
	local sha=0123456789abcdef0123456789abcdef01234567 url
	export JRX_REQUIRE_HASH=1
	run just-runit "${T}"
	assert_failure
	assert_output --partial 'has no hash and JRX_REQUIRE_HASH is set'
	run just-runit -k "md5:$(md5sum "${FX}/t.sh" | cut -d' ' -f1)" "${T}"
	assert_failure
	# A tag can be moved, and another host can put a commit in any path.
	for url in gh:o/r/t.sh@v1 "https://example.com/o/r/${sha}/t.sh"; do
		run just-runit "${url}"
		assert_failure
	done
	refute [ -s "${JB_FIXTURES_LOG}" ]
	for url in "${T}#sha256=${SUM}" "gh:o/r/t.sh@${sha}" "https://gitlab.com/g/p//t.sh@${sha}"; do
		run just-runit "${url}"
		assert_success
		assert_output one
	done
	run just-runit -k "sha256:${SUM}" "${T}"
	assert_output one
	JRX_REQUIRE_HASH=0 run just-runit "${T}"
	assert_output one
}

@test 'JRX_REQUIRE_HASH leaves just-runit own scripts alone: they have hashes' {
	_pins
	JRX_REQUIRE_HASH=1 run just-runit -f just-runit:logging
	assert_success
}
