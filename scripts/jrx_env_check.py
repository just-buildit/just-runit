"""Fail on any JB_* name in just-runit's shipped scripts that is not the
fallback half of its JRX_* name (#14).

The JB_* environment names were renamed to JRX_*; the old ones are still
read, silently, when the new one is unset. A JB_NAME token is allowed in
exactly three shapes, on one line:

- bash:        ${JRX_NAME:-${JB_NAME...}  or  ${JRX_NAME-${JB_NAME...}
- PowerShell:  ... $env:JRX_NAME } else { $env:JB_NAME ...
- a dual write or a set-at-all test, which carries `jb-compat` and names
  JRX_NAME on the same line.

Anything else -- a read with no JRX_ first, a help line, a message -- is
reported as FILE:LINE, and so is a JRX_ name that falls back to itself. With --list it prints the files it read, so a test can
prove the scan was not empty.

Usage: python3 scripts/jrx_env_check.py [--list] SRC_DIR
"""

import pathlib
import re
import sys

TOK = re.compile(r"(?<![A-Za-z0-9_])JB_([A-Z0-9_]+)")
# A fallback converted twice: ${JRX_NAME:-${JRX_NAME:-${JB_NAME}}}.
TWICE = re.compile(r"\$\{JRX_([A-Z0-9_]+):?-\$\{JRX_\1(?![A-Z0-9_])")
SHAPES = [
    re.compile(r"\$\{JRX_([A-Z0-9_]+):?-\$\{(JB_)\1(?![A-Z0-9_])"),
    re.compile(r"\$env:JRX_([A-Z0-9_]+) \} else \{ \$env:(JB_)\1(?![A-Z0-9_])"),
]


def bad_tokens(line: str) -> list[str]:
    """Return the JB_ names on LINE that are not in an allowed shape."""
    allowed = {m.start(2) for s in SHAPES for m in s.finditer(line)}
    bad = []
    for m in TOK.finditer(line):
        name = m.group(1)
        if m.start() in allowed:
            continue
        if "jb-compat" in line and re.search(rf"JRX_{name}(?![A-Z0-9_])", line):
            continue
        bad.append(name)
    return bad


def main() -> int:
    args = sys.argv[1:]
    listing = args[:1] == ["--list"]
    if listing:
        args = args[1:]
    src = pathlib.Path(args[0])
    files = sorted(p for p in src.iterdir() if p.is_file() and p.suffix != ".py")
    if listing:
        print("\n".join(p.name for p in files))
        return 0
    found = 0
    for p in files:
        for n, line in enumerate(p.read_text().split("\n"), 1):
            for name in bad_tokens(line):
                found += 1
                print(f"{p.name}:{n}: JB_{name} without JRX_{name} first")
            for m in TWICE.finditer(line):
                found += 1
                print(f"{p.name}:{n}: JRX_{m.group(1)} falls back to itself")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
