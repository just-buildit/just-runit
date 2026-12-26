"""Wait until the live site serves VERSION of every runner the bump writes.

``make ship`` used to call a release done once PyPI and the GitHub Release
carried it. The installers (``get-jrx.sh``/``get-jrx.ps1``) download the
runners from the site instead, and the site's mirror PR merges itself only
after its own CI, minutes later. v0.21.0 was reported "SHIPPED + VERIFIED"
while the site still served 0.20.0, so a re-run installer "upgraded" to the
old version.

What is checked is DERIVED, not listed: every ``[[tool.bumpversion.files]]``
entry under ``src/just_runit/`` is a file the mirror serves at
``<base>/<basename>``, and its ``search`` pattern with ``{current_version}``
set to VERSION is the line that proves the live copy is the new one. A
runner that gains a version line in the bump config is checked with no
change here.

Each is looked for twice: under the base, where the installers read it, and
in the release's own folder, ``<base>/v<VERSION>/``, where that release's
jrx reads its scripts. The mirror writes both in one commit.

Each fetch carries a throwaway query string, so a CDN copy cached before
the deploy cannot answer for the new one.

Usage: python3 -I scripts/wait-live-site.py VERSION [PYPROJECT]

Environment
-----------
JRX_SITE_BASE        base URL the runners are served under
                     (default https://just-buildit.github.io/jbs). A
                     ``file://`` base works, which is how the tests serve
                     the site.
JRX_SITE_TIMEOUT     seconds to keep trying (default 1800).
JRX_SITE_INTERVAL    seconds between rounds (default 30).

Exit status is 0 once every file carries VERSION, 1 on timeout (naming each
file still stale), 2 on bad usage or when the bump config names no file to
check.

Examples
--------
>>> import pathlib, tempfile
>>> d = pathlib.Path(tempfile.mkdtemp())
>>> _ = (d / "pyproject.toml").write_text(
...     '[[tool.bumpversion.files]]\\n'
...     'filename = "src/just_runit/r"\\n'
...     'search = "V={current_version}"\\n')
>>> targets(d / "pyproject.toml", "1.2.3")
[('r', 'V=1.2.3'), ('v1.2.3/r', 'V=1.2.3')]
"""

import os
import pathlib
import sys
import time
import tomllib
import urllib.request
import uuid

SERVED = "src/just_runit/"
DEFAULT_BASE = "https://just-buildit.github.io/jbs"


def targets(pyproject: pathlib.Path, version: str) -> list[tuple[str, str]]:
    """Return (served name, expected line) for each bumped runner.

    Only files under ``src/just_runit/`` are served; pyproject.toml and
    bootstrap.toml carry the version too but are not on the site.
    """
    cfg = tomllib.loads(pyproject.read_text())
    files = cfg.get("tool", {}).get("bumpversion", {}).get("files", [])
    out = []
    for f in files:
        name = f.get("filename", "")
        if name.startswith(SERVED):
            search = f.get("search", "{current_version}")
            out.append((name[len(SERVED):],
                        search.replace("{current_version}", version)))
    return out + [(f"v{version}/{n}", line) for n, line in out]


def fetch(url: str) -> str:
    """Return the body at url, or "" when it cannot be read yet."""
    if url.startswith("http"):
        url += f"?v={uuid.uuid4().hex}"
    try:
        with urllib.request.urlopen(url, timeout=30) as r:
            return r.read().decode("utf-8", "replace")
    except OSError:
        return ""


def stale(base: str, want: list[tuple[str, str]]) -> list[str]:
    """Names whose live copy does not contain its expected line."""
    return [n for n, line in want if line not in fetch(f"{base}/{n}")]


def main(argv: list[str]) -> int:
    if len(argv) not in (2, 3):
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        return 2
    version = argv[1]
    pyproject = pathlib.Path(argv[2] if len(argv) == 3 else "pyproject.toml")
    want = targets(pyproject, version)
    if not want:
        print(f"wait-live-site: no {SERVED} file in {pyproject}'s bump "
              "config; nothing proves the site", file=sys.stderr)
        return 2
    base = os.environ.get("JRX_SITE_BASE", DEFAULT_BASE).rstrip("/")
    timeout = float(os.environ.get("JRX_SITE_TIMEOUT", "1800"))
    interval = float(os.environ.get("JRX_SITE_INTERVAL", "30"))
    names = ", ".join(n for n, _ in want)
    print(f"  waiting for {base} to serve {version} ({names})…")
    deadline = time.monotonic() + timeout
    while True:
        left = stale(base, want)
        if not left:
            print(f"  - live site serves {version}: {names}")
            return 0
        if time.monotonic() >= deadline:
            print(f"::error:: after {timeout:.0f}s {base} still serves an "
                  f"old {', '.join(left)}; is the mirror PR merged?",
                  file=sys.stderr)
            return 1
        time.sleep(interval)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
