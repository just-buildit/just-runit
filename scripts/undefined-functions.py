#!/usr/bin/env python3
"""Find calls to a shell function that nothing defines.

``setup-system.sh`` called ``_on_native_windows``, which no file defined
(#84). The shell answers 127, which an ``if`` reads as "no", so the branch was
dead and every run printed "command not found". shellcheck does not report it.

The rule rests on this repository's convention: a function of its own that is
not a command starts with ``_``. So every ``_name`` where a command can stand
-- at the start of a line, or behind ``if``, ``!``, ``&&``, ``$(`` and the
like -- must be defined as ``_name()`` in one of the files read. All files are
read together, because the scripts source each other. Comments are left out.

Usage::

    python3 scripts/undefined-functions.py FILE...

Exit 0 with the number of calls read, 1 with ``file:line: name`` for each
call that has no definition, and 1 when no call was read at all.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

DEFINED = re.compile(r"^\s*(?:function\s+)?(_\w+)\s*\(\)", re.M)
#: A name where a command can stand, and not an assignment, a definition, a
#: `case` pattern or an array element's index.
CALLED = re.compile(
    r"(?:^|[;&|({`]|\$\(|(?<![\w-])(?:if|elif|then|else|do|while|until|!))"
    r"\s*(_[a-z]\w*)(?=$|[\s;&|)`])(?!\s*\(\))(?!\s*\)\s)"
)
COMMENT = re.compile(r"(?:^|(?<=\s))#.*$")
#: In `(( ... ))` a bare name is a variable.
ARITHMETIC = re.compile(r"\(\(.*?\)\)")


def calls(text: str) -> list[tuple[int, str]]:
    """Every ``(line number, name)`` called in a script's text.

    Examples
    --------
    >>> calls("if _a; then _b x; fi  # _c\\n_d=1\\n_e() {\\n")
    [(1, '_a'), (1, '_b')]
    >>> calls('x="$(_f)" && ! _g')
    [(1, '_f'), (1, '_g')]
    >>> calls("for ((_i = 0; _i < 3; _i++)); do _f; done")
    [(1, '_f')]
    """
    return [
        (number, name)
        for number, line in enumerate(text.splitlines(), 1)
        for name in CALLED.findall(ARITHMETIC.sub("", COMMENT.sub("", line)))
    ]


def main(argv: list[str]) -> int:
    texts = {path: Path(path).read_text(encoding="utf-8") for path in argv}
    defined = {n for text in texts.values() for n in DEFINED.findall(text)}
    count = 0
    bad = []
    for path, text in texts.items():
        for number, name in calls(text):
            count += 1
            if name not in defined:
                bad.append(f"{path}:{number}: {name} is defined nowhere")
    print("\n".join([*bad, f"undefined-functions: {count} calls read"]))
    return 1 if bad or not count else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
