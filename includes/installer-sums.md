<!-- Written by make installer-sums. Do not edit. -->

**Windows (native)**

```powershell
irm https://just-buildit.github.io/jbs/v0.26.2/get-jrx.ps1 -OutFile get-jrx.ps1
notepad get-jrx.ps1                     # read it
(Get-FileHash get-jrx.ps1).Hash -eq `
  '72b27cfd94be407585d9d4e9fc23047268f501a8c79559961bd3ae1591b49b7d'
Get-Content -Raw get-jrx.ps1 | iex      # only if that said True
```

**Linux, macOS, WSL**

```bash
curl -sSfO https://just-buildit.github.io/jbs/v0.26.2/get-jrx.sh
less get-jrx.sh                         # read it
echo '4026717fbe98daf5293131763c1ddefc1efc1418677c034bf1d8634597011295  get-jrx.sh' |
  sha256sum -c                          # macOS: shasum -a 256 -c
. ./get-jrx.sh                          # only if that said OK
```

**SHA-256, v0.26.2**

```text
72b27cfd94be407585d9d4e9fc23047268f501a8c79559961bd3ae1591b49b7d  get-jrx.ps1
4026717fbe98daf5293131763c1ddefc1efc1418677c034bf1d8634597011295  get-jrx.sh
7a2ebb11b0a0df2bbd21dac2ce363a1447bfb0af4299049e737555541402dae3  just-runit.ps1
baff4dc2a558d09d3f0c2a6fadec05e4116ad25ed3af1a4a90de947292be3843  just-runit
```

Source on GitHub: [get-jrx.ps1](https://github.com/just-buildit/just-runit/blob/v0.26.2/src/just_runit/get-jrx.ps1),
[get-jrx.sh](https://github.com/just-buildit/just-runit/blob/v0.26.2/src/just_runit/get-jrx.sh),
[just-runit.ps1](https://github.com/just-buildit/just-runit/blob/v0.26.2/src/just_runit/just-runit.ps1),
[just-runit](https://github.com/just-buildit/just-runit/blob/v0.26.2/src/just_runit/just-runit).

The installer downloads the last two, jrx itself, and does not check them. To
check yours, hash the installed file: `~/.local/bin/just-runit`, or
`%LOCALAPPDATA%\just-runit\just-runit.ps1` on Windows.
