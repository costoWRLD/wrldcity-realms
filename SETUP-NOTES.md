# Native Gno toolchain on Windows: how it was set up (2026-12-11)

Machine: Windows 11 Pro build 26300, PowerShell 5.1. No WSL, Docker, Make or system-wide installs.
Gno source: github.com/gnolang/gno @ a9d308e (2026-12-10). Go: portable go1.26.12 zip (SHA-256 verified).

## Every new PowerShell window

```powershell
. C:\dev\gno-setup\env.ps1
```

That sets GOROOT/GOPATH/caches inside this folder, GOTOOLCHAIN=local, CGO_ENABLED=0, GNOROOT,
and puts `go\bin` and `gopath\bin` on PATH for that window only.

## Rebuild the tools (replaces `make install.gno/.gnokey/.gnodev`; Make is not needed)

```powershell
. C:\dev\gno-setup\env.ps1
cd C:\dev\gno-setup\gno; git pull; $v = git describe --tags --always
cd gnovm;   go install -ldflags "-X github.com/gnolang/gno/tm2/pkg/version.Version=$v -X github.com/gnolang/gno/gnovm/pkg/gnoenv._GNOROOT=C:/dev/gno-setup/gno" ./cmd/gno
cd ..\gno.land; go install -trimpath -ldflags "-X github.com/gnolang/gno/tm2/pkg/version.Version=$v" ./cmd/gnokey
cd ..\contribs\gnodev; go install -ldflags "-X github.com/gnolang/gno/gnovm/pkg/gnoenv._GNOROOT=C:/dev/gno-setup/gno" .
```

## Daily realm work (from the realm folder, e.g. C:\dev\gno-setup\hello)

```powershell
gno fmt -w .
gno lint .
gno test -v .
gnodev local          # then open http://localhost:8888/r/dev/hello ; Ctrl+C to stop
```

Use `.` rather than `./...`: on this setup `./...` prints a long harmless warning listing packages
in the sibling `gno` folder. It still only tests your package.

## Send a real transaction to the local chain (verified: Increment -> Count: 1)

One-time: a throwaway test key with an EMPTY password, stored unencrypted in
C:\dev\gno-setup\gnokey-home. `-nobackup` means its mnemonic is never printed.
Only ever use it on local gnodev.

```powershell
. C:\dev\gno-setup\env.ps1
"`n`n" | gnokey add devkey -home C:\dev\gno-setup\gnokey-home -insecure-password-stdin -nobackup
```

Each session (window 1): start gnodev with that key funded with test tokens:

```powershell
cd C:\dev\gno-setup\hello
gnodev local -home C:\dev\gno-setup\gnokey-home -add-account devkey=10000000000ugnot
```

Window 2: call a function:

```powershell
. C:\dev\gno-setup\env.ps1
"`n" | gnokey maketx call -pkgpath gno.land/r/dev/hello -func Increment -gas-fee 1000000ugnot -gas-wanted 5000000 -broadcast -chainid dev -remote 127.0.0.1:26657 -home C:\dev\gno-setup\gnokey-home -insecure-password-stdin devkey
```

gnodev keeps its chain in memory: stopping it resets the counter to 0.

## Notes
- gnodev prints a throwaway dev account mnemonic on start. Don't redirect its output to files you keep or commit.
- gnokey defaults to `%APPDATA%\gno` for keys. Use `-home C:\dev\gno-setup\gnokey-home` to keep test keys here.
- To uninstall everything: delete C:\dev\gno-setup.

## Working in this repo (city-realms), added 2026-12-11

- `gnowork.toml` (empty) at the repo root makes it a Gno workspace, so our packages find each other.
- On native Windows, `gno` cannot download dependencies (it builds package paths with backslashes).
  Workaround: `bash scripts/sync-deps.sh` copies the standard packages we import (grc20, grc721,
  avl, uassert, ...) from `C:\dev\gno-setup\gno\examples` into `deps/` (git-ignored). Re-run it
  after adding an import of a new `gno.land/p/...` package.
- On native Windows, any type error makes `gno lint`/`gno test` crash with
  `runtime error: invalid memory address or nil pointer dereference (code=gnoUnknownError)`,
  hiding the real message (bug in `fileExists` in gnovm/cmd/gno/common.go). `gno-dbg.exe` in
  `C:\dev\gno-setup\gopath\bin` is the same commit built with a 2-line fix to show the real error;
  the gno source was reverted afterwards. Rebuild it after a `git pull` with:

  ```powershell
  # in C:\dev\gno-setup\gno: apply the fix, build gno-dbg, revert
  $f = "gnovm\cmd\gno\common.go"; $c = Get-Content $f -Raw
  $c = $c.Replace("return !os.IsNotExist(err) && info.IsDir()", "return err == nil && info.IsDir()").Replace("return !os.IsNotExist(err) && !info.IsDir()", "return err == nil && !info.IsDir()")
  [IO.File]::WriteAllText((Resolve-Path $f), $c)
  cd gnovm; go build -o C:\dev\gno-setup\gopath\bin\gno-dbg.exe -ldflags "-X github.com/gnolang/gno/gnovm/pkg/gnoenv._GNOROOT=C:/dev/gno-setup/gno" ./cmd/gno; cd ..
  git checkout -- gnovm/cmd/gno/common.go
  ```
- `powershell -File scripts\check.ps1` runs fmt + lint + test on every package. Run before each commit.
- Simulating callers in tests: the setting must be made in the SAME function as the
  `Fn(cross(cur), ...)` call it is meant for (setting it inside a small helper does not apply to
  the caller's next call).
  - Unit tests: `testing.SetOriginCaller(addr)` then `Fn(cross(cur), ...)` = a wallet call.
    A shared helper that does both must take `cur realm` as its FIRST parameter and be called
    with plain `cur` (see `submit` in r/city/jobs_test.gno).
  - Block time: set `testing.GetContext()`'s `Time` and `SetContext` it (exact), or
    `testing.SkipHeights(n)` (5 seconds per block). Do this before setting the caller.
  - Filetests: `testing.SetRealm(testing.NewUserRealm(addr))` = a wallet call;
    `testing.SetRealm(testing.NewCodeRealm("gno.land/r/dev/market"))` = a call from that realm.
- A panic in another realm cannot be caught with `recover()`: it cancels the whole transaction.
  Test such errors with a filetest `// Error:` block, one expected failure per filetest.

## Local chain with real transactions

Window 1 (a new block every 2 seconds, so the chain clock keeps moving like on the testnet).
Run it from a folder OUTSIDE this repo, otherwise gnodev preloads our packages and nothing is
left to deploy:

```powershell
. C:\dev\gno-setup\env.ps1
cd $env:TEMP
gnodev local -paths gno.land/p/nt/avl/v0,gno.land/p/nt/bptree/v0,gno.land/p/nt/grc20/v0,gno.land/p/nt/grc721/v0 -no-watch -no-replay -empty-blocks -empty-blocks-interval 2 -home C:\dev\gno-setup\gnokey-home -add-account devkey=10000000000ugnot
```

Keep `-paths`: gnodev otherwise loads a standard package the first time it is needed and restarts the
chain from zero at that moment, which makes a running deployment fail.

Window 2, in this repo:

```powershell
powershell -File scripts\deploy.ps1 -Network local -Key devkey -Broadcast
python scripts\play_local.py
python scripts\play_local.py --late
```

## Mainnet facts (checked Dec 13, 2026)

- Chain `gnoland-1`, `https://rpc.gno.land:443`. Same prices as the testnet (100 ugnot per byte, 0.001
  ugnot per gas), same `inert` policy, but a different approver. The contributor agreement check
  (`r/sys/cla`) exists and is switched off. All standard packages we import are live there.
- Approval, measured on 279 uploads under personal addresses (blocks 1,900,000 to 2,262,335, about
  15 days): 106 approved. Approval comes about 1,030 blocks (1 hour) after the upload, or after the last
  dependency went live. The others were still parked; the chain does not say why.
- The deployment locks about 19.4 GNOT of storage deposit. Package code can never be deleted, so this
  money does not come back.

## Testnet facts (checked Dec 13, 2026)

- Approval takes about 10 blocks (30 seconds). 520 of 731 recent uploads were approved.

- Current testnet: `onyx-1`. `https://rpc.latest.testnets.gno.land:443` always points at it.
  Block limit 3 billion gas; our largest package needs 52 million.
- It runs the `inert` code policy: an upload is only parked, then an approver bot type-checks it and
  switches it on (normally within seconds). `init` runs at that moment, and the storage deposit is
  taken then, up to the `-max-deposit` given at upload. Too low a limit means it is never approved.
  Check with: `gnokey query vm/qpkgmeta_json -data <package path> -remote <rpc>` (`live` = ready).
- On Dec 13 the public address often answered 502 or timed out, and some nodes were 6 minutes behind.
- In Windows PowerShell 5.1, piping a password into gnokey can add an invisible byte-order mark in
  front of it. `deploy.ps1` avoids this by setting the console input encoding first.
