# Runs gno fmt, gno lint and gno test on every package of this project.
# Run before every commit:   powershell -File scripts\check.ps1
#
# Uses gno-dbg for lint when present: a local build of the same gno commit
# with a fix for a Windows-only crash that hides type errors (see SETUP-NOTES).
$ErrorActionPreference = "Continue"
. C:\dev\gno-setup\env.ps1
$root = Split-Path -Parent $PSScriptRoot
$lint = if (Get-Command gno-dbg -ErrorAction SilentlyContinue) { "gno-dbg" } else { "gno" }
$pkgs = @("p\citycfg", "p\jobmath", "r\credits", "r\cars", "r\city", "r\market") |
    Where-Object { Test-Path (Join-Path $root "$_\gnomod.toml") }
$failed = @()
foreach ($p in $pkgs) {
    Push-Location (Join-Path $root $p)
    Write-Host "== $p"
    gno fmt -w . 2>&1 | ForEach-Object { "$_" }
    $out = & $lint lint . 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { $out; $failed += "$p (lint)" }
    $out = gno test . 2>&1 | ForEach-Object { "$_" }
    $out | Where-Object { $_ -match "^(ok|FAIL|--- FAIL)|should|unexpected" }
    if ($LASTEXITCODE -ne 0) { $failed += "$p (test)" }
    Pop-Location
}
if ($failed.Count -gt 0) { Write-Host "FAILED: $($failed -join ', ')"; exit 1 }
Write-Host "ALL PASSED"
