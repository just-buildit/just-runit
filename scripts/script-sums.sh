#!/usr/bin/env bash
# ############################################################################
# script-sums.sh -- repo gate, not a shipped library.                        #
# ############################################################################
# The runners carry the SHA-256 of every script they are released with, and
# run none that differs: just-runit's _JBS_SUMS lists every *.sh and *.ps1,
# just-runit.ps1's $JbsSums the *.ps1. This writes both tables, between their
# `script-sums: begin` and `end` lines, and checks them.
#
# The runners are in neither table: a file cannot hold its own hash, and a
# version bump, which rewrites both, must not change a table.
#
# Usage: script-sums.sh --check | --write [DIR]
#   DIR   the folder with the scripts and the runners (default
#         src/just_runit). Tests point it at a folder of their own.
#
# Exit status: 0 the tables are right (or were written), 1 one is stale,
# 2 bad usage or a runner without its markers.
# ############################################################################
set -euo pipefail

mode="${1:-}"
dir="${2:-$(dirname "${BASH_SOURCE[0]}")/../src/just_runit}"
[[ ${mode} == --check || ${mode} == --write ]] || {
	echo 'usage: script-sums.sh --check | --write [DIR]' >&2
	exit 2
}

_sha256() {
	if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

# _table FILE -- the lines that belong between FILE's markers. The glob's
# order is the C locale's, so the table is the same on every machine.
_table() (
	export LC_ALL=C
	cd "${dir}"
	files=()
	shopt -s nullglob
	if [[ $1 == *.ps1 ]]; then candidates=(*.ps1); else candidates=(*.ps1 *.sh); fi
	for f in "${candidates[@]}"; do
		[[ ${f} == just-runit.ps1 ]] || files+=("${f}")
	done
	((${#files[@]})) || {
		echo "script-sums: no scripts in ${dir}" >&2
		exit 2
	}
	if [[ $1 == *.ps1 ]]; then
		# shellcheck disable=SC2016  # PowerShell's variable, not bash's
		echo '$script:JbsSums = @{'
		_sha256 "${files[@]}" | sed -E "s/^([0-9a-f]{64}) [ *](.*)$/    '\2' = '\1'/"
		echo '}'
	else
		sums="$(_sha256 "${files[@]}" | sed -E 's/^([0-9a-f]{64}) [ *]/\1  /')"
		printf "_JBS_SUMS='%s'\n" "${sums}"
	fi
)

rc=0
for runner in just-runit just-runit.ps1; do
	file="${dir}/${runner}"
	[[ -f ${file} ]] || continue
	[[ $(grep -c '^# script-sums: \(begin\|end\)$' "${file}") == 2 ]] || {
		echo "script-sums: ${file} needs one 'script-sums: begin' and one 'end' line" >&2
		exit 2
	}
	table="$(_table "${runner}")"
	new="$(
		in=0
		while IFS= read -r line || [[ -n ${line} ]]; do
			[[ ${line} != '# script-sums: end' ]] || in=0
			((in)) || printf '%s\n' "${line}"
			[[ ${line} != '# script-sums: begin' ]] || {
				in=1
				printf '%s\n' "${table}"
			}
		done <"${file}"
	)"
	[[ ${new} != "$(<"${file}")" ]] || continue
	if [[ ${mode} == --write ]]; then
		printf '%s\n' "${new}" >"${file}"
		echo "script-sums: wrote ${file}"
	else
		echo "script-sums: ${file} does not match the scripts beside it; run: make script-sums" >&2
		rc=1
	fi
done
exit "${rc}"
