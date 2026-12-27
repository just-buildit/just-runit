# shellcheck disable=SC2154  # bats/common-setup export the harness vars
load 'test_helper/common-setup'
_common_setup

# The hashes the docs show are of the release pyproject.toml names. Each test
# has a repo of its own, whose origin is a folder.

_repo() {
	R="${BATS_TEST_TMPDIR}/repo"
	mkdir -p "${R}/scripts" "${R}/src/just_runit"
	cp "${PROJECT_ROOT}/scripts/installer-sums.sh" "${R}/scripts/"
	echo 'current_version = "1.0.0"' >"${R}/pyproject.toml"
	local f
	for f in get-jrx.sh get-jrx.ps1 just-runit just-runit.ps1; do
		echo "released $f" >"${R}/src/just_runit/$f"
	done
	git init -q --bare "${BATS_TEST_TMPDIR}/origin"
	git -C "${R}" init -q
	git -C "${R}" config user.name t
	git -C "${R}" config user.email t@example.com
	git -C "${R}" remote add origin "${BATS_TEST_TMPDIR}/origin"
	git -C "${R}" add -A
	git -C "${R}" commit -qm release
	SUMS="${R}/scripts/installer-sums.sh"
	OUT="${R}/includes/installer-sums.md"
	WANT="$(echo 'released get-jrx.sh' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
}

@test 'installer-sums: a script edited since the release keeps the release hash' {
	_repo
	git -C "${R}" tag v1.0.0
	echo edited >>"${R}/src/just_runit/get-jrx.sh"
	bash "${SUMS}" --write
	grep -q "^${WANT}  get-jrx.sh\$" "${OUT}"
	run bash "${SUMS}" --check
	assert_success
}

@test 'installer-sums: a checkout without tags reads the tag from origin' {
	_repo
	git -C "${R}" tag v1.0.0
	git -C "${R}" push -q origin v1.0.0
	git -C "${R}" tag -d v1.0.0 >/dev/null
	echo edited >>"${R}/src/just_runit/get-jrx.sh"
	bash "${SUMS}" --write
	grep -q "^${WANT}  get-jrx.sh\$" "${OUT}"
}

@test 'installer-sums: on a release branch the working tree is the release' {
	_repo
	bash "${SUMS}" --write
	run bash "${SUMS}" --check
	assert_success
	echo edited >>"${R}/src/just_runit/just-runit"
	run bash "${SUMS}" --check
	assert_failure 1
	assert_output --partial 'make installer-sums'
}

@test 'installer-sums: a version bump, or no file, is stale' {
	_repo
	run bash "${SUMS}" --check
	assert_failure 1
	bash "${SUMS}" --write
	echo 'current_version = "1.0.1"' >"${R}/pyproject.toml"
	run bash "${SUMS}" --check
	assert_failure 1
}

@test 'installer-sums: an origin that does not answer is not "unreleased"' {
	_repo
	git -C "${R}" remote set-url origin "${BATS_TEST_TMPDIR}/gone"
	run bash "${SUMS}" --write
	assert_failure 2
	assert_output --partial 'could not ask origin for tag v1.0.0'
}
