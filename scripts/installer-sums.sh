#!/usr/bin/env bash
# ############################################################################
# installer-sums.sh -- repo gate, not a shipped library.                     #
# ############################################################################
# Nothing can check the installer for the person who runs it, so the docs
# show its SHA-256 and how to read it first. This writes that text,
# includes/installer-sums.md, and checks it. docs/index.md includes the
# file; the README links to it, because GitHub is a second place to read the
# hashes: the site serves the installer too.
#
# The hashes are of the RELEASE pyproject.toml names, not of the scripts in
# the working tree: the docs deploy from every push to main, and a script
# edited since the release is not the one its folder on the site serves. The
# release's tag is the source. On a release branch there is no tag yet, and
# there the working tree is what will be released.
#
# Usage: installer-sums.sh --check | --write
#
# Exit status: 0 the file is right (or was written), 1 it is stale, 2 bad
# usage, or the tag could not be looked up.
# ############################################################################
set -euo pipefail

mode="${1:-}"
[[ ${mode} == --check || ${mode} == --write ]] || {
	echo 'usage: installer-sums.sh --check | --write' >&2
	exit 2
}
cd "$(dirname "${BASH_SOURCE[0]}")/.."
out=includes/installer-sums.md

ver="$(sed -n 's/^current_version = "\(.*\)"$/\1/p' pyproject.toml)"
[[ -n ${ver} ]] || {
	echo 'installer-sums: no current_version in pyproject.toml' >&2
	exit 2
}

# rev -- the commit to read, or empty for the working tree. A CI checkout has
# no tags, so a tag that is not here is asked for; only "origin has no such
# tag" (2) means unreleased. Any other failure is not an answer.
rev=''
if git rev-parse -q --verify "refs/tags/v${ver}^{commit}" >/dev/null; then
	rev="refs/tags/v${ver}"
else
	rc=0
	git ls-remote --exit-code origin "refs/tags/v${ver}" >/dev/null || rc=$?
	case ${rc} in
	0)
		git fetch -q --depth 1 origin "refs/tags/v${ver}"
		rev="$(git rev-parse FETCH_HEAD)"
		;;
	2) ;;
	*)
		echo "installer-sums: could not ask origin for tag v${ver}" >&2
		exit 2
		;;
	esac
fi

# _sum FILE -- the SHA-256 of a script in that release.
_sum() {
	local tool=(sha256sum) line
	command -v sha256sum >/dev/null 2>&1 || tool=(shasum -a 256)
	if [[ -n ${rev} ]]; then
		line="$(git show "${rev}:src/just_runit/$1" | "${tool[@]}")"
	else
		line="$("${tool[@]}" <"src/just_runit/$1")"
	fi
	printf '%s' "${line%% *}"
}

sh="$(_sum get-jrx.sh)"
ps1="$(_sum get-jrx.ps1)"
run_sh="$(_sum just-runit)"
run_ps1="$(_sum just-runit.ps1)"
site="https://just-buildit.github.io/jbs/v${ver}"
src="https://github.com/just-buildit/just-runit/blob/v${ver}/src/just_runit"

new="$(
	cat <<EOF
<!-- Written by make installer-sums. Do not edit. -->

**Windows (native)**

\`\`\`powershell
irm ${site}/get-jrx.ps1 -OutFile get-jrx.ps1
notepad get-jrx.ps1                     # read it
(Get-FileHash get-jrx.ps1).Hash -eq \`
  '${ps1}'
# Only if that said True. It installs the jrx with this hash, or nothing:
\$env:JRX_VERSION = '${ver}'
\$env:JRX_SHA256 = \`
  '${run_ps1}'
Get-Content -Raw get-jrx.ps1 | iex
Remove-Item Env:JRX_VERSION, Env:JRX_SHA256
\`\`\`

**Linux, macOS, WSL**

\`\`\`bash
curl -sSfO ${site}/get-jrx.sh
less get-jrx.sh                         # read it
echo '${sh}  get-jrx.sh' |
  sha256sum -c                          # macOS: shasum -a 256 -c
# Only if that said OK. It installs the jrx with this hash, or nothing:
JRX_VERSION=${ver} \\
JRX_SHA256=${run_sh} \\
  . ./get-jrx.sh
\`\`\`

**SHA-256, v${ver}**

\`\`\`text
${ps1}  get-jrx.ps1
${sh}  get-jrx.sh
${run_ps1}  just-runit.ps1
${run_sh}  just-runit
\`\`\`

Source on GitHub: [get-jrx.ps1](${src}/get-jrx.ps1),
[get-jrx.sh](${src}/get-jrx.sh),
[just-runit.ps1](${src}/just-runit.ps1),
[just-runit](${src}/just-runit).

The last two are jrx itself, which the installer downloads. To check yours
later, hash the installed file: \`~/.local/bin/just-runit\`, or
\`%LOCALAPPDATA%\just-runit\just-runit.ps1\` on Windows.
EOF
)"

if [[ ${mode} == --write ]]; then
	mkdir -p "${out%/*}"
	printf '%s\n' "${new}" >"${out}"
	echo "installer-sums: wrote ${out} for v${ver}"
elif [[ ! -f ${out} || ${new} != "$(<"${out}")" ]]; then
	echo "installer-sums: ${out} is not v${ver}'s; run: make installer-sums" >&2
	exit 1
fi
