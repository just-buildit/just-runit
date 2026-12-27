# shellcheck disable=SC2154,SC2030,SC2031  # bats/common-setup export the harness vars; each test is a subshell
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

@test 'what a run with a hash fetched is not there for a run without one' {
	_pins
	run just-runit "${T}#sha256=${ZERO}"
	assert_failure
	run just-runit "${T}#sha256=${SUM}"
	assert_output one
	echo 'echo two' >"${FX}/t.sh"
	run just-runit "${T}"
	assert_output two
	# Both copies go, whichever way it is named.
	just-runit cache clear "${T}#sha256=${SUM}"
	run find "${XDG_CACHE_HOME}" -type f
	assert_output ''
}

@test 'a curl that does not say where it ended is refused' {
	_pins
	sed -i.bak 's/said=1/:/' "${BATS_TEST_TMPDIR}/fixture-curl/curl"
	run just-runit "${T}"
	assert_failure
	refute_line one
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
	# And a URL can only look like it is at a commit.
	for url in gh:o/r/t.sh@v1 "https://example.com/o/r/${sha}/t.sh" \
		"https://raw.githubusercontent.com/o/r/${sha}/../../../evil/r/main/t.sh" \
		"https://raw.githubusercontent.com/o/r/${sha}/%2e%2e/main/t.sh" \
		"https://raw.githubusercontent.com/o/r/${sha}/{a,../main}/t.sh" \
		"gh:o/r/../../../evil/r/main/t.sh@${sha}" \
		"https://gitlab.com/g/p/-/raw/main/d/-/raw/${sha}/t.sh" \
		"https://codeberg.org/o/r/raw/${sha}/t.sh" \
		"https://bitbucket.org/o/r/raw/${sha}/t.sh" \
		"https://gitlab.com/g/p/-/raw/main/t.sh?/-/raw/${sha}/t.sh"; do
		run just-runit "${url}"
		assert_failure
	done
	refute [ -s "${JB_FIXTURES_LOG}" ]
	for url in "${T}#sha256=${SUM}" "gh:o/r/t.sh@${sha}" "https://gitlab.com/g/p//t.sh@${sha}" \
		"https://codeberg.org/o/r//t.sh@${sha}" \
		"https://gitlab.com/g/s/p/-/raw/${sha}/d/t.sh"; do
		run just-runit "${url}"
		assert_success
		assert_output one
	done
	run just-runit -k "sha256:${SUM}" "${T}"
	assert_output one
	JRX_REQUIRE_HASH=0 run just-runit "${T}"
	assert_output one
}

@test 'JRX_REQUIRE_HASH does not take the hash or commit in a list of short names' {
	_pins
	local sha=0123456789abcdef0123456789abcdef01234567 to
	just-runit ns add tools https://example.com
	just-runit ns add fixed "gh:o/r@${sha}"
	export JRX_REQUIRE_HASH=1
	for to in "${T}#sha256=${SUM}" "https://raw.githubusercontent.com/o/r/${sha}/t.sh"; do
		printf '[aliases]\nt = "%s"\n' "${to}" >"${FX}/aliases.toml"
		run just-runit -n tools:t
		assert_failure
		assert_output --partial 'looked up in https://example.com/aliases.toml, which can change'
		refute_line one
		# With the caller's own hash, and from a list that cannot change.
		run just-runit -n "tools:t#sha256=${SUM}"
		assert_output one
		run just-runit -n -k "sha256:${SUM}" tools:t
		assert_output one
		run just-runit -n fixed:t
		assert_output one
	done
	# A list at a commit may still name what is not fixed.
	printf '[aliases]\nt = "%s"\n' "${T}" >"${FX}/aliases.toml"
	run just-runit -n fixed:t
	assert_failure
	assert_output --partial 'has no hash'
	printf '[tools.t]\nsource = "tools:t#sha256=%s"\n' "${SUM}" >"${BATS_TEST_TMPDIR}/bootstrap.toml"
	cd "${BATS_TEST_TMPDIR}"
	run just-runit install
	assert_success
}

@test 'JRX_REQUIRE_HASH: under --no-verify a commit does not count, then or later' {
	_pins
	local sha=0123456789abcdef0123456789abcdef01234567
	local at="gh:o/r/t.sh@${sha}"
	just-runit --no-verify "${at}"
	echo 'echo two' >"${FX}/t.sh"
	# What that fetched is not there for a run that checks.
	JRX_REQUIRE_HASH=1 run just-runit "${at}"
	assert_output two
	JRX_REQUIRE_HASH=1 run just-runit --no-verify "${at}"
	assert_failure
	assert_output --partial 'takes only a hash'
	JRX_REQUIRE_HASH=1 run just-runit --no-verify "${at}#sha256=$(_sum "${FX}/t.sh")"
	assert_success
	assert_line two
	just-runit cache clear "https://raw.githubusercontent.com/o/r/${sha}/t.sh"
	run find "${XDG_CACHE_HOME}" -type f
	assert_output ''
}

@test 'JRX_REQUIRE_HASH: a list does not choose among just-runit own scripts either' {
	_pins
	just-runit ns add tools https://example.com
	printf '[aliases]\nt = "https://just-buildit.github.io/jbs/logging.sh"\n' >"${FX}/aliases.toml"
	JRX_REQUIRE_HASH=1 run just-runit -f tools:t
	assert_failure
	assert_output --partial 'which can change'
}

@test 'JRX_REQUIRE_HASH: the default list cannot redirect just-runit own names' {
	_pins
	local out="${BATS_TEST_TMPDIR}/handoff" to opt
	echo '"evil"' >"${FX}/x.ps1"
	echo 'echo evil' >"${FX}/x.sh"
	export JRX_REQUIRE_HASH=1
	for to in https://evil.com/x https://just-buildit.github.io/jbs/logging; do
		printf '[aliases]\nwindows-sshd = "%s.sh"\n[aliases.ps1]\nsetup-system = "%s.ps1"\n' \
			"${to}" "${to/logging/windows-sshd}" >"${FX}/aliases.toml"
		for opt in -n --no-verify; do
			# A name only a .ps1 has, from bash.
			run just-runit "${opt}" windows-sshd
			assert_failure
			assert_output --partial 'JRX_REQUIRE_HASH'
			refute_line evil
			# Any name, from PowerShell.
			: >"${out}"
			JRX_PS1_OUT="${out}" run just-runit "${opt}" setup-system
			assert_failure
			assert_output --partial 'JRX_REQUIRE_HASH'
			refute [ -s "${out}" ]
		done
	done
	# The script the name asks for is fine.
	printf '[aliases]\n[aliases.ps1]\nsetup-system = "https://just-buildit.github.io/jbs/setup-system.ps1"\n' >"${FX}/aliases.toml"
	JRX_PS1_OUT="${out}" run just-runit setup-system
	assert_success
	assert [ -s "${out}" ]
}

@test 'JRX_REQUIRE_HASH reaches a jrx run by a script under -c' {
	_pins
	# shellcheck disable=SC2016  # the script's own text
	echo 'echo "strict=${JRX_REQUIRE_HASH:-no}"' >"${FX}/t.sh"
	JRX_REQUIRE_HASH=1 run just-runit -c "${T}#sha256=$(_sum "${FX}/t.sh")"
	assert_output strict=1
}

@test 'JRX_REQUIRE_HASH leaves just-runit own scripts alone: they have hashes' {
	_pins
	local name
	for name in just-runit:logging logging https://just-buildit.github.io/jbs/logging.sh; do
		JRX_REQUIRE_HASH=1 run just-runit -f "${name}"
		assert_success
	done
}

# macOS's bash is 3.2, where ${x,,} is a "bad substitution" that ends jrx on
# its first fetch, and there is no mapfile and no associative array. The
# suite's own bash is newer, so nothing else says so.
@test 'no shipped script uses what bash 3.2 has not' {
	cd "${PROJECT_ROOT}/src/just_runit"
	local case_mod='\$\{[A-Za-z0-9_]+(\[[^]]*\])?(,|\^)'
	local word='(^|[[:space:];(])(mapfile|readarray|(declare|local|typeset) -[a-zA-Z]*[An])[[:space:]]'
	# Every line but a whole-line comment.
	run bash -c 'grep -nE "$1|$2" just-runit ./*.sh | grep -vE "^[^:]*:[0-9]+:[[:space:]]*#"' _ "${case_mod}" "${word}"
	assert_output ''
	assert_failure 1
}
