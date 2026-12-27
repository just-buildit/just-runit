#!/usr/bin/env bats
# bats file_tags=lint
# The JB_* environment names became JRX_* (#14), and the help users read
# names jrx, not the deprecated jbx. Three guards:
#
# 1. scripts/jrx_env_check.py: in the shipped scripts, every JB_ name is the
#    fallback half of its JRX_ name, or a `jb-compat` dual write. A plain
#    JB_ read, help line or message fails it.
# 2. The README and docs name no JB_ variable (the changelog is history).
# 3. The help every command prints, bash and PowerShell, names no jbx and
#    no JB_ variable -- checked on the output, not the source.

# shellcheck disable=SC2154  # PROJECT_ROOT is set by common-setup
load 'test_helper/common-setup'

setup() {
	_common_setup
	SRC="${PROJECT_ROOT}/src/just_runit"
	CHECK="${PROJECT_ROOT}/scripts/jrx_env_check.py"
}

OLD='(^|[^A-Za-z0-9_])(jbx|JB_[A-Z][A-Z0-9_]*)([^A-Za-z0-9_-]|$)'

@test "jrx names: the source scan reads the shipped scripts" {
	run python3 -I "${CHECK}" --list "${SRC}"
	assert_success
	assert_line just-runit
	assert_line pkg.sh
	assert_line pkg.ps1
}

@test "jrx names: every JB_ in the scripts falls back from its JRX_ name" {
	run python3 -I "${CHECK}" "${SRC}"
	assert_success
	assert_output ''
}

@test "jrx names: the README and docs name no JB_ variable" {
	local bad
	bad="$(grep -rnE '(^|[^A-Za-z0-9_])JB_[A-Z]' "${PROJECT_ROOT}/README.md" "${PROJECT_ROOT}/docs" \
		--include='*.md' --include='*.txt' | grep -v '/docs/changelog.md:' || :)"
	[[ -z ${bad} ]] || fail "write JRX_ in the docs:"$'\n'"${bad}"
}

@test "jrx names: no get-jb installer address outside the profile markers" {
	local bad
	bad="$(grep -rnE 'get-jb\.(sh|ps1)' "${PROJECT_ROOT}/README.md" "${PROJECT_ROOT}/docs" "${SRC}" \
		--include='*.md' --include='*.sh' --include='*.ps1' --include='just-runit' |
		grep -v '/docs/changelog.md:' | grep -vE "^[^:]*/get-jrx\.ps1:[0-9]+:.JbOldBlock" || :)"
	[[ -z ${bad} ]] || fail "write get-jrx:"$'\n'"${bad}"
}

# What the docs may still say: the old namespace, which works, and links to
# just-bashit's own issues. A path or a marker by that name is out of date.
@test "jrx names: the README and docs name no just-bashit path or marker" {
	local bad
	bad="$(grep -rn 'just-bashit' "${PROJECT_ROOT}/README.md" "${PROJECT_ROOT}/docs" --include='*.md' --include='*.txt' |
		grep -v '/docs/changelog.md:' |
		grep -vE '.just-bashit:.|just-buildit/just-bashit/issues/|Up to 0\.25 ' || :)"
	[[ -z ${bad} ]] || fail "write just-runit in the docs:"$'\n'"${bad}"
}

# The old markers must stay known: they find an existing install's block.
@test "jrx names: get-jrx.ps1 knows the profile markers earlier installs wrote" {
	run grep -cE "^\\\$JbOldBlock(Begin|End) = '# (>>>|<<<) just-bashit get-jb\.ps1 (>>>|<<<)'\$" "${SRC}/get-jrx.ps1"
	assert_output 2
}

# _help NAME CMD... -- append CMD's help to ${HELP}; it must print some.
# Not run in a $(...): a fail there would end only the subshell.
_help() {
	local name=$1 before
	shift
	before=$(wc -c <"${HELP}")
	"$@" >>"${HELP}" 2>&1 || :
	(($(wc -c <"${HELP}") > before)) || fail "${name}: printed no help"
}

@test "jrx names: bash help names no jbx and no JB_ variable" {
	export HOME="${BATS_TEST_TMPDIR}" XDG_CONFIG_HOME="${BATS_TEST_TMPDIR}/c"
	HELP="${BATS_TEST_TMPDIR}/help"
	: >"${HELP}"
	ln -s "${SRC}/just-runit" "${BATS_TEST_TMPDIR}/jrx"
	local s
	_help just-runit "${SRC}/just-runit" -h
	_help jrx "${BATS_TEST_TMPDIR}/jrx" -h
	for s in secret cache install ns; do
		_help "just-runit ${s}" "${SRC}/just-runit" "${s}" -h
	done
	for s in setup-system install-deps inspect ssh-to-windows runner-host update-path; do
		_help "${s}" bash "${SRC}/${s}.sh" -h
	done
	run grep -nE "${OLD}" "${HELP}"
	assert_failure 1
}

@test "jrx names: PowerShell help names no jbx and no JB_ variable" {
	command -v pwsh >/dev/null || fail "pwsh is required to read the PowerShell help"
	HELP="${BATS_TEST_TMPDIR}/help"
	: >"${HELP}"
	local f n=0
	for f in "${SRC}"/*.ps1; do
		_help "${f##*/}" pwsh -NoProfile -Command "Get-Help '${f}' -Full | Out-String -Width 200"
		n=$((n + 1))
	done
	((n >= 8)) || fail "read the help of only ${n} PowerShell scripts"
	run grep -nE "${OLD}" "${HELP}"
	assert_failure 1
}
