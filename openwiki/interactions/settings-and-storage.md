---
type: scenario-reference
title: Settings and local storage scenarios
description: Outcomes for choosing a destination, deleting local copies, approving capacity cleanup, and recovering interrupted writes.
tags: [interactions, settings, storage, deletion, recovery]
verified:
  - by: openwiki/0.7.2
    at: 2026-12-09T04:55:53.733Z
sources:
  - id: openwiki-source-ed746b2311e566820ea0b93b
    resource: repo://destination.lua
  - id: openwiki-source-afc6fb1dcc5f1ebeac3caf27
    resource: repo://index.lua
  - id: openwiki-source-618e22dc041bd6e21d26e14c
    resource: repo://lib/files_view.lua
  - id: openwiki-source-c2038fb02ac8850c630b8ad4
    resource: repo://sync_recovery.lua
  - id: openwiki-source-189918b53dc5c0e168be6226
    resource: repo://sync.lua
generated: { by: "codex", at: "2026-12-09T04:55:53.733Z" }
---

# Settings and local storage scenarios

## Choose where downloads go

| Action or condition | Visible result | Local effect |
| --- | --- | --- |
| Open **Settings** while idle | The selected path appears under **Download location** next to the bulk sync action. | The path applies to new installs and determines which managed files the list marks as present. |
| Activate **Download location** | The SD card picker opens at its root. With shared-folder support it lists **Downloads**, **Documents**, and **Public**. The root always offers **Use default location**. | Browsing uses local storage only. |
| Activate a folder, an ordinary file, or a page control | A folder opens and resets its page. An ordinary file leaves the picker in place. The pager changes the visible items. | Browsing does not move files. |
| Choose **Parent folder**, **Cancel**, or Back | In a child folder, return to the parent. At the picker root, return to **Settings**. | The existing selection is kept. |
| Choose **Use this folder** | **Settings** returns and reports **Download location saved** after the destination scan succeeds. | The app creates a `google-drive` folder under the chosen parent and saves the resulting path. Previously downloaded copies stay at their original destinations. |
| Choose **Use default location** | **Settings** returns with the default path after a successful save and scan. | The selected path becomes `/AppFiles/google-drive`. |
| The picker or path is inaccessible, invalid, or cannot be saved | **Operation incomplete** reports the available reason. If only the scan after saving fails, the app still uses the newly saved path. | A failed settings write keeps the old selection. The new child folder may already have been created before a failure saving its path. |
| The app is busy or has a pending file install | The download-location control is disabled during work. If a pending install remains when applying a choice, **Operation incomplete** reports recovery is needed and returns to **Settings**. | The pending operation blocks the location change. |
| A saved location is invalid or the runtime cannot open its folder handle at launch | **Files** and **Settings** use the default location. | The previous location record is left in storage until a new choice is saved. |

## Delete a local copy

| Action or condition | Result |
| --- | --- |
| Hold a present managed row and choose **Delete local file** | A second confirmation shows the filename and explains that the Drive copy will be kept. |
| Choose Back in the action menu or Cancel/Back in the confirmation | Close the dialog and return to **Files** with the copy in place. |
| Confirm and local deletion succeeds | **Local file deleted.** The app removes the local copy and its managed record, clears a matching reader copy when possible, and leaves the catalog row available for download. The operation uses no Drive write. |
| No managed copy is present when the confirmed action is evaluated | The app reports success without attempting file removal. |
| A recovery journal blocks deletion, or file removal or the manifest write fails | **Operation incomplete** reports the failure. If the file was removed before a manifest-write failure, it remains removed. |

## Make room during a sync

The app limits the managed library to **300** files across destinations. It counts records in a destination it could not inspect, but picks cleanup candidates only from verified-present files. Candidates are ordered by recorded download order with timestamp and stable tie-breakers for older records.

| Condition or action | Result |
| --- | --- |
| A bulk run starts over the limit or a new copy would exceed it | **Local file limit reached** requests permission to remove the oldest required copies. If the app cannot verify enough candidates, the run ends with **Operation incomplete**. |
| Choose **Back** or press the Back key on the capacity prompt | Close the prompt while keeping the queue paused. **Settings → Review storage** reopens it. Use the header halt control to abandon the paused run. |
| Choose **Delete and continue** for an incoming file | The app first downloads and validates the staged file. It then removes the approved old copies and installs the new file. A failed download before cleanup preserves those copies. |
| Choose **Delete and continue** during the bulk pre-run check | The app removes the approved copies before continuing to the first queued item. |
| Cleanup stops after some files were already removed | The app persists completed removals where possible and reports the error. Files already removed stay deleted locally. |

## Recover after an interruption

Startup completes pending manifest work after the first frame. Before a new transfer, the app also checks for an interrupted install. Affected copies are unavailable to open while the install journal is pending.

| Stored state | Result |
| --- | --- |
| A staged install is complete, or the partially written target matches the staged bytes | Finish the install and commit the new manifest entry. |
| The staged copy is unavailable but the target can be safely kept or restored from backup | Keep or restore the previous file, then clear the pending entry. |
| The target or rename source contains unrelated bytes, or the required stage and backup cannot establish a safe outcome | Keep the recovery data and show a recovery conflict or recovery-needed error. The app leaves the conflicting local data in place. |
| The manifest is invalid or private storage cannot finish its pending writes | **Operation incomplete** reports the error. Deletion or further transfers can remain blocked until storage and recovery succeed. |

- [File list and reader outcomes](files-and-reader.md)
- [Transfer and halt outcomes](sync-and-downloads.md)
- [Install journal and recovery mechanics](../workflows/sync-and-recovery.md)
