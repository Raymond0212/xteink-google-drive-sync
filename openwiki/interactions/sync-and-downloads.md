---
type: scenario-reference
title: Sync and download scenarios
description: Expected progress, notices, and persisted results for Drive list refresh, single and bulk transfers, and halt or failure.
tags: [interactions, sync, google-drive, transfer, cancellation]
verified:
  - by: openwiki/0.7.2
    at: 2026-12-09T04:55:53.733Z
sources:
  - id: openwiki-source-62d71933e70cc6005d4fde7d
    resource: repo://catalog.lua
  - id: openwiki-source-7bc0757a753af0774cfb81f0
    resource: repo://drive.lua
  - id: openwiki-source-afc6fb1dcc5f1ebeac3caf27
    resource: repo://index.lua
  - id: openwiki-source-a329c53139a3e7cc797d3c35
    resource: repo://lang/en.tsv
  - id: openwiki-source-7870342924d5a560c9bffc7c
    resource: repo://oauth.lua
  - id: openwiki-source-0dc84f92f8a8bc361e4bdd44
    resource: repo://sync_check.lua
  - id: openwiki-source-189918b53dc5c0e168be6226
    resource: repo://sync.lua
generated: { by: "codex", at: "2026-12-09T04:55:53.733Z" }
---

# Sync and download scenarios

## Refresh the Drive list

| When | What the user sees | What the app changes |
| --- | --- | --- |
| Choose header **Sync** on **Files** or **Settings**, with or without a saved list | The header shows progress and the halt icon. The existing list remains available while the same source is refreshed. | Scan the selected local destination first. Establish authorization, resolve or verify the configured Drive folder, and retrieve every listing page. |
| The first destination scan fails | **Operation incomplete** with the local failure. | Stop before any Drive request. The cached Drive rows remain available. |
| The full list is fetched and saved, and the final local presence check succeeds | **Drive list updated** with counts of present and missing eligible files. A valid empty list shows **No items**. | Replace the cached catalog, rescan the destination, and count matching manifest names in the refreshed list. This route fetches only metadata. |
| Drive returns an inaccessible or missing folder, duplicate path segment, invalid data, or a listing above the limits | **Operation incomplete** with the available reason. An authorization failure can switch the header to **Re-Auth**. | The app adopts no partial new listing. It retains already loaded rows for the same source. |
| Cache write fails | **Operation incomplete**. | The app keeps the previous displayed rows because it adopts a new listing only after writing the cache. |
| Cache write succeeds and the final destination scan fails | **Operation incomplete** with the local error. | The new Drive list has already been saved. No presence summary is shown. |

The listing covers the configured folder's immediate children. It accepts up to 512 valid catalog entries and stops repeated pagination or a request chain that reaches its bound. The presence summary excludes folders, over-limit files, and entries without download metadata or an acceptable local name. It checks the recorded name's presence, so a row awaiting an update can still count as present. The **Files** pager uses cached rows. It is independent of network pagination.

## Download one file or run a bulk sync

| Action or condition | Result |
| --- | --- |
| Choose **Download** or **Sync file** on an individual confirmation | Refresh the full Drive list and locate the selected file again by Drive ID. If it has disappeared, show **Operation incomplete** with the not-found message. |
| Choose **Settings → Sync all files → Start sync** | Refresh the full Drive list and process its eligible immediate files. Work is serialized and only one run is active. |
| Cancel either confirmation | Close it without starting the transfer. |
| Managed copy already matches Drive | Skip its media request. A single-file run reports **Downloaded** if it became current before transfer. Bulk reports the count already up to date when nonzero. |
| Drive renamed the file, and saved length and checksum match the fresh metadata | Reuse the local bytes and retain the original saved timestamp and order. A successful single-file rename reports **Rename complete**. |
| A version changed or the local copy is missing | Stage the media in the app's folder. Verify both the response byte count and staged file length, then install and save the manifest. |
| The target has a managed owner for a different Drive ID, competing Drive names resolve to the same local name, or the destination changes during staging | Skip the conflicting item. Detectable conflicts contribute to **Sync finished with conflicts** when no later hard error ends the operation. |
| The file is ineligible | Bulk skips it and reports a skipped count when nonzero. A confirmed single transfer that no longer has an eligible selected row cannot install that file. |
| A single download or replacement commits successfully | **Download complete**. An applicable credential storage warning may accompany the notice. |
| The bulk queue finishes without conflicts or errors | **Sync complete** with applicable counts for added or updated, already up to date, renamed, and skipped items. |
| A hard network, byte-count, or storage error stops a transfer | **Operation incomplete** shows the error and any available partial totals. A mismatch found before installation stops that file before replacing the local copy. Earlier committed files remain available. See the recovery scenarios for errors after installation begins. |

Each media request gets a host deadline of up to **60 seconds**. That is independent of the **8 MiB** per-file eligibility limit. Metadata and token exchanges have their own Wi-Fi and connected-response deadlines. The queue waits 500 ms after the previous item before starting another. The app uses Drive's listed checksum as version metadata and checks downloaded byte counts.

## Halt and progress

| When the user chooses the halt icon | Result |
| --- | --- |
| While authorizing for a sync or fetching the catalog | Cancel the active authorization or catalog job and show **Sync halted**. Late callbacks cannot publish a partial catalog. |
| After the new catalog was saved, while the presence check is still running | Show **Sync halted** and stop the remaining presence checks. The completed catalog write remains in effect. |
| While downloading or waiting between items | Cancel the active download or timer when safe. Committed items are kept. |
| While storage recovery, a journaled install, a manifest save, or capacity eviction is settling | Record the stop request and let the affected step settle before stopping safely. |
| While the capacity prompt is dismissed and the run is paused | Stop the run. Use **Review storage** when the intent is to resume the existing run instead. |

The header uses a completed count and a dash before a total is known. A final halt notice includes completed and total items when the total was available. **OK** or Back closes the result notice.

- [Authorization and connection outcomes](startup-and-authorization.md)
- [Capacity, deletion and recovery outcomes](settings-and-storage.md)
- [Transfer and manifest internals](../workflows/sync-and-recovery.md)
