# legion-media-tools

Two PowerShell tools for tidying a Windows PC whose photos and videos are scattered across drives, folders and USB sticks. Both are safe by design: **nothing is deleted without hash verification and an explicit typed confirmation, and everything removed goes to the Recycle Bin.**

No personal data, no accounts, no hard-coded paths — everything runs off `%USERPROFILE%`, so anyone can use them as-is.

## 1. legion-media-consolidation.ps1

Gathers every personal video and photo from **all** drives (internal + USB) into one library:

- `%USERPROFILE%\Media\Videos`
- `%USERPROFILE%\Media\Photos`

What it does:

- Deduplicates by **SHA256 content hash** — when a duplicate is found, the copy already in Media is replaced by the one just found (freshest copy wins). Same name but different content keeps both.
- **The normal run deletes nothing.** It copies, then prints BEFORE/AFTER totals.
- OneDrive cloud-only placeholders (files not downloaded to the PC) are flagged and counted separately — never copied, never counted as consolidated.
- Windows system folders are never copied from and never deleted: `\Windows`, `\WinSxS`, `\Windows.old`, `\Program Files`, `\Program Files (x86)`, `\ProgramData`, `$Recycle.Bin`, `System Volume Information`.

Run it:

```powershell
powershell -ExecutionPolicy Bypass -File .\legion-media-consolidation.ps1
```

Deleting the originals afterwards is a **separate, locked step**:

```powershell
powershell -ExecutionPolicy Bypass -File .\legion-media-consolidation.ps1 -DeleteOriginals
```

It unlocks only when a copy run has finished, that run reported **zero** cloud-only files still pending, and you type the saved after-totals back exactly when asked. Even then, an original is sent to the Recycle Bin only when its hash is verified present in Media.

## 2. legion-delete-empty.ps1

Run **after** consolidation. Scans all drives for zero-byte files and empty folders (nested empties collapse, deepest first).

- Lists everything first and deletes nothing until you type `DELETE` at the prompt.
- Everything removed goes to the Recycle Bin — never a permanent delete.
- Skips Windows system folders and OneDrive cloud-only placeholders.

```powershell
powershell -ExecutionPolicy Bypass -File .\legion-delete-empty.ps1
```

Just want the list, with no deletion at all:

```powershell
powershell -ExecutionPolicy Bypass -File .\legion-delete-empty.ps1 -ListOnly
```

## Requirements and caveats

- Windows with PowerShell 5.1 or later.
- The system-folder exclusions assume standard Windows folder names.
- Media extensions covered: mp4, mov, mkv, avi, wmv, m4v, webm, 3gp, mts, m2ts, flv; jpg, jpeg, png, gif, heic, heif, bmp, tif, tiff, webp, dng, cr2, nef, arw, raw.

Use freely.

## Donations

If these tools saved you some time, donations are welcome in Monero (XMR):

```
4875Mj3ZVyXYiwhvcjnbNMWpqocBzyXDnL3bsBmkpJXcYLu4C6epuHwi4HyLwh9AJoJFNjfdxiKQnEHGQB5PKb5hK58mrro
```
