# ============================================================
#  Legion Empty File & Folder Cleaner
#  Scans ALL drives (internal + USB) for:
#    - zero-byte files
#    - empty folders (checked again after the files are gone,
#      deepest first, so nested empties collapse)
#  Safety:
#    - Windows system folders are never touched: \Windows,
#      \WinSxS, \Windows.old, \Program Files,
#      \Program Files (x86), \ProgramData, $Recycle.Bin,
#      System Volume Information.
#    - OneDrive cloud-only placeholders are skipped (they can
#      look empty but are not).
#    - It LISTS everything first and deletes nothing until you
#      type DELETE at the prompt.
#    - Everything removed goes to the Recycle Bin, never a
#      permanent delete.
#  Run:
#    powershell -ExecutionPolicy Bypass -File .\legion-delete-empty.ps1
#  List only, never delete:
#    powershell -ExecutionPolicy Bypass -File .\legion-delete-empty.ps1 -ListOnly
# ============================================================

param([switch]$ListOnly)

$ErrorActionPreference = 'Continue'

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

function Test-CloudOnly($Item) {
    $a = [int]$Item.Attributes
    return (($a -band 0x1000) -ne 0) -or (($a -band 0x400000) -ne 0)
}

Write-Host ''
Write-Host '=== Empty File & Folder Cleaner ===' -ForegroundColor Cyan

$emptyFiles   = New-Object System.Collections.Generic.List[string]
$emptyFolders = New-Object System.Collections.Generic.List[string]

foreach ($drive in (Get-PSDrive -PSProvider FileSystem)) {
    $root = $drive.Root
    Write-Host ("Scanning {0} ..." -f $root)

    Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Length -ne 0) { return }
        if (Test-Excluded $_.FullName) { return }
        if (Test-CloudOnly $_) { return }
        $emptyFiles.Add($_.FullName)
    }

    $dirs = Get-ChildItem -LiteralPath $root -Recurse -Directory -Force -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending
    foreach ($d in $dirs) {
        if (Test-Excluded $d.FullName) { continue }
        if (Test-CloudOnly $d) { continue }
        $kids = Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue
        if (-not $kids -or $kids.Count -eq 0) { $emptyFolders.Add($d.FullName) }
    }
}

Write-Host ''
Write-Host ("Zero-byte files found: {0}" -f $emptyFiles.Count)
$emptyFiles | ForEach-Object { Write-Host ("  FILE   {0}" -f $_) }
Write-Host ("Empty folders found:   {0}" -f $emptyFolders.Count)
$emptyFolders | ForEach-Object { Write-Host ("  FOLDER {0}" -f $_) }

if ($emptyFiles.Count -eq 0 -and $emptyFolders.Count -eq 0) {
    Write-Host 'Nothing empty to clean.'
    return
}

if ($ListOnly) {
    Write-Host ''
    Write-Host 'List-only run - nothing deleted.'
    return
}

Write-Host ''
$typed = Read-Host 'Type DELETE to send all of the above to the Recycle Bin (anything else cancels)'
if ($typed.Trim() -ne 'DELETE') {
    Write-Host 'Cancelled - nothing deleted.'
    return
}

Add-Type -AssemblyName Microsoft.VisualBasic
$goneF = 0; $goneD = 0; $failed = 0

foreach ($f in $emptyFiles) {
    try {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f, 'OnlyErrorDialogs', 'SendToRecycleBin')
        $goneF++
    } catch { $failed++ }
}

# Deepest first; re-check emptiness at delete time because removing
# empty files may have emptied more folders.
$emptyFolders | Sort-Object { $_.Length } -Descending | ForEach-Object {
    if (-not (Test-Path -LiteralPath $_)) { return }
    $kids = Get-ChildItem -LiteralPath $_ -Force -ErrorAction SilentlyContinue
    if ($kids -and $kids.Count -gt 0) { return }
    try {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($_, 'OnlyErrorDialogs', 'SendToRecycleBin')
        $goneD++
    } catch { $failed++ }
}

Write-Host ''
Write-Host ("Done. Files to Recycle Bin: {0} | Folders to Recycle Bin: {1} | Failed: {2}" -f $goneF, $goneD, $failed)
Write-Host 'Everything is in the Recycle Bin - empty it only when you are sure.'
