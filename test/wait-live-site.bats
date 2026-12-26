# shellcheck disable=SC2154  # BATS_TEST_TMPDIR, PROJECT_ROOT set by common-setup
load 'test_helper/common-setup'
_common_setup

# ---------------------------------------------------------------------------
# wait-live-site -- `make ship` is not done until the site the installers
# download from serves the new runners. v0.21.0 was reported shipped while
# the site still served 0.20.0.
#
# The site is served from a file:// directory. Tagged `lint`: the script
# needs python3 >= 3.11 (tomllib), which the portability images lack.
# ---------------------------------------------------------------------------

# bats file_tags=lint

setup() {
	SITE="${BATS_TEST_TMPDIR}/site"
	mkdir -p "${SITE}"
	export JRX_SITE_BASE="file://${SITE}"
	export JRX_SITE_TIMEOUT=0 JRX_SITE_INTERVAL=0
}

# Serve VERSION for each runner the real bump config names.
serve() {
	printf '_VERSION="%s"\n' "$1" >"${SITE}/just-runit"
	printf "\$script:RunitVersion = '%s'\n" "$2" >"${SITE}/just-runit.ps1"
	mkdir -p "${SITE}/v1.2.3"
	cp "${SITE}/just-runit" "${SITE}/just-runit.ps1" "${SITE}/v1.2.3/"
}

@test 'passes once every runner on the site carries VERSION' {
	serve 1.2.3 1.2.3
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 \
		"${PROJECT_ROOT}/pyproject.toml"
	assert_success
	assert_output --partial 'live site serves 1.2.3: just-runit, just-runit.ps1'
}

@test 'fails when the release has no folder of its own yet' {
	serve 1.2.3 1.2.3
	rm -r "${SITE}/v1.2.3"
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 \
		"${PROJECT_ROOT}/pyproject.toml"
	assert_failure 1
	assert_output --partial 'old v1.2.3/just-runit, v1.2.3/just-runit.ps1'
}

@test 'fails naming the runner the site still serves old' {
	serve 1.2.3 1.2.2
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 \
		"${PROJECT_ROOT}/pyproject.toml"
	assert_failure 1
	assert_output --partial 'still serves an old just-runit.ps1'
	refute_output --partial 'old just-runit,'
}

@test 'fails when the bash runner is the stale one' {
	serve 1.2.2 1.2.3
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 \
		"${PROJECT_ROOT}/pyproject.toml"
	assert_failure 1
	assert_output --partial 'still serves an old just-runit'
}

@test 'fails when a runner is missing from the site' {
	serve 1.2.3 1.2.3
	rm "${SITE}/just-runit.ps1"
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 \
		"${PROJECT_ROOT}/pyproject.toml"
	assert_failure 1
}

@test 'the files checked come from the bump config, not a list' {
	cfg="${BATS_TEST_TMPDIR}/pyproject.toml"
	cat >"${cfg}" <<-'EOF'
		[[tool.bumpversion.files]]
		filename = "src/just_runit/newrunner"
		search = "NEW={current_version}"
		[[tool.bumpversion.files]]
		filename = "bootstrap.toml"
		search = "version = \"{current_version}\""
	EOF
	echo 'NEW=1.2.2' >"${SITE}/newrunner"
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 "${cfg}"
	assert_failure 1
	assert_output --partial 'old newrunner'
	mkdir "${SITE}/v1.2.3"
	echo 'NEW=1.2.3' | tee "${SITE}/newrunner" >"${SITE}/v1.2.3/newrunner"
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 "${cfg}"
	assert_success
}

@test 'refuses a bump config that names no served file' {
	cfg="${BATS_TEST_TMPDIR}/pyproject.toml"
	printf '[tool.bumpversion]\ncurrent_version = "1.0.0"\n' >"${cfg}"
	run python3 -I "${PROJECT_ROOT}/scripts/wait-live-site.py" 1.2.3 "${cfg}"
	assert_failure 2
}

@test 'release-watch runs the site wait after the release checks' {
	run make -s -n -C "${PROJECT_ROOT}" release-watch VERSION=9.9.9
	assert_success
	[[ ${output} == *'scripts/release-watch.sh "9.9.9" && '*'scripts/wait-live-site.py "9.9.9"'* ]] ||
		fail "release-watch does not chain the site wait: ${output}"
}
