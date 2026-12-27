<!-- Written by make installer-sums. Do not edit. -->

**Windows (native)**

```powershell
irm https://just-buildit.github.io/jbs/v0.27.0/get-jrx.ps1 -OutFile get-jrx.ps1
notepad get-jrx.ps1                     # read it
(Get-FileHash get-jrx.ps1).Hash -eq `
  '0ddefd063dd7940522193a0f44d007218b6afb53d4989ea525a3bd8e32c64f7e'
# Only if that said True. It installs the jrx with this hash, or nothing:
$env:JRX_VERSION = '0.27.0'
$env:JRX_SHA256 = `
  '675f85f9e0046a32447f9fbd23470c54a41345c78dba72bffe49e665304d81bc'
Get-Content -Raw get-jrx.ps1 | iex
Remove-Item Env:JRX_VERSION, Env:JRX_SHA256
```

**Linux, macOS, WSL**

```bash
curl -sSfO https://just-buildit.github.io/jbs/v0.27.0/get-jrx.sh
less get-jrx.sh                         # read it
echo '8fdd497aaae99500d835cb9880eeea6868f5ba2c474405f40fcb9e5bc72e4e31  get-jrx.sh' |
  sha256sum -c                          # macOS: shasum -a 256 -c
# Only if that said OK. It installs the jrx with this hash, or nothing:
JRX_VERSION=0.27.0 \
JRX_SHA256=654bd8d4b3f251d162f830752f1e62e7fb1569af7b6e02b5dc0fb9d511e18303 \
  . ./get-jrx.sh
```

**SHA-256, v0.27.0**

```text
0ddefd063dd7940522193a0f44d007218b6afb53d4989ea525a3bd8e32c64f7e  get-jrx.ps1
8fdd497aaae99500d835cb9880eeea6868f5ba2c474405f40fcb9e5bc72e4e31  get-jrx.sh
675f85f9e0046a32447f9fbd23470c54a41345c78dba72bffe49e665304d81bc  just-runit.ps1
654bd8d4b3f251d162f830752f1e62e7fb1569af7b6e02b5dc0fb9d511e18303  just-runit
```

Source on GitHub: [get-jrx.ps1](https://github.com/just-buildit/just-runit/blob/v0.27.0/src/just_runit/get-jrx.ps1),
[get-jrx.sh](https://github.com/just-buildit/just-runit/blob/v0.27.0/src/just_runit/get-jrx.sh),
[just-runit.ps1](https://github.com/just-buildit/just-runit/blob/v0.27.0/src/just_runit/just-runit.ps1),
[just-runit](https://github.com/just-buildit/just-runit/blob/v0.27.0/src/just_runit/just-runit).

The last two are jrx itself, which the installer downloads. To check yours
later, hash the installed file: `~/.local/bin/just-runit`, or
`%LOCALAPPDATA%\just-runit\just-runit.ps1` on Windows.
