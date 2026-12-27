---
title: ""
hide:
  - title
---

<p class="jb-wordmark">
  <span class="jb-wordmark-badge" role="img" aria-label="just-runit">
    <span class="jb-wm-dots" aria-hidden="true"><span></span><span></span><span></span></span>
    <span class="jb-wm-divider" aria-hidden="true"></span>
    <span class="jb-wm-cmd" aria-hidden="true">
      <svg class="jb-wm-prompt" viewBox="0 0 12 16" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M2 2.5L9.5 8L2 13.5" stroke="currentColor" stroke-width="2.4" stroke-linecap="square" stroke-linejoin="miter"/></svg>
      <span class="jb-wm-text"><span class="jb-wm-just">just-</span><span class="jb-wm-runit">runit</span></span>
      <span class="jb-wm-cursor"></span>
    </span>
  </span>
</p>

[![CI](https://github.com/just-buildit/just-runit/actions/workflows/ci.yml/badge.svg)](https://github.com/just-buildit/just-runit/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/endpoint?url=https://just-buildit.github.io/just-runit/coverage-badge.json)](https://just-buildit.github.io/just-runit/coverage/)
[![shellcheck](https://img.shields.io/badge/shellcheck-enabled-brightgreen)](https://www.shellcheck.net/)
[![shfmt](https://img.shields.io/badge/shfmt-conformant-blue)](https://github.com/mvdan/sh#shfmt)
[![bats](https://img.shields.io/badge/tested%20with-bats-brightgreen)](https://just-buildit.github.io/just-runit/test-report/)
[![pre-commit](https://img.shields.io/badge/pre--commit-enabled-brightgreen?logo=pre-commit)](https://github.com/pre-commit/pre-commit)
[![GitHub release](https://img.shields.io/github/v/release/just-buildit/just-runit)](https://github.com/just-buildit/just-runit/releases)
{: .jb-badges }

<hr class="jb-rule">

<div class="jb-hero">
  <p class="jb-kicker">The commands you look up and re-type on every machine</p>
  <p class="jb-headline">first-time setup <span class="jb-sep" aria-hidden="true">&middot;</span> managing secrets <span class="jb-sep" aria-hidden="true">&middot;</span> onboarding projects <span class="jb-sep" aria-hidden="true">&middot;</span> ...</p>
  <p class="jb-payoff">All done reliably and repeatably, on any platform.</p>
</div>

!!! jb-quickstart "Quickstart — get it"

    === "Windows (native)"

        ```powershell
        irm https://just-buildit.github.io/get-jrx.ps1 | iex   # jrx, in this shell
        ```

    === "Linux, macOS, WSL"

        ```bash
        . <(curl -sSL https://just-buildit.github.io/get-jrx.sh)   # jrx, in this shell
        ```

    **Checked before it runs.** jrx carries the SHA-256 of every script it was
    released with. If one differs, nothing runs. Downloads are HTTPS only, and
    a redirect from our site is refused.
    [What is checked, and what is not](just-runit.md#own-scripts)

    ??? note "Read the installer and check its SHA-256 first"

        --8<-- "includes/installer-sums.md"

        This page and the installer come from the same site. For a second
        source, compare with
        [the same hashes on GitHub](https://github.com/just-buildit/just-runit/blob/main/includes/installer-sums.md).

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
  <div class="jb-card">
    <h3>Run any script</h3>
    <p>Fetch a script by name, URL or <code>gh:</code> shorthand, run it or
    one function in it, and leave nothing on <code>PATH</code> — like
    <a href="https://docs.astral.sh/uv/guides/tools/"><code>uvx</code></a>,
    for scripts. Pin by tag, verify by hash, and add your own namespaces.</p>
    <a href="just-runit/">jrx &rarr;</a>
  </div>
</div>

## Set up a machine

Read the plan before anything changes, then take the lot or only the parts
you name:

=== "Windows (native)"

    ```powershell
    jrx setup-system -DryRun          # the plan, no changes
    jrx setup-system                  # all of it
    jrx setup-system -Steps ssh,git   # only these
    ```

=== "Linux, macOS, WSL"

    ```bash
    jrx setup-system --dry-run         # the plan, no changes
    jrx setup-system                   # all of it
    jrx setup-system -s shell,ssh,git  # only these
    jrx setup-system -x claude,pwsh    # all but these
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
jrx install-deps -n   # what it would install
jrx install-deps      # install it
```

Then ask the repo how to run its own commands, so nothing downstream keeps a
copy that drifts ([make-run](libraries/make-run.md); Linux, macOS, WSL):

```bash
jrx make-run mk-var -C ~/doppler DOCS_BUILD_CMD
jrx make-run mk-run -C ~/doppler docs
```

## Manage secrets securely

```bash
just-runit secret set GH_TOKEN                                # typed at a no-echo prompt
just-runit secret run GH_TOKEN=GITHUB_TOKEN -- gh auth status # in that command only
just-runit secret list                                        # names, never values
```

The same commands on every platform. On native Windows, `run` takes `-Exec`
in place of `--`: PowerShell drops a bare `--` before the command sees it.

Backends, the store and its config: [`secret`](just-runit.md#just-runit-secret).

## Reliably and repeatably

- **Plans before changes**: `setup-system --dry-run`, `install-deps -n`.
- **Only what is missing**: run it again and nothing changes.
- **The same everywhere**: one `bootstrap.toml`, any OS and package manager.
- **Pinned and checked**: jrx checks the SHA-256 of its own scripts before
    running them; pin anyone else's with a tag
    (`gh:user/repo/tool.sh@v2.1.0`) and a hash (`-k sha256:…`).
- **Tested** on every change: shellcheck, shfmt, 900+ bats tests on five
    platforms, and a native PowerShell suite on Windows.

## Under the hood: every command is a script

[`jrx`](just-runit.md) fetches a script by name or URL, runs it or one
function in it, and keeps nothing on `PATH` — like
[`uvx`](https://docs.astral.sh/uv/guides/tools/), for scripts. Your own
scripts and namespaces work exactly like the built-in ones.

## CLI Tools

| Tool                                | Purpose                                                           |
| ----------------------------------- | ----------------------------------------------------------------- |
| [just-runit](just-runit.md)         | Ephemeral runner — fetch a script, call a function, discard       |
| [bootstrap.toml](bootstrap-toml.md) | The manifest — system packages and fetched tools                  |
| [install-deps](install-deps.md)     | Install packages declared in a `bootstrap.toml`                   |
| [setup-system](setup-system.md)     | Take a fresh machine to a working one — packages, shell, ssh, git |
| [ssh-to-windows](ssh-to-windows.md) | Publish WSL2 ssh keys to Windows with Windows OpenSSH NTFS ACLs   |
| [runner-host](runner-host.md)       | Host ephemeral GitHub Actions macOS runners in throwaway Tart VMs |
| [inspect](inspect.md)               | Snapshot installed package versions into a `.versions` file       |

## Guides

- [Setting up a new machine](guides/new-machine.md) — bare OS to a working
    shell, what lands on disk, and how to check it worked
- [Windows and WSL](windows.md) — how native Windows PowerShell and WSL fit
    together, and which tools belong on each side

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
tar xf just-runit.tar.gz
. just-runit/src/just_runit/datetime.sh
iso-8601-basic
# 20260522T143200Z
```

### Libraries

| Library                                 | Functions                                                   |
| --------------------------------------- | ----------------------------------------------------------- |
| [datetime](libraries/datetime.md)       | `iso-8601-basic`                                            |
| [environment](libraries/environment.md) | `set-bashrc` `unset-bashrc` `check-command-exists`          |
| [file](libraries/file.md)               | `add-line` `remove-line` `add-contents`                     |
| [format](libraries/format.md)           | `trim-from` `color-echo`                                    |
| [jbx-shell](libraries/jbx-shell.md)     | `jrx` `jb_reload_marker`                                    |
| [logging](libraries/logging.md)         | `log` `log-wait`                                            |
| [make-run](libraries/make-run.md)       | `mk-var` `mk-vars` `mk-run` `mk-has` `mk-origin`            |
| [match](libraries/match.md)             | `is-number`                                                 |
| [network](libraries/network.md)         | `test-internet-access`                                      |
| [path](libraries/path.md)               | `get-scriptpath` `set-scriptpath`                           |
| [pkg](libraries/pkg.md)                 | `get-pkg-mgr` `get-pkg-version`                             |
| [toml](libraries/toml.md)               | `toml-get-array` `toml-get-packages` `toml-discover-groups` |
| [windows](libraries/windows.md)         | `win-exe` `win-admin-channel` `win-elevated`                |

### Templates

See [Templates](templates.md) for copy-paste starting points: a full-featured
function template with getopts, a minimalist variant, an executable script
template with strict mode and exit traps, and the opinionated bash
configuration [setup-system](setup-system.md) installs.
