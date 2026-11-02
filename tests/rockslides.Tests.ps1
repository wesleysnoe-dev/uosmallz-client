# Plain-assert tests for map-merge.ps1 -Rockslides (no Pester needed).
#   pwsh -NoProfile -File tests/rockslides.Tests.ps1      (or Windows PowerShell 5.1)
# Set ROCKSLIDES_STOCK_DIR to a folder with the stock 7.0.23.1 staidx2.mul, statics2.mul
# and map2.mul to also run the full edit (it checks the server's SHA-256 of each result).
# Exit code = number of failures.
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Definition
$mm = (Resolve-Path (Join-Path $here "..\installer\map-merge.ps1")).Path
$script:fail = 0; $script:pass = 0
function Check([bool]$cond, [string]$name) {
    if ($cond) { $script:pass++; Write-Host "ok   $name" } else { $script:fail++; Write-Host "FAIL $name" -ForegroundColor Red }
}
function Run-MM([string[]]$more) {
    $args2 = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $mm, "-NoPause") + $more
    $exe = (Get-Process -Id $PID).Path
    if ((Split-Path -Leaf $exe) -like "dotnet*") { $exe = (Get-Command pwsh).Source }   # pwsh installed as a dotnet tool
    & $exe @args2 *> $null
    return $LASTEXITCODE
}
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() }
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("rockslides-test-" + [Guid]::NewGuid().ToString("N"))

# 1. Not the stock files: left alone (exit 2), nothing written or backed up.
$d1 = Join-Path $tmp "own"; New-Item -ItemType Directory -Path $d1 -Force | Out-Null
foreach ($f in "staidx2.mul", "statics2.mul", "map2.mul") { [IO.File]::WriteAllBytes((Join-Path $d1 $f), [byte[]](1..50)) }
Check ((Run-MM @("-Rockslides", "-DataDir", $d1)) -eq 2) "own (non-stock) Ilshenar files: exit 2"
Check (-not (Test-Path (Join-Path $d1 "_backup-before-rockslides"))) "own files: no backup folder made"
Check (-not (Test-Path (Join-Path $d1 "rockslides-applied.txt"))) "own files: no applied marker"
Check ((Sha (Join-Path $d1 "map2.mul")) -eq (Get-FileHash -InputStream ([IO.MemoryStream]::new([byte[]](1..50))) -Algorithm SHA256).Hash.ToLower()) "own files: unchanged"

# 2. No Ilshenar files at all: not a data folder.
$d2 = Join-Path $tmp "empty"; New-Item -ItemType Directory -Path $d2 -Force | Out-Null
Check ((Run-MM @("-Rockslides", "-DataDir", $d2)) -ne 0) "folder without map2.mul: fails"

# 3. Revert with no backup fails.
Check ((Run-MM @("-Rockslides", "-Revert", "-DataDir", $d1)) -eq 1) "revert without a backup: exit 1"

# 4. Full edit on the stock files (optional).
$stock = $env:ROCKSLIDES_STOCK_DIR
if ($stock -and (Test-Path (Join-Path $stock "map2.mul"))) {
    $d3 = Join-Path $tmp "stock"; New-Item -ItemType Directory -Path $d3 -Force | Out-Null
    foreach ($f in "staidx2.mul", "statics2.mul", "map2.mul") { Copy-Item (Join-Path $stock $f) (Join-Path $d3 $f) }
    $before = @{}; foreach ($f in "staidx2.mul", "statics2.mul", "map2.mul") { $before[$f] = Sha (Join-Path $d3 $f) }
    Check ((Run-MM @("-Rockslides", "-DataDir", $d3)) -eq 0) "stock files: exit 0"
    Check ((Sha (Join-Path $d3 "staidx2.mul")) -eq "cb9c75fb38a9005a15ea971c464953b8b013d0d3ebf00e757c812407250fa0ff") "staidx2.mul = server's"
    Check ((Sha (Join-Path $d3 "statics2.mul")) -eq "3601d3a1f60ebb2389eb51466317d7c86c5265a8d6d59f6065e3ef78aaad380a") "statics2.mul = server's"
    Check ((Sha (Join-Path $d3 "map2.mul")) -eq "d96b97c092cb2a4597866bee49e8360adfadb257cddde3a9a4d95c041c59c87c") "map2.mul = server's"
    Check ((Get-Item (Join-Path $d3 "statics2.mul")).Length -eq (Get-Item (Join-Path $stock "statics2.mul")).Length) "statics2.mul keeps its size"
    Check (Test-Path (Join-Path $d3 "rockslides-applied.txt")) "applied marker written"
    Check ((Run-MM @("-Rockslides", "-DataDir", $d3)) -eq 0) "second run: exit 0 (already done)"
    Check ((Run-MM @("-Rockslides", "-Revert", "-DataDir", $d3)) -eq 0) "revert: exit 0"
    $same = $true; foreach ($f in "staidx2.mul", "statics2.mul", "map2.mul") { if ((Sha (Join-Path $d3 $f)) -ne $before[$f]) { $same = $false } }
    Check $same "revert restores the stock files byte for byte"
    Check (-not (Test-Path (Join-Path $d3 "rockslides-applied.txt"))) "revert removes the marker"
} else { Write-Host "skip full edit (set ROCKSLIDES_STOCK_DIR)" }

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ""
Write-Host "$script:pass passed, $script:fail failed"
exit $script:fail
