<!-- START FRONTMATTER - USER CONTENT BELOW -->

[![CI](https://github.com/just-buildit/just-bashit/actions/workflows/ci.yml/badge.svg)](https://github.com/just-buildit/just-bashit/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/endpoint?url=https://just-buildit.github.io/just-bashit/coverage-badge.json)](https://just-buildit.github.io/just-bashit/coverage/)
[![shellcheck](https://img.shields.io/badge/shellcheck-enabled-brightgreen)](https://www.shellcheck.net/)
[![shfmt](https://img.shields.io/badge/shfmt-conformant-blue)](https://github.com/mvdan/sh#shfmt)
[![bats](https://img.shields.io/badge/tested%20with-bats-brightgreen)](https://github.com/bats-core/bats-core)
[![pre-commit](https://img.shields.io/badge/pre--commit-enabled-brightgreen?logo=pre-commit)](https://github.com/pre-commit/pre-commit)

[Coverage Report](https://just-buildit.github.io/just-bashit/coverage/) · [Test Report](https://just-buildit.github.io/just-bashit/test-report/)

<!-- END FRONMATTER - BEGIN USER CONTENT -->

# just-runit

**The commands you look up and have to re-type on every machine.**

Setting it up, getting new projects running, managing secrets securely —
done reliably and repeatably, on any platform: Windows (native PowerShell,
no bash), Linux, macOS and WSL.

**Windows**

```powershell
irm https://just-buildit.github.io/get-jb.ps1 | iex
```

**Linux, macOS, WSL** (only `bash` and `curl` needed)

```bash
. <(curl -sSL https://just-buildit.github.io/get-jb.sh)
```

That gives you `jbx`. Everything below is one `jbx` command away.

## Set up a machine

A fresh box to a working one: packages, compiler, shell config, ssh key, git
defaults, uv, PowerShell, Claude Code. Read the plan first; take all of it or
only the parts you name.

```bash
jbx setup-system --dry-run          # the plan; nothing changes
jbx setup-system                    # all of it
jbx setup-system -s shell,ssh,git   # only these
```

On Windows it is the same command with PowerShell flags
(`jbx setup-system -DryRun`, `-Steps ssh,git`).
[Every step](https://just-buildit.github.io/just-bashit/setup-system/) ·
[Setting up a new machine](https://just-buildit.github.io/just-bashit/guides/new-machine/)

## Get a project running

A repo declares what it needs before its own tooling can run — system
packages, and the tools it fetches — in one
[`bootstrap.toml`](https://just-buildit.github.io/just-bashit/bootstrap-toml/).
One command installs it, with whichever package manager the machine has
(apt, pacman, dnf, apk, brew, winget):

```bash
cd my-project
jbx install-deps -n   # what it would install
jbx install-deps      # install it
```

Then ask the repo how to run its own commands, instead of copying them from
its README into yours (Linux, macOS, WSL):

```bash
jbx make-run mk-var -C ~/doppler DOCS_BUILD_CMD   # what the Makefile says
jbx make-run mk-run -C ~/doppler docs             # run it, whatever it is
```

## Manage secrets securely

A token in a plaintext file, or exported from a shell profile to every
process, is one `cat` from leaking. `jbx secret` keeps it encrypted (gpg,
age or systemd-creds; on Windows also DPAPI, no key file at all) and hands
it to the one command that needs it:

```bash
jbx secret set GH_TOKEN                               # typed at a no-echo prompt
jbx secret run GH_TOKEN=GITHUB_TOKEN -- gh auth status
jbx secret list                                       # names, never values
```

[All of `secret`](https://just-buildit.github.io/just-bashit/just-runit/#just-runit-secret)

## Reliably and repeatably

- **Plans before changes.** `setup-system --dry-run` and
    `install-deps -n` print exactly what would happen.
- **Only what is missing.** A git setting you already have, an ssh key you
    already own, a package already installed: left alone. Run it again on the
    same machine and nothing changes.
- **The same everywhere.** One `bootstrap.toml`, one command, whichever OS
    and package manager.
- **Pinned and checked.** A script can be pinned to a tag
    (`gh:user/repo/tool.sh@v2.1.0`) and verified by hash before it runs
    (`-k sha256:…`).
- **Tested.** shellcheck-clean, shfmt-formatted, 900+ bats tests on
    Debian, Arch, Fedora, Alpine and macOS, and a native PowerShell suite on
    Windows (pwsh 7 and Windows PowerShell 5.1), on every change. macOS
    verification status:
    [#272](https://github.com/just-buildit/just-bashit/issues/272).

## Under the hood: every command is a script

`jbx` fetches a script by name or URL, runs it (or one function in it), and
keeps nothing on `PATH` — `uvx`, for scripts. That is why your own scripts
work exactly like the built-in ones:

```bash
jbx https://example.com/tool.sh setup         # any URL
jbx gh:user/repo/tool.sh@v2.1.0 setup         # a file in a repo, at a tag
just-runit ns add work https://work.example/scripts
jbx work:deploy                               # your own namespace
```

> **You are responsible for what you run.** `jbx` executes the code at the
> URL you give it, with no review or sandbox. Inspect a script before you
> run it.

[How `jbx` works](https://just-buildit.github.io/just-bashit/just-runit/)

## Install as a Python tool

```bash
uv tool install just-bashit   # or: pip install just-bashit
```

puts `jb`, `jbx` and `jb-inspect` on `PATH`. Nothing needs installing to
*use* a script: `jbx` fetches on demand.

## Build your own

The shell libraries the commands are built from (`datetime`, `logging`,
`pkg`, `toml`, `make-run`, …) and templates for new scripts are documented
under [Libraries](https://just-buildit.github.io/just-bashit/) and
[Templates](https://just-buildit.github.io/just-bashit/templates/).

## Authors

Matthew T. Hunter, Ph.D. and Claude Code et al. (AI Assistance)
