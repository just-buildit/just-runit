#!/usr/bin/env bats
# bats file_tags=lint
# The commands the wheel installs, from pyproject.toml's [project.scripts]
# (#14). A lint gate: it reads metadata, and the distro images have no
# Python. `just-runit` must be one: the docs' `just-runit secret` needs it.
# `jb` must not be: it names the just-buildit build backend, and the docs
# say so. Every target must exist in _launcher.py, and so must every
# function the frozen just-bashit 0.19.0 shim points at, or its commands
# die with an ImportError on the next just-runit release.

# shellcheck disable=SC2154  # PROJECT_ROOT is set by common-setup
load 'test_helper/common-setup'

setup() {
	_common_setup
	python3 -c 'import tomllib' 2>/dev/null || fail "python3 >= 3.11 (tomllib) is required"
}

# _scripts -- NAME=TARGET for each [project.scripts] entry, sorted.
_scripts() {
	python3 -I - "${PROJECT_ROOT}/pyproject.toml" <<'PY'
import sys, tomllib
with open(sys.argv[1], "rb") as f:
    s = tomllib.load(f)["project"]["scripts"]
for k in sorted(s):
    print(f"{k}={s[k]}")
PY
}

@test "console scripts: just-runit, jrx and deprecated jbx are installed" {
	run _scripts
	assert_success
	assert_line 'just-runit=just_runit._launcher:just_runit'
	assert_line 'jrx=just_runit._launcher:jrx'
	assert_line 'jbx=just_runit._launcher:jbx'
}

@test "console scripts: each jrx-* command has its old jb-* name too" {
	local name
	run _scripts
	assert_success
	for name in inspect setup-system ssh-to-windows runner-host; do
		assert_line "jrx-${name}=just_runit._launcher:jb_${name//-/_}"
		assert_line "jb-${name}=just_runit._launcher:jb_${name//-/_}"
	done
}

@test "console scripts: jb is not installed" {
	run _scripts
	assert_success
	refute_line --regexp '^jb='
}

@test "console scripts: every target, and every shim target, is defined" {
	local fns name
	fns="$(grep -oE '^def [a-z_]+' "${PROJECT_ROOT}/src/just_runit/_launcher.py" | cut -c5-)"
	while IFS='=' read -r name target; do
		grep -qx "${target##*:}" <<<"${fns}" || fail "${name}: no ${target##*:} in _launcher.py"
	done < <(_scripts)
	# just-bashit 0.19.0's [project.scripts], frozen on PyPI.
	for name in jb jbx jb_inspect jb_setup_system jb_ssh_to_windows jb_runner_host; do
		grep -qx "${name}" <<<"${fns}" || fail "the just-bashit shim needs ${name} in _launcher.py"
	done
}
