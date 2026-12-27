# shellcheck disable=SC2154  # bats/common-setup export the harness vars
load 'test_helper/common-setup'
_common_setup

# A bare name resolves through the default namespace's aliases.toml first and
# probes https://just-buildit.github.io/NAME.sh only when the file was read
# and does not list it (just-bashit#164). A fetch of aliases.toml that failed
# used to read as "not listed": `jbx install-deps` probed the org root, found
# its mirror copy of install-deps.sh, cached it alone and died sourcing
# toml.sh. Every case here gets its own fixture directory and its own cache,
# since jbx caches by URL and a second answer for one URL would be read from
# the first one's cache.

# _case NAME -- a fresh fixture directory served by _serve_fixtures, and a
# cache of its own, for one case of a test.
_case() {
	CASE_FX="${BATS_TEST_TMPDIR}/${1}/fixtures"
	CASE_CACHE="${BATS_TEST_TMPDIR}/${1}/cache"
	mkdir -p "${CASE_FX}" "${CASE_CACHE}"
	_serve_fixtures "${CASE_FX}"
}

_aliases_key() {
	printf '%s' https://just-buildit.github.io | sha256sum | cut -d' ' -f1
}

@test 'an aliases.toml that cannot be fetched is refused, naming the URL' {
	_case unreachable
	echo 6 >"${CASE_FX}/aliases.toml.curl-exit"
	# The probe would succeed: the bug ran this.
	echo 'echo "ran the probed root copy"' >"${CASE_FX}/tool.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" run just-runit tool
	assert_failure
	assert_output --partial 'could not fetch https://just-buildit.github.io/aliases.toml'
	assert_output --partial 'Could not resolve host: just-buildit.github.io'
	refute_output --partial 'ran the probed root copy'
	run grep -c 'tool.sh' "${JB_FIXTURES_LOG}"
	assert_output 0
}

@test 'the aliases.toml fetch is bounded by the shared retries' {
	_case retries
	printf '[aliases]\n' >"${CASE_FX}/aliases.toml"
	local log="${BATS_TEST_TMPDIR}/args" shim="${BATS_TEST_TMPDIR}/argshim"
	mkdir -p "${shim}"
	printf '#!/usr/bin/env bash\n[[ " $* " == *aliases.toml* ]] && echo "$*" >>%q\nexec %q "$@"\n' \
		"${log}" "$(command -v curl)" >"${shim}/curl"
	chmod +x "${shim}/curl"
	PATH="${shim}:${PATH}" XDG_CACHE_HOME="${CASE_CACHE}" run just-runit tool
	run cat "${log}"
	assert_output --partial '--retry 3'
	assert_output --partial '--fail'
}

@test 'an HTTP error page for aliases.toml is refused and not cached' {
	_case error-page
	# No aliases.toml fixture: the server answers 404.
	echo 'echo "ran the probed root copy"' >"${CASE_FX}/tool.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" run just-runit tool
	assert_failure
	assert_output --partial 'could not fetch https://just-buildit.github.io/aliases.toml'
	assert_output --partial 'error: 404'
	refute_output --partial 'ran the probed root copy'
	run find "${CASE_CACHE}" -name 'aliases-*'
	assert_output ''
}

@test 'a 200 that is not an aliases file is refused and not cached' {
	_case portal
	echo '<html>sign in to the wifi</html>' >"${CASE_FX}/aliases.toml"
	echo 'echo "ran the probed root copy"' >"${CASE_FX}/tool.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" run just-runit tool
	assert_failure
	assert_output --partial 'no [aliases] table'
	refute_output --partial 'ran the probed root copy'
	run find "${CASE_CACHE}" -name 'aliases-*'
	assert_output ''
}

@test 'a name absent from a good aliases.toml still falls to the probe' {
	_case absent
	printf '[aliases]\nother = "https://fixture.invalid/other.sh"\n' \
		>"${CASE_FX}/aliases.toml"
	echo 'echo "ran the probed script"' >"${CASE_FX}/tool.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" run just-runit tool
	assert_success
	assert_output 'ran the probed script'
}

# Point 4 of #164: a cached aliases.toml past its TTL answers when the refetch
# fails, with a warning, because it was fetched and checked in full -- out of
# date, but not wrong, where the probe is. -r and -n ask for a fresh copy, so
# under them the failure is refused.
_stale_cache() {
	local cache="${1}/just-runit" key
	key="$(_aliases_key)"
	mkdir -p "${cache}"
	printf '[aliases]\ntool = "https://fixture.invalid/aliased.sh"\n' \
		>"${cache}/aliases-${key}.toml"
	printf 'ts=1\nurl=https://just-buildit.github.io/aliases.toml\n' \
		>"${cache}/aliases-${key}.meta"
}

@test 'a stale cached aliases.toml answers when the refetch fails, loudly' {
	_case stale
	_stale_cache "${CASE_CACHE}"
	echo 6 >"${CASE_FX}/aliases.toml.curl-exit"
	echo 'echo "ran the aliased script"' >"${CASE_FX}/aliased.sh"
	echo 'echo "ran the probed root copy"' >"${CASE_FX}/tool.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" run just-runit tool
	assert_success
	assert_line 'ran the aliased script'
	assert_output --partial 'warning: could not refetch https://just-buildit.github.io/aliases.toml'
	# The timestamp is left stale, so the next run tries again.
	run cat "${CASE_CACHE}/just-runit/aliases-$(_aliases_key).meta"
	assert_line 'ts=1'
}

@test 'a stale cached aliases.toml is not used under -r' {
	_case stale-refresh
	_stale_cache "${CASE_CACHE}"
	echo 6 >"${CASE_FX}/aliases.toml.curl-exit"
	echo 'echo "ran the aliased script"' >"${CASE_FX}/aliased.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" run just-runit -r tool
	assert_failure
	assert_output --partial 'could not fetch https://just-buildit.github.io/aliases.toml'
	refute_output --partial 'ran the aliased script'
}

@test 'a cached error page is never used as aliases.toml' {
	_case cached-page
	local cache="${CASE_CACHE}/just-runit" key
	key="$(_aliases_key)"
	mkdir -p "${cache}"
	# What a jbx without --fail cached: fresh by its timestamp, but a page.
	echo '<html>503</html>' >"${cache}/aliases-${key}.toml"
	printf 'ts=%s\nurl=https://just-buildit.github.io/aliases.toml\n' \
		"$(date +%s)" >"${cache}/aliases-${key}.meta"
	echo 6 >"${CASE_FX}/aliases.toml.curl-exit"
	echo 'echo "ran the probed root copy"' >"${CASE_FX}/tool.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" run just-runit tool
	assert_failure
	assert_output --partial 'could not fetch https://just-buildit.github.io/aliases.toml'
	refute_output --partial 'ran the probed root copy'
}

# Point 3 of #164: the org root serves a copy of install-deps.sh, which
# sources toml.sh and pkg.sh from its own directory. Reached by its URL --
# hardcoded, or probed because aliases.toml stopped listing it -- it is run
# through the co-fetch from jbs/, so its libraries sit beside it. The
# fixtures are the real libraries and the real install-deps.sh.
@test 'a just-runit script at the org root runs beside its libraries' {
	_case root-copy
	cp "${PROJECT_ROOT}"/src/just_runit/*.sh "${CASE_FX}/"
	_fixture_runner "${CASE_FX}"
	XDG_CACHE_HOME="${CASE_CACHE}" \
		run just-runit https://just-buildit.github.io/install-deps.sh --help
	assert_success
	assert_output --partial 'Usage: install-deps.sh'
	refute_output --partial 'No such file'
	run grep -cE '^https://just-buildit[.]github[.]io/jbs/v[0-9.]+/toml[.]sh$' "${JB_FIXTURES_LOG}"
	assert_output 1
}

@test 'a standalone script at the org root is run as fetched' {
	_case root-standalone
	echo 'echo "ran standalone"' >"${CASE_FX}/standalone.sh"
	XDG_CACHE_HOME="${CASE_CACHE}" \
		run just-runit https://just-buildit.github.io/standalone.sh
	assert_success
	assert_output 'ran standalone'
	run grep -c '/jbs/' "${JB_FIXTURES_LOG}"
	assert_output 0
}

# get-jrx.sh downloads just-runit itself; without --fail a 404 page would be
# installed as jbx.
@test 'get-jrx.sh refuses an HTTP error instead of installing the page' {
	_case get-jb
	local home="${BATS_TEST_TMPDIR}/home"
	mkdir -p "${home}"
	HOME="${home}" run bash "${PROJECT_ROOT}/src/just_runit/get-jrx.sh"
	assert_failure
	assert_output --partial 'failed to download jb'
	refute [ -e "${home}/.local/bin/just-runit" ]
}

# A temp file that cannot be made is named as that, before any fetch: an
# empty path used to reach curl -o, and the install blamed the download
# (just-buildit.github.io#251). The fixture serves just-runit, so only the
# temp directory can fail it.
@test 'get-jrx.sh names a TMPDIR it cannot write instead of a failed download' {
	_case get-jb-tmpdir
	local home="${BATS_TEST_TMPDIR}/home" missing="${BATS_TEST_TMPDIR}/no-such-dir"
	mkdir -p "${home}"
	cp "${PROJECT_ROOT}/src/just_runit/just-runit" "${CASE_FX}/"
	HOME="${home}" TMPDIR="${missing}" \
		run bash -c '. "$1"' _ "${PROJECT_ROOT}/src/just_runit/get-jrx.sh"
	assert_output --partial "cannot create a temp file in ${missing} (TMPDIR)"
	refute_output --partial 'failed to download jb'
	refute_output --partial 'fetching jb from'
	refute [ -e "${home}/.local/bin/just-runit" ]
}

# JRX_VERSION and JRX_SHA256: that file, or no change.
@test 'get-jrx.sh installs only the just-runit JRX_SHA256 names' {
	_case get-jb-pin
	local home="${BATS_TEST_TMPDIR}/home" get="${PROJECT_ROOT}/src/just_runit/get-jrx.sh" sum
	local bin="${home}/.local/bin"
	mkdir -p "${bin}"
	cp "${PROJECT_ROOT}"/src/just_runit/*.{sh,ps1} "${PROJECT_ROOT}/src/just_runit/just-runit" "${CASE_FX}/"
	local real
	real="$(sed -n 's/^_VERSION="\(.*\)"/\1/p' "${CASE_FX}/just-runit")"
	sed -i.bak 's/^_VERSION=.*/_VERSION="9.8.7"/' "${CASE_FX}/just-runit"
	sum="$(sha256sum <"${CASE_FX}/just-runit")"
	sum="${sum%% *}"
	# The same version number, but not the same file.
	grep '^_VERSION=' "${CASE_FX}/just-runit" >"${bin}/just-runit"
	echo '# old' >>"${bin}/just-runit"
	chmod +x "${bin}/just-runit"
	# shellcheck disable=SC2016  # the inner shell's own argument
	_get() {
		HOME="${home}" JB_UNAME_S=Linux XDG_CACHE_HOME="${CASE_CACHE}" \
			run env "$@" bash -c '. "$1"' _ "${get}"
	}

	_get JRX_VERSION=9.8.7 JRX_SHA256="${sum/?/x}"
	assert_failure
	assert_output --partial 'is not a SHA-256'
	_get JRX_SHA256=
	assert_failure
	assert_output --partial 'JRX_SHA256 is empty'
	# The folder of one release that serves another.
	_get JRX_VERSION="${real}"
	assert_failure
	assert_output --partial "is v9.8.7, not v${real}"
	_get JRX_VERSION=../evil
	assert_failure
	assert_output --partial 'is not a version'
	_get JRX_VERSION=9.8.7 JRX_SHA256="$(printf '0%.0s' {1..64})"
	assert_failure
	assert_output --partial "/jbs/v9.8.7/just-runit is not the file JRX_SHA256 names (got ${sum})"
	run tail -n 1 "${bin}/just-runit"
	assert_output '# old'

	: >"${JB_FIXTURES_LOG}"
	_get JRX_VERSION=v9.8.7 JRX_SHA256="$(tr a-f A-F <<<"${sum}")"
	assert_output --partial 'SHA-256 matches'
	cmp "${CASE_FX}/just-runit" "${bin}/just-runit"
	run head -n 1 "${JB_FIXTURES_LOG}"
	assert_output 'https://just-buildit.github.io/jbs/v9.8.7/just-runit'
}

# get-jrx.sh persists ~/.local/bin through update-path.sh, the one
# implementation `jbx update-path` runs, co-fetched by the jbx it just
# installed: ~/.bashrc gets the block, and a second install changes nothing.
@test 'get-jrx.sh persists PATH through update-path, once' {
	_case get-jb-path
	local home="${BATS_TEST_TMPDIR}/home" uvbin="${BATS_TEST_TMPDIR}/uvbin"
	mkdir -p "${home}" "${uvbin}"
	printf '#!/bin/sh\necho "uv 0.13.6"\n' >"${uvbin}/uv"
	chmod +x "${uvbin}/uv"
	cp "${PROJECT_ROOT}"/src/just_runit/*.{sh,ps1} "${PROJECT_ROOT}/src/just_runit/just-runit" \
		"${CASE_FX}/"
	for _ in 1 2; do
		HOME="${home}" JB_UNAME_S=Linux XDG_CACHE_HOME="${CASE_CACHE}" \
			PATH="${BATS_TEST_TMPDIR}/fixture-curl:${uvbin}:$(_bin_without zsh)" \
			run bash -c '. "$1"' _ "${PROJECT_ROOT}/src/just_runit/get-jrx.sh"
		assert_success
	done
	assert_output --partial 'update-path: ~/.bashrc: already has the just-runit block -- unchanged'
	run grep -cxF '# >>> just-runit update-path >>>' "${home}/.bashrc"
	assert_output 1
	refute [ -e "${home}/.zshrc" ]
}
