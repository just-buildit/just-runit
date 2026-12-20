---
title: ""
hide:
  - title
---

<p class="jb-wordmark"><img src="assets/logo-wordmark.svg" alt="just-runit"></p>

<p class="jb-tagline">The commands you look up and have to re-type on every machine.</p>

<p class="jb-lede">Setting it up, getting new projects running, managing
secrets securely — done reliably and repeatably, on any platform.</p>

=== "Windows (native)"

    ```powershell
    irm https://just-buildit.github.io/get-jb.ps1 | iex   # jbx, as a PowerShell function
    ```

=== "Linux, macOS, WSL"

    ```bash
    . <(curl -sSL https://just-buildit.github.io/get-jb.sh)   # jbx, in this shell
    ```

<div class="jb-cards">
  <div class="jb-card">
    <h3>Set up a machine</h3>
    <p>Packages, compiler, shell config, ssh key, git defaults, uv,
    PowerShell, Claude Code. Read the plan first, take only the parts you
    name, and run it again safely: what you already have is left alone.</p>
    <a href="setup-system/">setup-system &rarr;</a>
  </div>
  <div class="jb-card">
    <h3>Get a project running</h3>
    <p>One <code>bootstrap.toml</code> says what a repo needs; one command
    installs it with whichever package manager the machine has. Then ask
    the repo how to run its own commands instead of copying them.</p>
    <a href="install-deps/">install-deps &rarr;</a>
  </div>
  <div class="jb-card">
    <h3>Manage secrets securely</h3>
    <p>Tokens encrypted with gpg, age, systemd-creds or Windows DPAPI, and
    handed only to the one command that needs them: never a plaintext file,
    never exported to every process.</p>
    <a href="just-runit/#just-runit-secret">secret &rarr;</a>
  </div>
</div>

[![CI](https://github.com/just-buildit/just-bashit/actions/workflows/ci.yml/badge.svg)](https://github.com/just-buildit/just-bashit/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/endpoint?url=https://just-buildit.github.io/just-bashit/coverage-badge.json)](https://just-buildit.github.io/just-bashit/coverage/)
[![shellcheck](https://img.shields.io/badge/shellcheck-enabled-brightgreen)](https://www.shellcheck.net/)
[![shfmt](https://img.shields.io/badge/shfmt-conformant-blue)](https://github.com/mvdan/sh#shfmt)
[![bats](https://img.shields.io/badge/tested%20with-bats-brightgreen)](https://github.com/bats-core/bats-core)
[![pre-commit](https://img.shields.io/badge/pre--commit-enabled-brightgreen?logo=pre-commit)](https://github.com/pre-commit/pre-commit)
[![GitHub release](https://img.shields.io/github/v/release/just-buildit/just-bashit)](https://github.com/just-buildit/just-bashit/releases)

[Coverage Report](https://just-buildit.github.io/just-bashit/coverage/) · [Test Report](https://just-buildit.github.io/just-bashit/test-report/)

## Set up a machine

Read the plan before anything changes, then take the lot or only the parts
you name:

=== "Windows (native)"

    ```powershell
    jbx setup-system -DryRun          # the plan, no changes
    jbx setup-system                  # all of it
    jbx setup-system -Steps ssh,git   # only these
    ```

=== "Linux, macOS, WSL"

    ```bash
    jbx setup-system --dry-run         # the plan, no changes
    jbx setup-system                   # all of it
    jbx setup-system -s shell,ssh,git  # only these
    jbx setup-system -x claude,pwsh    # all but these
    ```

| Step     | What you get                                                                |
| -------- | --------------------------------------------------------------------------- |
| `deps`   | compiler, make, cmake, git, curl, ssh, gpg, age                             |
| `shell`  | bash config, a source line in `~/.bashrc` and `~/.profile`                  |
| `ssh`    | permissions fixed; a user key named for this machine, only if you have none |
| `git`    | defaults only where you haven't set one                                     |
| `tools`  | uv, plus pre-commit hooks in a repo that has them                           |
| `pwsh`   | PowerShell 7 + PSScriptAnalyzer                                             |
| `claude` | Claude Code                                                                 |

`certs` and `sshd` run only when you name them; on native Windows `sshd`
and `folders` run by default.
[Every step in full](setup-system.md) ·
[Setting up a new machine](guides/new-machine.md)

## Get a project running

A repo's [`bootstrap.toml`](bootstrap-toml.md) declares the system packages
and fetched tools it needs before its own tooling can run.
[`install-deps`](install-deps.md) installs them with apt, pacman, dnf, apk,
brew or winget, whichever the machine has:

```bash
jbx install-deps -n   # what it would install
jbx install-deps      # install it
```

Then ask the repo how to run its own commands, so nothing downstream keeps a
copy that drifts ([make-run](libraries/make-run.md); Linux, macOS, WSL):

```bash
jbx make-run mk-var -C ~/doppler DOCS_BUILD_CMD
jbx make-run mk-run -C ~/doppler docs
```

## Manage secrets securely

```bash
jbx secret set GH_TOKEN                                # typed at a no-echo prompt
jbx secret run GH_TOKEN=GITHUB_TOKEN -- gh auth status # in that command only
jbx secret list                                        # names, never values
```

Backends, the store and its config: [`secret`](just-runit.md#just-runit-secret).

## Reliably and repeatably

- **Plans before changes**: `setup-system --dry-run`, `install-deps -n`.
- **Only what is missing**: run it again and nothing changes.
- **The same everywhere**: one `bootstrap.toml`, any OS and package manager.
- **Pinned and checked**: a tag (`gh:user/repo/tool.sh@v2.1.0`) and a hash
    (`-k sha256:…`) before anything runs.
- **Tested** on every change: shellcheck, shfmt, 900+ bats tests on five
    platforms, and a native PowerShell suite on Windows.

## Under the hood: every command is a script

[`jbx`](just-runit.md) fetches a script by name or URL, runs it or one
function in it, and keeps nothing on `PATH`: `uvx`, for scripts. Your own
scripts and namespaces work exactly like the built-in ones.

## CLI Tools

| Tool                                | Purpose                                                           |
| ----------------------------------- | ----------------------------------------------------------------- |
| [bootstrap.toml](bootstrap-toml.md) | The manifest — system packages and fetched tools                  |
| [just-runit](just-runit.md)         | Ephemeral runner — fetch a script, call a function, discard       |
| [install-deps](install-deps.md)     | Install packages declared in a `bootstrap.toml`                   |
| [setup-system](setup-system.md)     | Take a fresh machine to a working one — packages, shell, ssh, git |
| [inspect](inspect.md)               | Snapshot installed package versions into a `.versions` file       |

## Guides

- [Setting up a new machine](guides/new-machine.md) — bare OS to a working
    shell, what lands on disk, and how to check it worked

## Platform Support

Tested on every release across six platforms:

| Platform              | Package manager |
| --------------------- | --------------- |
| Debian (latest)       | apt             |
| Arch Linux (latest)   | pacman          |
| Fedora (latest)       | dnf             |
| Alpine Linux (latest) | apk             |
| macOS (latest)        | brew            |
| Windows (native pwsh) | winget          |

## Build your own

The libraries the commands are built from are yours to use. Unpack a release
and source what you need; they depend on each other, so keep the package
whole:

```bash
tar xf just-bashit.tar.gz
. just-bashit/src/just_bashit/datetime.sh
iso-8601-basic
# 20260522T143200Z
```

### Libraries

| Library                                 | Functions                                               |
| --------------------------------------- | ------------------------------------------------------- |
| [datetime](libraries/datetime.md)       | `iso-8601-basic`                                        |
| [environment](libraries/environment.md) | `set-bashrc` `unset-bashrc` `check-command-exists`      |
| [file](libraries/file.md)               | `add-line` `remove-line` `add-contents`                 |
| [format](libraries/format.md)           | `trim-from` `color-echo`                                |
| [logging](libraries/logging.md)         | `log` `log-wait`                                        |
| [make-run](libraries/make-run.md)       | `mk-var` `mk-vars` `mk-run` `mk-has` `mk-origin`        |
| [match](libraries/match.md)             | `is-number`                                             |
| [network](libraries/network.md)         | `test-internet-access`                                  |
| [path](libraries/path.md)               | `get-scriptpath` `set-scriptpath`                       |
| [pkg](libraries/pkg.md)                 | `get-pkg-mgr` `get-pkg-version`                         |
| [toml](libraries/toml.md)               | `toml_get` `toml_discover_groups` `toml_discover_tools` |

### Templates

See [Templates](templates.md) for copy-paste starting points: a full-featured
function template with getopts, a minimalist variant, an executable script
template with strict mode and exit traps, and the opinionated bash
configuration [setup-system](setup-system.md) installs.
