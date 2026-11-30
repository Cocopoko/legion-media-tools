# ============================================================
#  Legion Media Consolidation Pack
#  One run gathers every personal video and photo from ALL
#  drives (internal + USB) into:
#      %USERPROFILE%\Media\Videos
#      %USERPROFILE%\Media\Photos
#  - Dedupe is by SHA256 content hash (when a duplicate is
#    found, the copy already in Media is REPLACED by the one
#    just found - same content, freshest copy wins).
#  - Windows system folders are never copied from and never
#    deleted: \Windows, \WinSxS, \Windows.old, \Program Files,
#    \Program Files (x86), \ProgramData, $Recycle.Bin,
#    System Volume Information.
#  - OneDrive cloud-only placeholders (not downloaded) are
#    flagged and counted separately - they are NOT copied and
#    NOT counted as consolidated.
#  - NOTHING is deleted by the normal run.
#
#  DELETION IS A SEPARATE, LOCKED STEP:
#      powershell -ExecutionPolicy Bypass -File .\legion-media-consolidation.ps1 -DeleteOriginals
#  It unlocks only when:
#    1. a copy run has finished and saved its totals, AND
#    2. that run reported ZERO cloud-only files still pending, AND
#    3. you type the saved after-totals back exactly when asked.
#  Even then it only sends an original to the Recycle Bin when
#  its hash is verified present in Media, and it never touches
#  OneDrive folders or Windows system folders.
# ============================================================

param([switch]$DeleteOriginals)

$ErrorActionPreference = 'Continue'

$MediaRoot = Join-Path $env:USERPROFILE 'Media'
$VideoDir  = Join-Path $MediaRoot 'Videos'
$PhotoDir  = Join-Path $MediaRoot 'Photos'
$StateFile = Join-Path $MediaRoot '_consolidation-state.json'

$VideoExt = @('.mp4','.mov','.mkv','.avi','.wmv','.m4v','.webm','.3gp','.mts','.m2ts','.flv')
$PhotoExt = @('.jpg','.jpeg','.png','.gif','.heic','.heif','.bmp','.tif','.tiff','.webp','.dng','.cr2','.nef','.arw','.raw')

# Path fragments that are always excluded (copy AND delete)
$ExcludeFragments = @(
    '\Windows\',
    '\WinSxS\',
    '\Windows.old\',
    '\Program Files\',
    '\Program Files (x86)\',
    '\ProgramData\',
    '\$Recycle.Bin\',
    '\System Volume Information\'
)

function Test-Excluded([string]$Path) {
    foreach ($frag in $ExcludeFragments) {
        if ($Path -like "*$frag*") { return $true }
    }
    return $false
}

function Test-CloudOnly($File) {
    # Offline (0x1000) or RecallOnDataAccess (0x400000) = placeholder, not on disk
    $a = [int]$File.Attributes
    return (($a -band 0x1000) -ne 0) -or (($a -band 0x400000) -ne 0)
}

function Get-MediaKind([string]$Path) {
    $ext = [IO.Path]::GetExtension($Path).ToLower()
    if ($VideoExt -contains $ext) { return 'video' }
    if ($PhotoExt -contains $ext) { return 'photo' }
    return $null
}

function Get-AllDrives {
    Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Root }
}

function Build-MediaIndex {
    $index = @{}
    foreach ($dir in @($VideoDir, $PhotoDir)) {
        if (Test-Path $dir) {
            Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
                try {
                    $h = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
                    $index[$h] = $_.FullName
                } catch {}
            }
        }
    }
    return $index
}

function Count-Media {
    $v = 0; $p = 0
    if (Test-Path $VideoDir) { $v = (Get-ChildItem -LiteralPath $VideoDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count }
    if (Test-Path $PhotoDir) { $p = (Get-ChildItem -LiteralPath $PhotoDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count }
    return @($v, $p)
}

# ------------------------------------------------------------
#  DELETE MODE (locked)
# ------------------------------------------------------------
if ($DeleteOriginals) {
    Write-Host ''
    Write-Host '=== DELETE ORIGINALS (locked step) ===' -ForegroundColor Yellow

    if (-not (Test-Path $StateFile)) {
        Write-Host 'LOCKED: no saved copy-run totals found. Run the pack normally first.' -ForegroundColor Red
        return
    }
    $state = Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json

    if ([int]$state.CloudOnly -gt 0) {
        Write-Host ("LOCKED: the last copy run flagged {0} OneDrive cloud-only file(s) not yet downloaded." -f $state.CloudOnly) -ForegroundColor Red
        Write-Host 'Download them in OneDrive (right-click the folders > Always keep on this device), re-run the pack normally, then try again.'
        return
    }

    Write-Host ("Saved totals from the copy run: Videos {0} | Photos {1}" -f $state.VideosAfter, $state.PhotosAfter)
    $typed = Read-Host 'Type the after-totals exactly as shown, like: 162 1450'
    if ($typed.Trim() -ne ("{0} {1}" -f $state.VideosAfter, $state.PhotosAfter)) {
        Write-Host 'LOCKED: totals do not match. Nothing deleted.' -ForegroundColor Red
        return
    }

    $index = Build-MediaIndex
    $deleted = 0; $kept = 0; $seen = 0
    Add-Type -AssemblyName Microsoft.VisualBasic

    foreach ($root in Get-AllDrives) {
        Get-ChildItem -LiteralPath $root -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
            $path = $_.FullName
            if ($path.StartsWith($MediaRoot, [StringComparison]::OrdinalIgnoreCase)) { return }
            if (Test-Excluded $path) { return }
            if ($path -like '*\OneDrive\*') { return }          # OneDrive originals are never deleted by this pack
            if (-not (Get-MediaKind $path)) { return }
            if (Test-CloudOnly $_) { return }
            $seen++
            try {
                $h = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
                if ($index.ContainsKey($h)) {
                    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
                    $deleted++
                } else { $kept++ }
            } catch { $kept++ }
        }
    }
    Write-Host ''
    Write-Host ("Done. Originals sent to Recycle Bin: {0} | Left in place (not in Media): {1} | Media files checked against: {2}" -f $deleted, $kept, $seen)
    Write-Host 'Everything deleted is in the Recycle Bin - empty it only when you are sure.'
    return
}

# ------------------------------------------------------------
#  COPY MODE (normal run - deletes nothing)
# ------------------------------------------------------------
New-Item -ItemType Directory -Force -Path $VideoDir, $PhotoDir | Out-Null

$before = Count-Media
Write-Host ''
Write-Host '=== Legion Media Consolidation ===' -ForegroundColor Cyan
Write-Host ("BEFORE:  Videos {0} | Photos {1}  (already in Media)" -f $before[0], $before[1])

$index = Build-MediaIndex
Write-Host ("Indexed {0} unique file(s) already in Media." -f $index.Count)

$copiedV = 0; $copiedP = 0; $dupes = 0; $replaced = 0; $cloud = 0; $errors = 0; $scanned = 0
$cloudList = New-Object System.Collections.Generic.List[string]

foreach ($root in Get-AllDrives) {
    Write-Host ("Scanning {0} ..." -f $root)
    Get-ChildItem -LiteralPath $root -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
        $path = $_.FullName
        if ($path.StartsWith($MediaRoot, [StringComparison]::OrdinalIgnoreCase)) { return }
        if (Test-Excluded $path) { return }
        $kind = Get-MediaKind $path
        if (-not $kind) { return }

        if (Test-CloudOnly $_) {
            $cloud++
            $cloudList.Add($path)
            return
        }

        $scanned++
        if ($scanned % 200 -eq 0) { Write-Host ("  ... {0} media files checked" -f $scanned) }

        try {
            $h = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
        } catch { $errors++; return }

        if ($index.ContainsKey($h)) {
            # Duplicate: replace the copy in Media with the one just found
            $existing = $index[$h]
            try {
                if (Test-Path -LiteralPath $existing) {
                    Copy-Item -LiteralPath $path -Destination $existing -Force -ErrorAction Stop
                    $replaced++
                } else {
                    $destDir2 = if ($kind -eq 'video') { $VideoDir } else { $PhotoDir }
                    $dest2 = Join-Path $destDir2 ([IO.Path]::GetFileName($path))
                    Copy-Item -LiteralPath $path -Destination $dest2 -Force -ErrorAction Stop
                    $index[$h] = $dest2
                    $replaced++
                }
            } catch { $errors++ }
            $dupes++
            return
        }

        $destDir = if ($kind -eq 'video') { $VideoDir } else { $PhotoDir }
        $name = [IO.Path]::GetFileName($path)
        $dest = Join-Path $destDir $name
        if (Test-Path -LiteralPath $dest) {
            $base = [IO.Path]::GetFileNameWithoutExtension($name)
            $ext  = [IO.Path]::GetExtension($name)
            $dest = Join-Path $destDir ("{0}_{1}{2}" -f $base, $h.Substring(0,8), $ext)
        }
        try {
            Copy-Item -LiteralPath $path -Destination $dest -ErrorAction Stop
            $index[$h] = $dest
            if ($kind -eq 'video') { $copiedV++ } else { $copiedP++ }
        } catch { $errors++ }
    }
}

$after = Count-Media

$stateObj = [ordered]@{
    RunDate     = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    VideosBefore = $before[0]
    PhotosBefore = $before[1]
    VideosAfter  = $after[0]
    PhotosAfter  = $after[1]
    CloudOnly    = $cloud
}
$stateObj | ConvertTo-Json | Set-Content -LiteralPath $StateFile -Encoding UTF8

Write-Host ''
Write-Host '=== RESULT ===' -ForegroundColor Cyan
Write-Host ("AFTER:   Videos {0} | Photos {1}  (in Media)" -f $after[0], $after[1])
Write-Host ("Copied new:  Videos {0} | Photos {1}" -f $copiedV, $copiedP)
Write-Host ("Duplicates found (same content already in Media): {0} | Media copies replaced by the found copy: {1}" -f $dupes, $replaced)
Write-Host ("Cloud-only OneDrive files flagged (NOT copied, NOT counted): {0}" -f $cloud)
if ($cloud -gt 0) {
    Write-Host 'Cloud-only files:' -ForegroundColor Yellow
    $cloudList | ForEach-Object { Write-Host ("  {0}" -f $_) }
    Write-Host 'Fix: in OneDrive, right-click those folders > Always keep on this device, wait for the download, then run this pack again.'
}
Write-Host ("Read errors: {0}" -f $errors)
Write-Host ''
Write-Host 'Nothing was deleted. When the AFTER totals look right and cloud-only is 0,'
Write-Host 'the separate -DeleteOriginals run unlocks for the scattered originals.'
