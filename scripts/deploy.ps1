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
# What it does:
#   1. Copies the non-test source into build\<network>\ and rewrites the paths
#      from gno.land/{p,r}/dev/... to gno.land/{p,r}/<deployer address>/...,
#      and the Admin constant to the deployer address. The repo is not changed.
#   2. Sends one addpkg transaction per package. The size of the gas limit and
#      fee comes from a simulation right before.
#   3. Waits until the chain reports each package as "live". On the testnet an
#      upload is only parked at first; an approver bot switches it on.
#   4. Writes the final addresses to deployments\<chain id>.json (testnet) or
#      build\local.json, for the README and the Unity client.
#
# Safe to run again after an interruption: packages that are live are skipped.
# Deployed code cannot be changed. To deploy a fixed version next to the old
# one, pass a new -Version (for example -Version v2). It starts with no players.
#
# The key password is asked for once and kept in memory only.
param(
    [Parameter(Mandatory)][ValidateSet("local", "testnet")][string]$Network,
    [Parameter(Mandatory)][string]$Key,
    [string]$KeyHome = "C:\dev\gno-setup\gnokey-home",
    [string]$Version = "",
    [string]$Remote = "",   # another RPC address for the same chain, if the default one is down
    [switch]$Broadcast,
    [switch]$SkipChecks
)
$ErrorActionPreference = "Stop"
. C:\dev\gno-setup\env.ps1
# Without this, Windows PowerShell can put an invisible mark before the password.
[Console]::InputEncoding = New-Object Text.UTF8Encoding $false

$DevKeyAddress = "g120x937u8mgl7fpxfxwc6ld6us5sh6hyyq3cjja" # public test key, never for a testnet
$nets = @{
    local   = @{ Remote = "127.0.0.1:26657"; ChainId = "dev" }
    testnet = @{ Remote = "https://rpc.latest.testnets.gno.land:443"; ChainId = "onyx-1" }
}
$rpc = if ($Remote) { $Remote } else { $nets[$Network].Remote }
$chainId = $nets[$Network].ChainId
$root = Split-Path -Parent $PSScriptRoot
# Most storage deposit one package may lock, in ugnot. Only a ceiling: what is
# locked is 100 ugnot per byte stored (the largest, city, needs about 8.4 GNOT).
# It must be generous on the testnet, where the deposit is taken later, when the
# package is approved; with a ceiling that is too low the approval fails.
$maxDeposit = 30000000
# Measured cost of all six packages is about 19.5 GNOT.
$needed = 25000000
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

# --- Who and where -----------------------------------------------------------
$list = (Invoke-Gnokey @("list", "-home", $KeyHome)).Text
$line = $list -split "`n" | Where-Object { $_ -match "^\d+\. $([regex]::Escape($Key)) \(" } | Select-Object -First 1
if (-not $line -or $line -notmatch "addr: (g1[a-z0-9]{38})") { Stop-Deploy "no key named '$Key' in $KeyHome" }
$addr = $Matches[1]
if ($Network -eq "testnet" -and $addr -eq $DevKeyAddress) {
    Stop-Deploy "devkey is the local test key and has no password. Make a separate deployer key for the testnet."
}
if ($Version -and $Version -notmatch "^[a-z][a-z0-9]{0,9}$") { Stop-Deploy "-Version must look like v2" }
$ns = if ($Version) { "$addr/$Version" } else { $addr }

$status = Wait-Node
if ($status.node_info.network -ne $chainId) {
    Stop-Deploy "expected chain '$chainId' but $rpc is '$($status.node_info.network)'. The testnet may have been replaced: check docs.gno.land first."
}

$acc = (Invoke-Query "bank/balances/$addr").Text
$balance = if ($acc -match '"(\d+)ugnot') { [long]$Matches[1] } else { [long]0 }
$gp = (Invoke-Query "auth/gasprice").Text
if ($gp -notmatch '"gas":\s*"(\d+)"') { Stop-Deploy "cannot read the gas price" }
$gpGas = [double]$Matches[1]
$null = $gp -match '"price":\s*"(\d+)ugnot"'
$gasPrice = [double]$Matches[1] / $gpGas

Write-Host "Chain:     $chainId at $rpc"
Write-Host "Deployer:  $Key $addr"
Write-Host ("Balance:   {0:N3} GNOT" -f ($balance / 1e6))
Write-Host "Packages:  gno.land/{p,r}/$ns/..."

# --- Checks ------------------------------------------------------------------
if (-not $SkipChecks) {
    Write-Host "`nRunning scripts\check.ps1 ..."
    $ErrorActionPreference = "Continue"
    powershell -NoProfile -File (Join-Path $PSScriptRoot "check.ps1") | Select-Object -Last 1
    if ($LASTEXITCODE -ne 0) { Stop-Deploy "checks failed" }
    $ErrorActionPreference = "Stop"
}
if ($Network -eq "testnet" -and $Broadcast) {
    $dirty = git -C $root status --porcelain -- p r
    if ($dirty) { Stop-Deploy "p/ or r/ has uncommitted changes. Commit first, so the repo matches the deployed code." }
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
foreach ($p in $packages) { Write-Host ("  {0,-12} {1}" -f $p, (Get-Status "gno.land/$($p[0])/$ns/$($p.Substring(2))")) }
if ($balance -lt $needed) {
    Write-Host ("`nA full deployment needs about {0:N0} GNOT. Top up $addr at https://faucet.gno.land" -f ($needed / 1e6))
    if ($balance -eq 0) { Stop-Deploy "the deployer has no test tokens yet" }
}
if ($Network -eq "testnet" -and $Broadcast) {
    Write-Host "`nThis publishes the code above permanently. Is '$Key' a throwaway key, not the wallet you play with?"
    if ((Read-Host "Type $chainId to deploy") -cne $chainId) { Stop-Deploy "not confirmed, nothing was sent" }
}
$pass = ""
if ($Network -eq "testnet") {
    $sec = Read-Host "Password of key '$Key'" -AsSecureString
    $pass = (New-Object Net.NetworkCredential("", $sec)).Password
}

# --- Deploy ------------------------------------------------------------------
$total = [long]0
# Transaction ids are also kept in a file, so an interrupted run loses none.
$txLog = Join-Path $root "build\tx-$chainId$(if ($Version) { "-$Version" }).txt"
foreach ($p in $packages) {
    $path = "gno.land/$($p[0])/$ns/$($p.Substring(2))"
    $st = Get-Status $path
    if ($st -eq "live") { Write-Host "`n$path is already live, skipped"; continue }
    Write-Host "`n$path"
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
        if (-not $Broadcast) { $total += $fee + $deposit; continue }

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
        Add-Content -Path $txLog -Value "$path $hash" -Encoding ascii
    }
    elseif (-not $Broadcast) { Write-Host "  uploaded, waiting for approval"; continue }

    for ($i = 0; $i -lt 200 -and (Get-Status $path) -ne "live"; $i++) {
        if ($i -eq 0) { Write-Host "  waiting for approval ..." }
        Start-Sleep 3
    }
    if ((Get-Status $path) -ne "live") {
        Stop-Deploy "$path is uploaded but not live after 10 minutes. Run this script again later; if it stays that way, ask on the Gno.land Discord."
    }
    Write-Host "  live"
}

if (-not $Broadcast) {
    Write-Host ("`nLook only: nothing was sent. Estimated cost so far: {0:N3} GNOT. Add -Broadcast to deploy." -f ($total / 1e6))
    exit 0
}

# --- Check and record --------------------------------------------------------
$city = "gno.land/r/$ns/city"
$probe = Invoke-Query "vm/qeval" "$city.JobBoard()"
if ($probe.Text -notmatch "bread") { $probe.Text; Stop-Deploy "deployed, but JobBoard() did not answer" }
$file = if ($Network -eq "testnet") { Join-Path $root "deployments\$chainId$(if ($Version) { "-$Version" }).json" } else { Join-Path $root "build\local.json" }
New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
$rec = [ordered]@{
    chainId = $chainId; rpc = $rpc; deployer = $addr
    commit = "$(git -C $root rev-parse --short HEAD)"; deployedAt = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    credits = "gno.land/r/$ns/credits"; cars = "gno.land/r/$ns/cars"; city = $city; market = "gno.land/r/$ns/market"
    transactions = @(if (Test-Path $txLog) { Get-Content $txLog | ForEach-Object { "$_" } })
}
[IO.File]::WriteAllText($file, (($rec | ConvertTo-Json -Depth 4) -replace "`r`n", "`n") + "`n", $utf8)
$acc = (Invoke-Query "bank/balances/$addr").Text
$left = if ($acc -match '"(\d+)ugnot') { [long]$Matches[1] } else { [long]0 }
Write-Host ("`nDONE. Spent {0:N3} GNOT (fees and storage deposits). Addresses saved to {1}" -f (($balance - $left) / 1e6), $file)
