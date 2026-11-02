<#
  map-merge.ps1 - puts the areas Felucca had in 2003 into the classic map.

  The classic Felucca map art UO Offline installs (intact Magincia) is the
  1998-99 world. The map audit found three areas from 2002 missing from it:
  the Solen hives (a flat square of grass), the Minax faction stronghold
  (bare ground) and the Council of Mages stronghold (open sea), and
  Khaldun with none of its decoration. This copies exactly those areas from
  the modern map the installer backed up (_backup-modern-map) into the map
  in use. Magincia and everything else stay classic.

    - Close the server and ClassicUO first (the map files must not be open).
    - Your current map files are copied to _backup-classic-map first.
      Running it again starts from that copy, so it is safe to repeat.
    - Undo:  run-map-merge.bat -Revert   (puts the backup back)
    - Leave Khaldun's decoration out:  run-map-merge.bat -NoKhaldun

  The server and ClassicUO read the same files, so both see the change.

  -Magincia (October 2026): the other way round. The shard now runs on the
  MODERN map, where Felucca Magincia is bare ground (EA's ruins are
  decoration, not map art), but its vendors, props, faction town stone and
  sigil monolith and the bots' Magincia data were all laid out for the
  intact town. This copies the whole Magincia island (3520-3839,
  2016-2311) from the classic map files into the modern map in use:
    - source: _backup-classic-map-retired (the installer keeps the classic
      files there when it puts the modern map back), else _backup-classic-map,
      or the folder -From names (the UO Smallz installer assembles the
      server's source there: map0x.mul land, classic statics)
    - the map in use is copied to _backup-before-magincia first; running it
      again starts from that copy, so it is safe to repeat
    - Undo:  run-map-merge.bat -Magincia -Revert
    - magincia-paste.txt in the data folder records that it was done

  -Rockslides (client v21): takes the Ilshenar rockslides out of the map the
  way the server's files were edited (staidx2/statics2 statics, three land
  cells in map2). Stock 7.0.23.1 files only, SHA-256 checked before and after;
  backup in _backup-before-rockslides; undo with -Rockslides -Revert. Needs
  rockslides\*.csv beside this script. Exit 0 done, 2 left alone, 1 failed.
#>
param(
  [string]$DataDir = "",
  [switch]$Revert,
  [switch]$NoKhaldun,
  [switch]$Magincia,
  [switch]$Rockslides,
  [string]$From = "",
  [switch]$NoPause
)
$ErrorActionPreference = "Stop"

if ($PSVersionTable.PSEdition -eq "Core" -and $env:WINDIR) {
  $winPs = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe"
  if (Test-Path $winPs) {
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $PSCommandPath)
    if ($DataDir) { $argList += @("-DataDir", $DataDir) }
    if ($Revert) { $argList += "-Revert" }
    if ($NoKhaldun) { $argList += "-NoKhaldun" }
    if ($Magincia) { $argList += "-Magincia" }
    if ($Rockslides) { $argList += "-Rockslides" }
    if ($From) { $argList += @("-From", $From) }
    if ($NoPause) { $argList += "-NoPause" }
    & $winPs @argList
    exit $LASTEXITCODE
  }
}

function Done($code) { if (-not $NoPause) { Read-Host "Press Enter to close" | Out-Null }; exit $code }
function Fail($m) { Write-Host $m -ForegroundColor Red; Done 1 }

$MapMergeSource = @'
// MapMerge.cs - copies chosen 8x8 blocks from one Felucca map set into
// another (map0.mul, staidx0.mul, statics0.mul). C# 5 for Windows
// PowerShell 5.1's compiler.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public static class MapMerge
{
    // rects: x1, y1, x2, y2, mode (0 land+statics, 1 land+statics only where
    // the target block is empty placeholder, 2 statics only), repeated.
    public static string Run(string classicDir, string modernDir, string outDir, int[] rects, string[] names, int height)
    {
        int bh = height >> 3;
        byte[] cMap = File.ReadAllBytes(Path.Combine(classicDir, "map0.mul"));
        byte[] mMap = File.ReadAllBytes(Path.Combine(modernDir, "map0.mul"));
        byte[] cIdx = File.ReadAllBytes(Path.Combine(classicDir, "staidx0.mul"));
        byte[] cSta = File.ReadAllBytes(Path.Combine(classicDir, "statics0.mul"));
        byte[] mIdx = File.ReadAllBytes(Path.Combine(modernDir, "staidx0.mul"));
        byte[] mSta = File.ReadAllBytes(Path.Combine(modernDir, "statics0.mul"));
        int cbw = (int)(cMap.Length / 196L / bh);
        int mbw = (int)(mMap.Length / 196L / bh);
        int blocks = cbw * bh;
        var land = new bool[blocks];
        var stat = new bool[blocks];
        var log = new StringBuilder();
        log.AppendFormat("map in use: {0} blocks wide; modern: {1} blocks wide\r\n", cbw, mbw);

        for (int r = 0; r + 4 < rects.Length; r += 5)
        {
            int x1 = rects[r] >> 3, y1 = rects[r + 1] >> 3, x2 = rects[r + 2] >> 3, y2 = rects[r + 3] >> 3, mode = rects[r + 4];
            int copied = 0, skipped = 0;
            for (int bx = x1; bx <= x2; bx++)
            {
                for (int by = y1; by <= y2; by++)
                {
                    if (bx < 0 || by < 0 || bx >= cbw || bx >= mbw || by >= bh)
                    {
                        continue;
                    }
                    int b = bx * bh + by;
                    if (mode == 1 && !IsPlaceholder(cMap, cIdx, b))
                    {
                        skipped++;
                        continue;
                    }
                    if (mode != 2)
                    {
                        land[b] = true;
                    }
                    stat[b] = true;
                    copied++;
                }
            }
            log.AppendFormat("{0}: {1} blocks copied{2}\r\n", names[r / 5], copied,
                mode == 1 ? " (" + skipped + " left as they were: not placeholder ground)" : mode == 2 ? " (decoration only)" : "");
        }

        // Land: the classic file with the chosen blocks replaced.
        var outMap = (byte[])cMap.Clone();
        for (int b = 0; b < blocks; b++)
        {
            if (land[b])
            {
                Buffer.BlockCopy(mMap, b * 196, outMap, b * 196, 196);
            }
        }

        // Statics: rebuilt block by block from one file or the other.
        var outIdx = new byte[blocks * 12];
        using (var ms = new MemoryStream(cSta.Length + 1024 * 1024))
        {
            for (int b = 0; b < blocks; b++)
            {
                byte[] idx = stat[b] ? mIdx : cIdx;
                byte[] sta = stat[b] ? mSta : cSta;
                int lookup = -1, length = -1, extra = 0;
                long io = (long)b * 12;
                if (io + 12 <= idx.Length)
                {
                    int lu = BitConverter.ToInt32(idx, (int)io);
                    int len = BitConverter.ToInt32(idx, (int)io + 4);
                    extra = BitConverter.ToInt32(idx, (int)io + 8);
                    if (lu >= 0 && len > 0 && (long)lu + len <= sta.Length)
                    {
                        lookup = (int)ms.Position;
                        length = len;
                        ms.Write(sta, lu, len);
                    }
                }
                BitConverter.GetBytes(lookup).CopyTo(outIdx, b * 12);
                BitConverter.GetBytes(length).CopyTo(outIdx, b * 12 + 4);
                BitConverter.GetBytes(extra).CopyTo(outIdx, b * 12 + 8);
            }
            Directory.CreateDirectory(outDir);
            File.WriteAllBytes(Path.Combine(outDir, "map0.mul"), outMap);
            File.WriteAllBytes(Path.Combine(outDir, "staidx0.mul"), outIdx);
            File.WriteAllBytes(Path.Combine(outDir, "statics0.mul"), ms.ToArray());
        }
        return log.ToString();
    }

    // Plain grass or black void with nothing on it: the stand-in the old map
    // has where a later area was built.
    private static bool IsPlaceholder(byte[] map, byte[] idx, int b)
    {
        int o = b * 196 + 4;
        for (int c = 0; c < 64; c++)
        {
            int id = (map[o + c * 3] | (map[o + c * 3 + 1] << 8)) & 0x3FFF;
            bool grass = id >= 0x0003 && id <= 0x0006;
            bool voidTile = id <= 0x0002 || id == 0x0244;
            if (!grass && !voidTile)
            {
                return false;
            }
        }
        long io = (long)b * 12;
        if (io + 12 <= idx.Length)
        {
            int lu = BitConverter.ToInt32(idx, (int)io);
            int len = BitConverter.ToInt32(idx, (int)io + 4);
            if (lu >= 0 && len > 0)
            {
                return false;
            }
        }
        return true;
    }
}

'@

$RockslidesSource = @'
// Rockslides.cs - removes the Ilshenar rockslide statics (and repaints three
// land cells) the way the shard's server files were made: each touched 8x8
// block of statics2.mul is shrunk IN PLACE (kept entries rewritten at the
// block's own offset in their original order, the freed tail zeroed, the
// staidx2 length cut; a block left empty gets the stock empty entry -1,-1,-1),
// so statics2.mul keeps its size. C# 5 for Windows PowerShell 5.1's compiler.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

public static class Rockslides
{
    private const int BlockHeight = 200;   // Ilshenar is 1600 tiles high: 200 blocks of 8

    // srcDir holds the stock staidx2/statics2/map2; the edited files go to outDir.
    public static string Apply(string srcDir, string removedCsv, string landCsv, string outDir)
    {
        byte[] idx = File.ReadAllBytes(Path.Combine(srcDir, "staidx2.mul"));
        byte[] sta = File.ReadAllBytes(Path.Combine(srcDir, "statics2.mul"));
        byte[] map = File.ReadAllBytes(Path.Combine(srcDir, "map2.mul"));
        var log = new StringBuilder();

        // ---- statics
        var remove = new HashSet<string>();
        var blocks = new SortedDictionary<int, bool>();
        foreach (string raw in File.ReadAllLines(removedCsv))
        {
            string line = raw.Trim();
            if (line.Length == 0 || line.StartsWith("#") || line.StartsWith("map")) continue;
            string[] p = line.Split(',');
            if (p.Length < 6 || int.Parse(p[0], CultureInfo.InvariantCulture) != 2) continue;
            int id = Convert.ToInt32(p[1].Trim().Replace("0x", "").Replace("0X", ""), 16);
            int hue = int.Parse(p[2], CultureInfo.InvariantCulture);
            int x = int.Parse(p[3], CultureInfo.InvariantCulture);
            int y = int.Parse(p[4], CultureInfo.InvariantCulture);
            int z = int.Parse(p[5], CultureInfo.InvariantCulture);
            remove.Add(Key(id, x, y, z, hue));
            blocks[(x >> 3) * BlockHeight + (y >> 3)] = true;
        }
        if (remove.Count == 0) throw new InvalidOperationException("no removals in " + removedCsv);

        var found = new HashSet<string>();
        int removed = 0;
        foreach (int b in blocks.Keys)
        {
            if ((long)b * 12 + 12 > idx.Length) throw new InvalidOperationException("block " + b + " is outside staidx2.mul");
            int off = BitConverter.ToInt32(idx, b * 12);
            int len = BitConverter.ToInt32(idx, b * 12 + 4);
            if (off < 0 || len <= 0) continue;
            if ((long)off + len > sta.Length) throw new InvalidOperationException("block " + b + " points outside statics2.mul");
            int bx = b / BlockHeight, by = b % BlockHeight;
            var keep = new List<byte[]>();
            for (int p = off; p + 7 <= off + len; p += 7)
            {
                int id = BitConverter.ToUInt16(sta, p);
                int x = bx * 8 + sta[p + 2], y = by * 8 + sta[p + 3];
                int z = (sbyte)sta[p + 4];
                int hue = BitConverter.ToUInt16(sta, p + 5);
                string key = Key(id, x, y, z, hue);
                if (remove.Contains(key))
                {
                    found.Add(key);
                    removed++;
                    continue;
                }
                var entry = new byte[7];
                Buffer.BlockCopy(sta, p, entry, 0, 7);
                keep.Add(entry);
            }
            Array.Clear(sta, off, len);
            for (int i = 0; i < keep.Count; i++) Buffer.BlockCopy(keep[i], 0, sta, off + i * 7, 7);
            if (keep.Count == 0)
            {
                BitConverter.GetBytes(-1).CopyTo(idx, b * 12);
                BitConverter.GetBytes(-1).CopyTo(idx, b * 12 + 4);
                BitConverter.GetBytes(-1).CopyTo(idx, b * 12 + 8);
            }
            else
            {
                BitConverter.GetBytes(keep.Count * 7).CopyTo(idx, b * 12 + 4);
            }
        }
        if (found.Count != remove.Count)
            throw new InvalidOperationException((remove.Count - found.Count) + " of " + remove.Count + " listed statics were not found: not the stock Ilshenar files");
        log.AppendFormat("statics: {0} removed ({1} distinct) in {2} blocks\r\n", removed, found.Count, blocks.Count);

        // ---- land (the id only; z stays)
        int landDone = 0;
        foreach (string raw in File.ReadAllLines(landCsv))
        {
            string line = raw.Trim();
            if (line.Length == 0 || line.StartsWith("#") || line.StartsWith("map")) continue;
            string[] p = line.Split(',');
            if (p.Length < 6 || int.Parse(p[0], CultureInfo.InvariantCulture) != 2) continue;
            int x = int.Parse(p[1], CultureInfo.InvariantCulture);
            int y = int.Parse(p[2], CultureInfo.InvariantCulture);
            int from = Convert.ToInt32(p[4].Trim().Replace("0x", "").Replace("0X", ""), 16);
            int to = Convert.ToInt32(p[5].Trim().Replace("0x", "").Replace("0X", ""), 16);
            long o = ((long)(x >> 3) * BlockHeight + (y >> 3)) * 196 + 4 + ((y & 7) * 8 + (x & 7)) * 3;
            if (o + 3 > map.Length) throw new InvalidOperationException("land cell " + x + "," + y + " is outside map2.mul");
            int cur = BitConverter.ToUInt16(map, (int)o);
            if (cur != from) throw new InvalidOperationException("land cell " + x + "," + y + " is 0x" + cur.ToString("X4") + ", not 0x" + from.ToString("X4"));
            map[o] = (byte)(to & 0xFF);
            map[o + 1] = (byte)(to >> 8);
            landDone++;
        }
        log.AppendFormat("land: {0} cell(s) repainted\r\n", landDone);

        Directory.CreateDirectory(outDir);
        File.WriteAllBytes(Path.Combine(outDir, "staidx2.mul"), idx);
        File.WriteAllBytes(Path.Combine(outDir, "statics2.mul"), sta);
        File.WriteAllBytes(Path.Combine(outDir, "map2.mul"), map);
        return log.ToString();
    }

    private static string Key(int id, int x, int y, int z, int hue)
    {
        return id + "," + x + "," + y + "," + z + "," + hue;
    }
}
'@

Add-Type -TypeDefinition $MapMergeSource

# ---------------------------------------------------------------- folders
$root = Join-Path ([Environment]::GetFolderPath("UserProfile")) "uo-modernuo"
function Find-DataDir {
  $cands = @()
  $cfg = Join-Path $root "ModernUO\Distribution\Configuration\modernuo.json"
  if (Test-Path $cfg) {
    try { $j = Get-Content $cfg -Raw | ConvertFrom-Json; if ($j.dataDirectories) { $cands += @($j.dataDirectories) } } catch { }
  }
  $cands += (Join-Path $root "UOData\7.0.23.1\7.0.23.1")
  $cands += (Join-Path $root "UOData\7.0.23.1")
  foreach ($c in $cands) { if ($c -and (Test-Path (Join-Path $c "map0.mul"))) { return $c } }
  return $null
}
if (-not $DataDir) { $DataDir = Find-DataDir }
$needFile = "map0.mul"; if ($Rockslides) { $needFile = "map2.mul" }
if (-not $DataDir -or -not (Test-Path (Join-Path $DataDir $needFile))) {
  Fail "Could not find the UO data folder with $needFile. Run again with -DataDir `"<that folder>`"."
}
$files = @("map0.mul", "staidx0.mul", "statics0.mul")
$modern = Join-Path $DataDir "_backup-modern-map"
$classic = Join-Path $DataDir "_backup-classic-map"
Write-Host "UO data folder: $DataDir"

# ---------------------------------------------------------------- not open?
$lockFiles = $files; if ($Rockslides) { $lockFiles = @() }   # -Rockslides checks its own files
foreach ($f in $lockFiles) {
  $p = Join-Path $DataDir $f
  try {
    $s = [System.IO.File]::Open($p, 'Open', 'ReadWrite', 'None'); $s.Close()
  } catch {
    Fail "$f is in use. Close the ModernUO server and ClassicUO, then run this again."
  }
}

# ---------------------------------------------------------------- Rockslides
# -Rockslides (client v21): the Ilshenar rockslides the shard's server no
# longer has (boulders and rocks in the passes, the cave entrance to Central
# Ilshenar) are taken out of this install's map the same way the server's
# files were edited, so players walk where the server lets them. Files:
# staidx2.mul, statics2.mul, map2.mul. rockslides\rockslides-removed.csv and
# land-fix.csv (beside this script) list every change. Only stock 7.0.23.1
# files are touched (SHA-256 checked before and after); anything else is left
# alone. Exit code: 0 done or already done, 2 left alone (not stock), 1 failed.
#   - the three files go to _backup-before-rockslides first (never overwritten)
#   - rockslides-applied.txt in the data folder records that it was done
#   - Undo:  map-merge.ps1 -Rockslides -Revert
if ($Rockslides) {
  $rsFiles = @("staidx2.mul", "statics2.mul", "map2.mul")
  $rsStock = @{
    "staidx2.mul"  = "fce53bceb923ff858a89a21410a373e76bb7e53553f561ae80377d718d025644"
    "statics2.mul" = "f5ade654ad697da4a259eb9408f2450e367fc4a2a50ac99b55d60efd11cc3e9c"
    "map2.mul"     = "d2c2bc8093a28ab1e9ab11f8320ab81c1d6d1a06e3156a6840c493e3d7b3ec4b"
  }
  $rsDone = @{
    "staidx2.mul"  = "cb9c75fb38a9005a15ea971c464953b8b013d0d3ebf00e757c812407250fa0ff"
    "statics2.mul" = "3601d3a1f60ebb2389eb51466317d7c86c5265a8d6d59f6065e3ef78aaad380a"
    "map2.mul"     = "d96b97c092cb2a4597866bee49e8360adfadb257cddde3a9a4d95c041c59c87c"
  }
  $rsBackup = Join-Path $DataDir "_backup-before-rockslides"
  $rsMarker = Join-Path $DataDir "rockslides-applied.txt"
  function Get-Sha([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() }
  if ($Revert) {
    if (-not (Test-Path (Join-Path $rsBackup "map2.mul"))) { Fail "No _backup-before-rockslides folder: nothing to put back." }
    foreach ($f in $rsFiles) { Copy-Item (Join-Path $rsBackup $f) (Join-Path $DataDir $f) -Force }
    Remove-Item $rsMarker -ErrorAction SilentlyContinue
    Write-Host "Put the Ilshenar files back as they were before the rockslide removal." -ForegroundColor Green
    Done 0
  }
  foreach ($f in $rsFiles) {
    if (-not (Test-Path (Join-Path $DataDir $f))) { Write-Host "No $f in ${DataDir}: the rockslides are left alone." -ForegroundColor Yellow; Done 2 }
  }
  $have = @{}
  foreach ($f in $rsFiles) { $have[$f] = Get-Sha (Join-Path $DataDir $f) }
  if (@($rsFiles | Where-Object { $have[$_] -ne $rsDone[$_] }).Count -eq 0) {
    if (-not (Test-Path $rsMarker)) { "Ilshenar rockslides already removed (files match the server's)." | Set-Content $rsMarker -Encoding UTF8 }
    Write-Host "The Ilshenar rockslides are already removed." -ForegroundColor Green
    Done 0
  }
  $notStock = @($rsFiles | Where-Object { $have[$_] -ne $rsStock[$_] })
  if ($notStock.Count -gt 0) {
    Write-Host "Your $($notStock -join ', ') are not the stock 7.0.23.1 files, so the Ilshenar rockslides are left alone." -ForegroundColor Yellow
    Done 2
  }
  $rsDir = Join-Path $PSScriptRoot "rockslides"
  $csvRemoved = Join-Path $rsDir "rockslides-removed.csv"
  $csvLand = Join-Path $rsDir "land-fix.csv"
  if (-not (Test-Path $csvRemoved) -or -not (Test-Path $csvLand)) { Fail "rockslides\rockslides-removed.csv / land-fix.csv not found beside this script." }
  foreach ($f in $rsFiles) {
    try { $s = [System.IO.File]::Open((Join-Path $DataDir $f), 'Open', 'ReadWrite', 'None'); $s.Close() }
    catch { Fail "$f is in use. Close the game (and the server), then run this again." }
  }
  Add-Type -TypeDefinition $RockslidesSource
  $tmp = Join-Path $DataDir "_rockslides-tmp"
  if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
  try {
    $log = [Rockslides]::Apply($DataDir, $csvRemoved, $csvLand, $tmp)
    foreach ($f in $rsFiles) {
      if ((Get-Sha (Join-Path $tmp $f)) -ne $rsDone[$f]) { throw "$f came out different from the server's (SHA-256); nothing was changed." }
    }
  } catch {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Fail "Rockslide removal not done: $($_.Exception.Message)"
  }
  if (-not (Test-Path (Join-Path $rsBackup "map2.mul"))) {
    New-Item -ItemType Directory -Force -Path $rsBackup | Out-Null
    foreach ($f in $rsFiles) { Copy-Item (Join-Path $DataDir $f) (Join-Path $rsBackup $f) -Force }
    Write-Host "Backed up the Ilshenar files to $rsBackup"
  }
  try {
    foreach ($f in $rsFiles) { Copy-Item (Join-Path $tmp $f) (Join-Path $DataDir $f) -Force }
    foreach ($f in $rsFiles) { if ((Get-Sha (Join-Path $DataDir $f)) -ne $rsDone[$f]) { throw "$f was not written correctly." } }
  } catch {
    foreach ($f in $rsFiles) { Copy-Item (Join-Path $rsBackup $f) (Join-Path $DataDir $f) -Force -ErrorAction SilentlyContinue }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Fail "Rockslide removal failed and the Ilshenar files were put back: $($_.Exception.Message)"
  }
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  $stamp = Get-Date -Format "yyyy-MM-dd HH:mm"
  "Ilshenar rockslides removed $stamp`r`n$log" | Set-Content $rsMarker -Encoding UTF8
  Write-Host $log
  Write-Host "Done. Ilshenar now matches the server's. Undo any time with map-merge.ps1 -Rockslides -Revert" -ForegroundColor Green
  Done 0
}

# ---------------------------------------------------------------- Magincia
if ($Magincia) {
  $before = Join-Path $DataDir "_backup-before-magincia"
  if ($Revert) {
    if (-not (Test-Path (Join-Path $before "map0.mul"))) { Fail "No _backup-before-magincia folder: nothing to put back." }
    foreach ($f in $files) { Copy-Item (Join-Path $before $f) (Join-Path $DataDir $f) -Force }
    Remove-Item (Join-Path $DataDir "magincia-paste.txt") -ErrorAction SilentlyContinue
    Write-Host "Put the map back as it was before the Magincia paste." -ForegroundColor Green
    Done 0
  }
  $src = $null
  if ($From) {
    if (-not (Test-Path (Join-Path $From "map0.mul"))) { Fail "No map0.mul in $From to copy Magincia from." }
    $src = $From
  }
  foreach ($c in @("_backup-classic-map-retired", "_backup-classic-map")) {
    if ($src) { break }
    $d = Join-Path $DataDir $c
    if (Test-Path (Join-Path $d "map0.mul")) { $src = $d; break }
  }
  if (-not $src) {
    Fail "No classic map files (_backup-classic-map-retired or _backup-classic-map) to copy Magincia from."
  }
  if (Test-Path (Join-Path $DataDir "_backup-modern-map\map0.mul")) {
    Fail "The classic map is in use (_backup-modern-map exists): Magincia is already intact. Nothing to do."
  }
  if (-not (Test-Path (Join-Path $before "map0.mul"))) {
    New-Item -ItemType Directory -Force -Path $before | Out-Null
    foreach ($f in $files) { Copy-Item (Join-Path $DataDir $f) (Join-Path $before $f) -Force }
    Write-Host "Backed up the map in use to $before"
  } else {
    Write-Host "Starting from the earlier backup in $before"
  }
  # x1, y1, x2, y2, mode: the island and its shore, whole 8x8 blocks.
  $mrects = @(3520, 2016, 3839, 2311, 0)
  $tmp = Join-Path $DataDir "_merge-tmp"
  if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
  Write-Host "Copying intact Magincia from $src ..."
  $log = [MapMerge]::Run($before, $src, $tmp, [int[]]$mrects, [string[]]@("Magincia (intact, from the classic map)"), 4096)
  foreach ($f in $files) { Copy-Item (Join-Path $tmp $f) (Join-Path $DataDir $f) -Force }
  Remove-Item $tmp -Recurse -Force
  $stamp = Get-Date -Format "yyyy-MM-dd HH:mm"
  "Magincia paste $stamp from $src`r`n$log" | Set-Content (Join-Path $DataDir "magincia-paste.txt") -Encoding UTF8
  Write-Host $log
  Write-Host "Done. Start the server: it notices the new map and rebuilds its path caches by itself." -ForegroundColor Green
  Done 0
}

# ---------------------------------------------------------------- revert
if ($Revert) {
  if (-not (Test-Path (Join-Path $classic "map0.mul"))) { Fail "No _backup-classic-map folder: nothing to put back." }
  foreach ($f in $files) { Copy-Item (Join-Path $classic $f) (Join-Path $DataDir $f) -Force }
  Write-Host "Put the classic map back as it was before the merge." -ForegroundColor Green
  Done 0
}

if (-not (Test-Path (Join-Path $modern "map0.mul"))) {
  Fail "No _backup-modern-map folder: the modern map to copy the areas from isn't there. (It is made when the installer swaps in the classic map.)"
}

# ---------------------------------------------------------------- backup
if (-not (Test-Path (Join-Path $classic "map0.mul"))) {
  New-Item -ItemType Directory -Force -Path $classic | Out-Null
  foreach ($f in $files) { Copy-Item (Join-Path $DataDir $f) (Join-Path $classic $f) -Force }
  Write-Host "Backed up the map in use to $classic"
} else {
  Write-Host "Starting from the earlier backup in $classic"
}

# ---------------------------------------------------------------- merge
# x1, y1, x2, y2, mode   (0 land + decoration, 1 only over placeholder
# ground, 2 decoration only). Tile coordinates, Felucca.
$rects = @(
  5632, 1776, 5943, 2047, 1,   # Solen hives (SpellHelper.IsSolenHiveLoc box, whole blocks)
  1088, 2560, 1175, 2623, 0,   # Minax stronghold (Rectangle2D 1097,2570,70,50 and a margin)
  4440, 1480, 4495, 1575, 0    # Council of Mages stronghold (4450-4485, 1487-1569)
)
$names = @("Solen hives", "Minax stronghold", "Council of Mages stronghold")
if (-not $NoKhaldun) {
  $rects += @(5376, 1280, 5631, 1511, 2)  # Khaldun region 5381-5628, 1284-1509: its decoration
  $names += "Khaldun decoration"
}

$tmp = Join-Path $DataDir "_merge-tmp"
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
Write-Host "Merging (reads about 250 MB, takes a few seconds)..."
$log = [MapMerge]::Run($classic, $modern, $tmp, [int[]]$rects, [string[]]$names, 4096)
foreach ($f in $files) { Copy-Item (Join-Path $tmp $f) (Join-Path $DataDir $f) -Force }
Remove-Item $tmp -Recurse -Force

$stamp = Get-Date -Format "yyyy-MM-dd HH:mm"
"Map merge $stamp`r`n$log" | Set-Content (Join-Path $DataDir "map-merge-log.txt") -Encoding UTF8
Write-Host ""
Write-Host $log
Write-Host "Done. Start the server: it notices the new map and rebuilds its path caches by itself." -ForegroundColor Green
Write-Host "Undo any time with run-map-merge.bat -Revert"
Done 0
