# Deploys the six packages of the game, in dependency order.
#
#   Practice on a local gnodev chain:
#     powershell -File scripts\deploy.ps1 -Network local -Key devkey -Broadcast
#
#   Testnet, look only (sends nothing, spends nothing):
#     powershell -File scripts\deploy.ps1 -Network testnet -Key <deployer>
#
#   Testnet, for real (asks you to type the chain id first):
#     powershell -File scripts\deploy.ps1 -Network testnet -Key <deployer> -Broadcast
#
# The testnet key must be a separate throwaway key, never your browser wallet.
# To create it (it asks for a password, then shows 12 or 24 recovery words:
# write those on paper, never in this repo):
#     gnokey add deployer -home C:\dev\gno-setup\gnokey-home
#
#   Mainnet (REAL GNOT, permanent). Same two commands with -Network mainnet:
#     powershell -File scripts\deploy.ps1 -Network mainnet -Key <mainnet deployer>
#     powershell -File scripts\deploy.ps1 -Network mainnet -Key <mainnet deployer> -Broadcast
#   It only goes ahead if the same code is already deployed on the testnet, all
#   checks pass, the key holds enough GNOT, and you type two confirmations.
#
# What it does:
#   1. Copies the non-test source into build\<network>\ and rewrites the paths
#      from gno.land/{p,r}/dev/... to gno.land/{p,r}/<deployer address>/...,
#      and the Admin constant to the deployer address. The repo is not changed.
#   2. Sends one addpkg transaction per package. The size of the gas limit and
#      fee comes from a simulation right before.
#   3. Waits until the chain reports each package as "live". On the testnet and
#      mainnet an upload is only parked at first; an approver switches it on.
#      Testnet: about 30 seconds, so the script waits for each package.
#      Mainnet: about an hour per layer of dependencies (we have four), so the
#      script uploads everything at once and stops. Run the same command without
#      -Broadcast later to see the progress; it finishes step 4 once all is live.
#      (-Together makes the testnet work like that too, as a rehearsal.)
#   4. Writes the final addresses to deployments\testnet.json or mainnet.json (or
#      build\local.json), for the README and the Unity client. The file describes
#      the latest deployment; older ones stay in the git history.
#
# The storage deposit is taken from the deployer when a package is APPROVED, not
# when it is uploaded: leave the GNOT in the account until all six are live.
#
# Safe to run again after an interruption: packages that are live are skipped.
# Deployed code cannot be changed. To deploy a fixed version next to the old
# one, pass a new -Version (for example -Version v2). It starts with no players.
#
# The key password is asked for once, only with -Broadcast, and kept in memory
# only. A preview never asks for it.
param(
    [Parameter(Mandatory)][ValidateSet("local", "testnet", "mainnet")][string]$Network,
    [Parameter(Mandatory)][string]$Key,
    [string]$KeyHome = "C:\dev\gno-setup\gnokey-home",
    [string]$Version = "",
    [string]$Remote = "",   # another RPC address for the same chain, if the default one is down
    [switch]$Broadcast,
    [switch]$Together,
    [switch]$SkipChecks
)
$ErrorActionPreference = "Stop"
. C:\dev\gno-setup\env.ps1
# Without this, Windows PowerShell can put an invisible mark before the password.
[Console]::InputEncoding = New-Object Text.UTF8Encoding $false

$DevKeyAddress = "g120x937u8mgl7fpxfxwc6ld6us5sh6hyyq3cjja" # public test key, never for a public chain
$nets = @{
    local   = @{ Remote = "127.0.0.1:26657"; ChainId = "dev" }
    testnet = @{ Remote = "https://rpc.latest.testnets.gno.land:443"; ChainId = "onyx-1" }
    mainnet = @{ Remote = "https://rpc.gno.land:443"; ChainId = "gnoland-1" }
}
$rpc = if ($Remote) { $Remote } else { $nets[$Network].Remote }
$chainId = $nets[$Network].ChainId
$root = Split-Path -Parent $PSScriptRoot
# Most storage deposit one package may lock, in ugnot. Only a ceiling: what is
# locked is 100 ugnot per byte stored (the largest, city, needs about 8.4 GNOT).
# It must be generous on the testnet, where the deposit is taken later, when the
# package is approved; with a ceiling that is too low the approval fails.
$maxDeposit = 30000000
# Measured on a local chain: all six packages store about 197,000 bytes and use
# about 0.3 GNOT in fees (0.001 ugnot per gas).
$totalBytes = 197000
$real = $Network -eq "mainnet"
$public = $Network -ne "local"
if ($real) { $Together = $true }
# Order matters: each package only imports the ones above it.
$packages = @("p/citycfg", "p/jobmath", "r/credits", "r/cars", "r/city", "r/market")

function Stop-Deploy($msg) { Write-Host "STOPPED: $msg" -ForegroundColor Red; exit 1 }

# Runs gnokey and returns its exit code and combined output. $In goes to stdin.
function Invoke-Gnokey([string[]]$GnoArgs, [string]$In = "") {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = (Get-Command gnokey).Source
    $psi.Arguments = ($GnoArgs | ForEach-Object { '"' + $_ + '"' }) -join " "
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $err = $p.StandardError.ReadToEndAsync()
    $p.StandardInput.Write($In + "`n")
    $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    return @{ Code = $p.ExitCode; Text = $out + $err.Result }
}

# Queries are read-only, so they can be retried: the public endpoint often
# times out or answers "502 Bad Gateway".
function Invoke-Query([string]$Path, [string]$Data = "") {
    $a = @("query", $Path, "-remote", $rpc)
    if ($Data) { $a += @("-data", $Data) }
    for ($i = 0; $i -lt 10; $i++) {
        $r = Invoke-Gnokey $a
        if ($r.Code -eq 0) { return $r }
        Start-Sleep 3
    }
    $r.Text
    Stop-Deploy "$Path did not answer at $rpc. Nothing more was sent; run the script again later."
}

# Reads the node's status; waits while it lags behind. Some nodes behind the
# public address can be minutes old, which breaks transaction numbering.
function Wait-Node {
    $url = if ($rpc -match "^http") { $rpc } else { "http://$rpc" }
    for ($i = 0; $i -lt 30; $i++) {
        try {
            $st = (Invoke-RestMethod "$url/status" -TimeoutSec 20).result
            $age = ((Get-Date).ToUniversalTime() - ([datetime]$st.sync_info.latest_block_time).ToUniversalTime()).TotalSeconds
            if ($age -lt 60) { return $st }
            Write-Host ("  the node is {0:N0} seconds behind, waiting ..." -f $age)
        } catch { }
        Start-Sleep 4
    }
    Stop-Deploy "$rpc is down or too far behind (or this PC's clock is wrong). Nothing more was sent; try again later."
}

function Get-Number([string]$Text, [string]$Label) {
    if ($Text -match "$Label\s*:\s*(-?\d+)") { return [long]$Matches[1] }
    return [long]0
}

# "live", "inert" (uploaded, waiting for approval) or "absent".
function Get-Status([string]$PkgPath) {
    $r = Invoke-Query "vm/qpkgmeta_json" $PkgPath
    if ($r.Text -match '"status"\s*:\s*"(\w+)"') { return $Matches[1] }
    Stop-Deploy "cannot read the status of $PkgPath"
}

function Get-Param([string]$Name) {
    $t = (Invoke-Query "params/$Name").Text
    if ($t -match 'data:\s*"([^"]*)"') { return $Matches[1] }
    Stop-Deploy "cannot read the chain setting $Name"
}

# --- Who and where -----------------------------------------------------------
$list = (Invoke-Gnokey @("list", "-home", $KeyHome)).Text
$line = $list -split "`n" | Where-Object { $_ -match "^\d+\. $([regex]::Escape($Key)) \(" } | Select-Object -First 1
if (-not $line -or $line -notmatch "addr: (g1[a-z0-9]{38})") { Stop-Deploy "no key named '$Key' in $KeyHome" }
$addr = $Matches[1]
if ($public -and $addr -eq $DevKeyAddress) {
    Stop-Deploy "devkey is the local test key and has no password. Make a separate deployer key for this chain."
}
if ($Version -and $Version -notmatch "^[a-z][a-z0-9]{0,9}$") { Stop-Deploy "-Version must look like v2" }
$ns = if ($Version) { "$addr/$Version" } else { $addr }

$status = Wait-Node
if ($status.node_info.network -ne $chainId) {
    Stop-Deploy "expected chain '$chainId' but $rpc is '$($status.node_info.network)'. The network may have been replaced: check docs.gno.land first."
}

$acc = (Invoke-Query "bank/balances/$addr").Text
$balance = if ($acc -match '"(\d+)ugnot') { [long]$Matches[1] } else { [long]0 }
$gp = (Invoke-Query "auth/gasprice").Text
if ($gp -notmatch '"gas":\s*"(\d+)"') { Stop-Deploy "cannot read the gas price" }
$gpGas = [double]$Matches[1]
$null = $gp -match '"price":\s*"(\d+)ugnot"'
$gasPrice = [double]$Matches[1] / $gpGas

# Live prices and rules, because governance can change them.
$bytePrice = [long]((Get-Param "vm:p:storage_price") -replace "ugnot$", "")
$policy = Get-Param "vm:p:code_submission_policy"
$estimate = [long]($totalBytes * $bytePrice + 300e6 * $gasPrice)
$needed = [long]($estimate * 1.25)
$maxDeposit = [long][Math]::Max($maxDeposit, 300000 * $bytePrice)

if ($real) { Write-Host "*** MAINNET: real GNOT, permanent ***" -ForegroundColor Yellow }
Write-Host "Chain:     $chainId at $rpc"
Write-Host "Deployer:  $Key $addr"
Write-Host ("Balance:   {0:N3} GNOT" -f ($balance / 1e6))
Write-Host "Packages:  gno.land/{p,r}/$ns/..."
Write-Host ("Estimate:  {0:N1} GNOT ({1} ugnot per byte stored), nearly all of it a storage deposit that does not come back" -f ($estimate / 1e6), $bytePrice)
Write-Host "Uploads:   $(if ($policy -eq "inert") { "parked until an approver switches them on" } else { "policy '$policy'" })"

# Remembers the commit and transaction ids of this version's uploads, because the
# last step can happen hours later, when the repo may have moved on.
$txLog = Join-Path $root "build\tx-$chainId-$addr$(if ($Version) { "-$Version" }).txt"
$head = "$(git -C $root rev-parse HEAD)"
$logged = @(if ($public -and (Test-Path $txLog)) { Get-Content $txLog })
$commit = "$($logged | Where-Object { $_ -match '^commit ' } | Select-Object -First 1)" -replace "^commit ", ""

# --- Checks ------------------------------------------------------------------
if ($real -and $Broadcast -and $SkipChecks) { Stop-Deploy "-SkipChecks is not allowed for a mainnet deployment" }
if (-not $SkipChecks) {
    Write-Host "`nRunning scripts\check.ps1 ..."
    $ErrorActionPreference = "Continue"
    powershell -NoProfile -File (Join-Path $PSScriptRoot "check.ps1") | Select-Object -Last 1
    if ($LASTEXITCODE -ne 0) { Stop-Deploy "checks failed" }
    $ErrorActionPreference = "Stop"
}
if ($public -and $Broadcast) {
    $dirty = git -C $root status --porcelain -- p r
    if ($dirty) { Stop-Deploy "p/ or r/ has uncommitted changes. Commit first, so the repo matches the deployed code." }
}
if ($commit -and $Broadcast) {
    $moved = git -C $root diff --name-only $commit -- p r ":!*_test.gno" ":!*_filetest.gno"
    if ($moved) { Stop-Deploy "part of this version was uploaded from commit $($commit.Substring(0, 7)), and p/ or r/ changed since. Go back to that commit, or use a new -Version." }
}
if ($real) {
    # The exact same code must have been rehearsed on the testnet.
    $rehearsed = $null
    foreach ($f in @(Get-ChildItem (Join-Path $root "deployments") -Filter "testnet.json" -ErrorAction SilentlyContinue)) {
        $d = Get-Content $f.FullName -Raw | ConvertFrom-Json
        $same = git -C $root diff --name-only $d.commit -- p r ":!*_test.gno" ":!*_filetest.gno"
        if ($LASTEXITCODE -eq 0 -and -not $same) { $rehearsed = $f.Name }
        # The hackathon rules ask for the same key on both chains.
        if ($d.deployer -ne $addr) { Write-Host "WARNING: the testnet deployment used another key ($($d.deployer)). The hackathon asks for the same key on mainnet." -ForegroundColor Yellow }
    }
    if ($rehearsed) { Write-Host "Rehearsal: this exact code is on the testnet ($rehearsed)" }
    elseif ($Broadcast) { Stop-Deploy "this exact code has not been deployed to the testnet yet (no matching file in deployments\). Do that first." }
    else { Write-Host "Rehearsal: MISSING. This exact code is not on the testnet yet, so -Broadcast would refuse." -ForegroundColor Yellow }
}

# --- Build the rewritten copy ------------------------------------------------
$build = Join-Path $root "build\$Network"
if (Test-Path $build) { Remove-Item -Recurse -Force $build }
$utf8 = New-Object Text.UTF8Encoding $false
foreach ($p in $packages) {
    $src = Join-Path $root ($p -replace "/", "\")
    $dst = Join-Path $build ($p -replace "/", "\")
    New-Item -ItemType Directory -Force $dst | Out-Null
    $files = Get-ChildItem $src -File | Where-Object { $_.Name -eq "gnomod.toml" -or ($_.Extension -eq ".gno" -and $_.Name -notmatch "_(test|filetest)\.gno$") }
    foreach ($f in $files) {
        $text = [IO.File]::ReadAllText($f.FullName, $utf8).Replace("`r`n", "`n")
        $text = $text.Replace("gno.land/p/dev/", "gno.land/p/$ns/").Replace("gno.land/r/dev/", "gno.land/r/$ns/")
        if ($p -eq "p/citycfg") { $text = $text.Replace("const Admin = `"$DevKeyAddress`"", "const Admin = `"$addr`"") }
        [IO.File]::WriteAllText((Join-Path $dst $f.Name), $text, $utf8)
    }
}
if (Get-ChildItem $build -Recurse -File | Select-String -SimpleMatch "gno.land/r/dev/", "gno.land/p/dev/") { Stop-Deploy "a dev path was not rewritten" }
if (-not (Select-String -Path (Join-Path $build "p\citycfg\config.gno") -SimpleMatch "const Admin = `"$addr`"")) { Stop-Deploy "Admin was not rewritten" }

# --- Confirm -----------------------------------------------------------------
Write-Host ""
$states = @{}
foreach ($p in $packages) {
    $states[$p] = Get-Status "gno.land/$($p[0])/$ns/$($p.Substring(2))"
    Write-Host ("  {0,-12} {1}" -f $p, $states[$p])
}
$missing = @($packages | Where-Object { $states[$_] -eq "absent" })
$allLive = @($states.Values | Where-Object { $_ -ne "live" }).Count -eq 0
if ($missing.Count -gt 0) {
    if ($balance -lt $needed) {
        Write-Host ("`nA full deployment needs about {0:N0} GNOT (with a margin); $addr has {1:N2}." -f ($needed / 1e6), ($balance / 1e6))
        if (-not $real) { Write-Host "Test tokens: https://faucet.gno.land" }
        if ($balance -eq 0 -or ($real -and $Broadcast -and $missing.Count -eq $packages.Count)) { Stop-Deploy "not enough GNOT, nothing was sent" }
    }
    if ($real -and $Broadcast) {
        Write-Host "`n================ MAINNET DEPLOYMENT ================" -ForegroundColor Yellow
        Write-Host "  - Spends about $([Math]::Round($estimate / 1e6, 1)) real GNOT from $addr. It does not come back."
        Write-Host "  - The code can never be changed or removed. A fix means a new version with no players."
        Write-Host "  - This address becomes the game's admin for good. Lose the key: no more changes."
        Write-Host "    Someone steals it: they can change pay and prices, within the built-in limits."
        Write-Host "  - Commit: $(git -C $root log -1 --format='%h %s')"
        Write-Host "====================================================" -ForegroundColor Yellow
        if ((Read-Host "1/2  Type DEPLOY TO MAINNET to continue") -cne "DEPLOY TO MAINNET") { Stop-Deploy "not confirmed, nothing was sent" }
        if ((Read-Host "2/2  Type the last 6 characters of the deployer address") -cne $addr.Substring($addr.Length - 6)) { Stop-Deploy "not confirmed, nothing was sent" }
    }
    elseif ($public -and $Broadcast) {
        Write-Host "`nThis publishes the code above permanently. Is '$Key' a throwaway key, not the wallet you play with?"
        if ((Read-Host "Type $chainId to deploy") -cne $chainId) { Stop-Deploy "not confirmed, nothing was sent" }
    }
}
$pass = ""
if ($public -and $Broadcast -and $missing.Count -gt 0) {
    $sec = Read-Host "Password of key '$Key'" -AsSecureString
    $pass = (New-Object Net.NetworkCredential("", $sec)).Password
}

# --- Deploy ------------------------------------------------------------------
foreach ($p in $packages) {
    $path = "gno.land/$($p[0])/$ns/$($p.Substring(2))"
    $st = Get-Status $path
    if ($st -eq "live") { continue }
    Write-Host "`n$path"
    if ($public -and -not $Broadcast -and $st -eq "absent") {
        # A simulation needs a signature, so a preview shows the files instead.
        $files = Get-ChildItem (Join-Path $build ($p -replace "/", "\")) -File
        Write-Host ("  would upload {0} ({1:N0} bytes of source)" -f ($files.Name -join ", "), ($files | Measure-Object Length -Sum).Sum)
        continue
    }
    if ($st -ne "inert") {
        $base = @("maketx", "addpkg", "-pkgdir", (Join-Path $build ($p -replace "/", "\")), "-pkgpath", $path,
            "-chainid", $chainId, "-remote", $rpc, "-home", $KeyHome, "-insecure-password-stdin")
        # Estimating sends nothing, so it can be retried.
        for ($i = 0; $i -lt 4; $i++) {
            $null = Wait-Node
            $sim = Invoke-Gnokey ($base + @("-simulate", "only", "-gas-wanted", "1000000000", "-gas-fee", "$([long](1e9 * $gasPrice))ugnot",
                    "-max-deposit", "${maxDeposit}ugnot", $Key)) $pass
            if ($sim.Code -eq 0 -or $Network -eq "local") { break }
            Start-Sleep 3
        }
        if ($sim.Code -ne 0) {
            if (-not $Broadcast) { Write-Host "  cannot be estimated until the packages above are deployed"; continue }
            $sim.Text; Stop-Deploy "the simulation failed, nothing was sent for this package"
        }
        $gas = [long]((Get-Number $sim.Text "GAS USED") * 1.3)
        $fee = [long][Math]::Ceiling($gas * $gasPrice * 1.2)
        $deposit = Get-Number $sim.Text "STORAGE FEE"
        Write-Host ("  estimate: gas {0:N0}, fee {1:N4} GNOT, storage deposit {2:N3} GNOT" -f $gas, ($fee / 1e6), ($deposit / 1e6))
        if (-not $Broadcast) { continue }

        $tx = Invoke-Gnokey ($base + @("-simulate", "skip", "-gas-wanted", "$gas", "-gas-fee", "${fee}ugnot",
                "-max-deposit", "${maxDeposit}ugnot", $Key)) $pass
        if ($tx.Code -ne 0) {
            # The answer can get lost although the transaction arrived, so look before giving up.
            Write-Host "  no clear answer, checking whether it arrived ..."
            for ($i = 0; $i -lt 10 -and (Get-Status $path) -eq "absent"; $i++) { Start-Sleep 6 }
            if ((Get-Status $path) -eq "absent") { $tx.Text; Stop-Deploy "the upload of $path failed. It is safe to run the script again." }
        }
        $cost = (Get-Number $tx.Text "TOTAL TX COST")
        $hash = if ($tx.Text -match "TX HASH:\s*(\S+)") { $Matches[1] } else { "unknown" }
        Write-Host ("  sent: gas used {0:N0}, storage {1:N0} bytes, cost {2:N4} GNOT, block {3}, tx {4}" -f `
                (Get-Number $tx.Text "GAS USED"), (Get-Number $tx.Text "STORAGE DELTA"), ($cost / 1e6), (Get-Number $tx.Text "HEIGHT"), $hash)
        if (-not $commit) { $commit = $head; Add-Content -Path $txLog -Value "commit $head" -Encoding ascii }
        Add-Content -Path $txLog -Value "$path $hash" -Encoding ascii
    }
    elseif (-not $Broadcast) { Write-Host "  uploaded, waiting for approval"; continue }

    if ($Together) { continue }
    for ($i = 0; $i -lt 200 -and (Get-Status $path) -ne "live"; $i++) {
        if ($i -eq 0) { Write-Host "  waiting for approval ..." }
        Start-Sleep 3
    }
    if ((Get-Status $path) -ne "live") {
        Stop-Deploy "$path is uploaded but not live after 10 minutes. Run this script again later; if it stays that way, ask on the Gno.land Discord."
    }
    Write-Host "  live"
}

if ($Broadcast -and $Together) {
    $allLive = @($packages | Where-Object { (Get-Status "gno.land/$($_[0])/$ns/$($_.Substring(2))") -ne "live" }).Count -eq 0
    if (-not $allLive) {
        Write-Host "`nAll packages are uploaded and waiting for approval. On mainnet that takes about an hour per"
        Write-Host "layer, so 4 to 5 hours. Keep the GNOT in the account until then: the deposits are taken at approval."
        Write-Host "Run the same command without -Broadcast to see the progress and to save the addresses at the end."
        exit 0
    }
}
elseif (-not $Broadcast -and -not $allLive) {
    Write-Host "`nLook only: nothing was sent. The source above is at commit $($head.Substring(0, 7))."
    exit 0
}

# --- Check and record --------------------------------------------------------
$city = "gno.land/r/$ns/city"
$probe = Invoke-Query "vm/qeval" "$city.JobBoard()"
if ($probe.Text -notmatch "bread") { $probe.Text; Stop-Deploy "deployed, but JobBoard() did not answer" }
$file = if ($public) { Join-Path $root "deployments\$Network.json" } else { Join-Path $root "build\local.json" }
New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
$rec = [ordered]@{
    network = $Network; chainId = $chainId; rpc = $rpc; version = $Version; deployer = $addr; admin = $addr
    commit = $(if ($commit) { $commit } else { "unknown" }); deployedAt = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    citycfg = "gno.land/p/$ns/citycfg"; jobmath = "gno.land/p/$ns/jobmath"
    credits = "gno.land/r/$ns/credits"; cars = "gno.land/r/$ns/cars"; city = $city; market = "gno.land/r/$ns/market"
    transactions = @(if (Test-Path $txLog) { Get-Content $txLog | Where-Object { $_ -notmatch "^commit " } | ForEach-Object { "$_" } })
}
[IO.File]::WriteAllText($file, (($rec | ConvertTo-Json -Depth 4) -replace "`r`n", "`n") + "`n", $utf8)
Write-Host "`nAll six packages are live."
$acc = (Invoke-Query "bank/balances/$addr").Text
$left = if ($acc -match '"(\d+)ugnot') { [long]$Matches[1] } else { [long]0 }
Write-Host ("DONE. Spent in this run: {0:N3} GNOT (fees and storage deposits). Addresses saved to {1}" -f (($balance - $left) / 1e6), $file)
