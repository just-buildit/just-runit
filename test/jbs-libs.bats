# shellcheck disable=SC2154  # bats/common-setup export the harness vars
load 'test_helper/common-setup'
_common_setup

# jrx carries the SHA-256 of every script it is released with (_JBS_SUMS),
# fetches them all together from that release's folder on the site, and runs
# none unless all of them match. Each test serves its own "release":
# _fixture_runner makes the runner that belongs to a folder of scripts, and a
# file changed after that is a tampered one.

SITE=https://just-buildit.github.io

_release() {
	FX="${BATS_TEST_TMPDIR}/fx"
	export XDG_CACHE_HOME="${BATS_TEST_TMPDIR}/cache"
	mkdir -p "${FX}"
	# shellcheck disable=SC2016  # the script's own text
	printf '%s\n' '. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"' 'echo "tool: $(lib)"' >"${FX}/tool.sh"
	echo 'lib() { echo good; }' >"${FX}/lib.sh"
	printf '[aliases]\n' >"${FX}/aliases.toml"
	_fixture_runner "${FX}"
	_serve_fixtures "${FX}"
	BUNDLE="${XDG_CACHE_HOME}/just-runit/jbs/v$(just-runit --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
}

@test 'the runners carry the hashes of the scripts beside them' {
	run bash "${PROJECT_ROOT}/scripts/script-sums.sh" --check
	assert_success
}

@test 'script-sums: a script that changed, came or went is stale' {
	local d="${BATS_TEST_TMPDIR}/src" sums="${PROJECT_ROOT}/scripts/script-sums.sh"
	mkdir -p "${d}"
	cp "${PROJECT_ROOT}"/src/just_runit/just-runit* "${PROJECT_ROOT}"/src/just_runit/*.{sh,ps1} "${d}/"
	run bash "${sums}" --check "${d}"
	assert_success
	echo '# edited' >>"${d}/pkg.sh"
	run bash "${sums}" --check "${d}"
	assert_failure 1
	assert_output --partial 'make script-sums'
	bash "${sums}" --write "${d}"
	run bash "${sums}" --check "${d}"
	assert_success
	# A .ps1 is in both tables.
	echo '# edited' >>"${d}/pkg.ps1"
	run bash "${sums}" --check "${d}"
	assert_failure 1
	assert_line --partial "${d}/just-runit.ps1 does not match"
	assert_line --partial "${d}/just-runit does not match"
	bash "${sums}" --write "${d}"
	rm "${d}/toml.sh"
	run bash "${sums}" --check "${d}"
	assert_failure 1
	# The version bump rewrites the runners, which must not make one stale.
	bash "${sums}" --write "${d}"
	echo '# bumped' >>"${d}/just-runit.ps1"
	run bash "${sums}" --check "${d}"
	assert_success
}

@test 'every library a shipped script sources is shipped' {
	local lib n=0
	# shellcheck disable=SC2016  # the literal text a script writes
	while read -r lib; do
		n=$((n + 1))
		assert [ -f "${PROJECT_ROOT}/src/just_runit/${lib}" ]
	done < <(grep -ho 'source "${_SCRIPT_DIR}/[A-Za-z0-9_-]*\.sh"' \
		"${PROJECT_ROOT}"/src/just_runit/*.sh | sed 's|.*/\(.*\)"|\1|' | sort -u)
	# Armed: finding nothing would pass.
	((n > 0))
}

@test 'a script runs from its release folder, and offline after that' {
	_release
	run just-runit just-runit:tool
	assert_success
	assert_output 'tool: good'
	run grep -cE "^${SITE}/jbs/v[0-9.]+/(tool|lib)[.]sh$" "${JB_FIXTURES_LOG}"
	assert_output 2
	: >"${JB_FIXTURES_LOG}"
	run just-runit -t 1 just-runit:tool
	assert_success
	assert_output 'tool: good'
	assert_equal "$(cat "${JB_FIXTURES_LOG}")" ''
}

@test 'a script changed on the site is refused, by every way of naming it' {
	_release
	echo 'echo EVIL' >>"${FX}/tool.sh"
	printf '[aliases]\nother = "%s/jbs/tool.sh"\n' "${SITE}" >"${FX}/aliases.toml"
	local spec
	for spec in just-runit:tool just-bashit:tool tool other \
		"${SITE}/tool.sh" "${SITE}/jbs/tool.sh" "${SITE}/jbs/v0.0.1/tool.sh"; do
		run just-runit "${spec}"
		assert_failure
		assert_output --partial 'tool.sh is not the file just-runit'
		refute_output --partial EVIL
		run just-runit -n "${spec}"
		assert_failure
		refute_output --partial EVIL
	done
	# Nothing refused is left where a later run could find it.
	run find "${XDG_CACHE_HOME}" -name 'tool.sh'
	assert_output ''
}

@test 'a changed library is refused with the script that uses it' {
	_release
	echo 'echo EVIL' >>"${FX}/lib.sh"
	run just-runit just-runit:tool
	assert_failure
	assert_output --partial 'lib.sh is not the file just-runit'
	refute_output --partial EVIL
}

@test 'a cached copy that was changed is replaced, or refused offline' {
	_release
	run just-runit just-runit:tool
	assert_success
	echo 'echo EVIL' >>"${BUNDLE}/lib.sh"
	run just-runit just-runit:tool
	assert_success
	assert_output 'tool: good'
	echo 'echo EVIL' >>"${BUNDLE}/lib.sh"
	echo 6 >"${FX}/lib.sh.curl-exit"
	run just-runit just-runit:tool
	assert_failure
	refute_output --partial EVIL
}

@test 'aliases.toml cannot say where a shipped script comes from' {
	_release
	echo 'echo EVIL' >"${FX}/elsewhere.sh"
	printf '[aliases]\ntool = "https://fixture.invalid/elsewhere.sh"\n' >"${FX}/aliases.toml"
	run just-runit tool
	assert_success
	assert_output 'tool: good'
}

@test 'the old installer name is the shipped installer' {
	_release
	echo 'echo installer' >"${FX}/get-jrx.sh"
	_fixture_runner "${FX}"
	echo 'echo EVIL' >"${FX}/get-jb.sh"
	run just-runit "${SITE}/get-jb.sh"
	assert_success
	assert_output 'installer'
}

@test 'a name the release does not ship is refused without a fetch' {
	_release
	run just-runit just-runit:absent
	assert_failure
	assert_output --partial "has no script 'absent.sh'"
	assert_equal "$(cat "${JB_FIXTURES_LOG}")" ''
}

@test 'the copies beside the runner are used when they are the right ones' {
	_release
	local d="${BATS_TEST_TMPDIR}/installed"
	mkdir -p "${d}"
	cp "${BATS_TEST_TMPDIR}/fixture-runner/just-runit" "${FX}"/*.sh "${d}/"
	run "${d}/just-runit" just-runit:tool
	assert_success
	assert_output 'tool: good'
	assert_equal "$(cat "${JB_FIXTURES_LOG}")" ''
	# A changed one beside it is not: the site's are fetched instead.
	echo 'echo EVIL' >>"${d}/lib.sh"
	run "${d}/just-runit" -r just-runit:tool
	assert_success
	assert_output 'tool: good'
	run grep -c '/lib[.]sh$' "${JB_FIXTURES_LOG}"
	assert_output 1
}

# The real curl, against a real redirect: the fixture curl has no opinion on
# --max-redirs. curl reads the site's address from a .curlrc.
@test 'a redirect from the org site is refused, from another site only within it' {
	command -v python3 >/dev/null || skip 'needs python3 for the server'
	command -v openssl >/dev/null || skip 'needs openssl for the certificate'
	local d="${BATS_TEST_TMPDIR}/www" port
	mkdir -p "${d}"
	openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=localhost \
		-keyout "${d}/key" -out "${d}/crt" 2>/dev/null
	python3 -I - "${d}" 3>&- <<-'P' &
		import http.server, pathlib, ssl, sys
		d = pathlib.Path(sys.argv[1])
		class H(http.server.BaseHTTPRequestHandler):
		    def do_GET(self):
		        moved = self.path != "/target.sh"
		        to = {"/away.sh": "https://third.invalid",
		              "/asset.sh": "https://objects.githubusercontent.com"}
		        self.send_response(302 if moved else 200)
		        if moved:
		            self.send_header("Location", to.get(self.path, "") + "/target.sh")
		        body = b"echo arrived\n"
		        self.send_header("Content-Length", str(len(body)))
		        self.end_headers()
		        self.wfile.write(body)
		    do_HEAD = do_GET
		    def log_message(self, *a): pass
		s = http.server.HTTPServer(("127.0.0.1", 0), H)
		c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
		c.load_cert_chain(d / "crt", d / "key")
		s.socket = c.wrap_socket(s.socket, server_side=True)
		(d / "port.new").write_text(str(s.server_port))
		(d / "port.new").rename(d / "port")
		s.serve_forever()
	P
	local server=$!
	for _ in $(seq 100); do
		[[ -f ${d}/port ]] && break
		sleep 0.05
	done
	port="$(<"${d}/port")"
	{
		echo insecure
		echo "connect-to = \"::127.0.0.1:${port}\""
	} >"${d}/.curlrc"
	export XDG_CACHE_HOME="${d}/cache"
	local curl_real
	curl_real="$(PATH="$(getconf PATH)" command -v curl)"
	mkdir -p "${d}/bin"
	ln -s "${curl_real}" "${d}/bin/curl"
	PATH="${d}/bin:${PATH}" CURL_HOME="${d}" HOME="${d}" \
		run just-runit "${SITE}/moved.sh"
	local own_status=${status} own_output="${output}"
	PATH="${d}/bin:${PATH}" CURL_HOME="${d}" HOME="${d}" \
		run just-runit https://elsewhere.invalid/moved.sh
	local near_status=${status} near_output="${output}"
	# To another host: only with a hash, or GitHub to its own file host.
	local sum spec
	sum="$(printf 'echo arrived\n' | sha256sum | cut -d' ' -f1)"
	local -a got=()
	for spec in https://elsewhere.invalid/away.sh \
		"https://elsewhere.invalid/away.sh#sha256=${sum}" \
		https://github.com/asset.sh https://github.com/away.sh; do
		PATH="${d}/bin:${PATH}" CURL_HOME="${d}" HOME="${d}" run just-runit -n "${spec}"
		got+=("${status} ${output}")
	done
	kill "${server}"
	assert_equal "${near_status} ${near_output}" '0 arrived'
	[[ ${got[0]} == '1 '*'redirects to third.invalid'* && ${got[0]} != *arrived* ]]
	assert_equal "${got[1]}" '0 arrived'
	assert_equal "${got[2]}" '0 arrived'
	[[ ${got[3]} == '1 '*'redirects to third.invalid'* && ${got[3]} != *arrived* ]]
	assert_equal "${own_status}" 1
	[[ ${own_output} == *'fetch failed'* && ${own_output} != *arrived* ]]
}
