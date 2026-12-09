---
type: architecture
title: Offline library and cached catalog
description: How Google Drive Sync presents its cached folder, checks device copies and opens files while offline.
tags: [architecture, catalog, offline, xtapp]
verified:
  - by: openwiki/0.9.0
    at: 2026-12-09T05:26:42.719Z
sources:
  - id: openwiki-source-62d71933e70cc6005d4fde7d
    resource: repo://catalog.lua
  - id: openwiki-source-afc6fb1dcc5f1ebeac3caf27
    resource: repo://index.lua
  - id: openwiki-source-a329c53139a3e7cc797d3c35
    resource: repo://lang/en.tsv
  - id: openwiki-source-618e22dc041bd6e21d26e14c
    resource: repo://lib/files_view.lua
  - id: openwiki-source-de018642df39ba5b0c571846
    resource: repo://lib/view_controls.lua
  - id: openwiki-source-0dc84f92f8a8bc361e4bdd44
    resource: repo://sync_check.lua
  - id: openwiki-source-189918b53dc5c0e168be6226
    resource: repo://sync.lua
generated: { by: "codex", at: "2026-12-09T04:59:10.957Z" }
---

# Offline library and cached catalog

Returning launches open **Files** from persistent local state. A launch loads the selected destination, the download manifest, the authorization cache, and the cached Drive catalog. It lists files in the destination locally and schedules storage recovery after the first draw. A first visit without stored authorization, a manifest, or a loaded catalog shows the authorization QR screen. This launch path does not check Drive connectivity.

## What each source of state represents

| Source | Meaning |
| --- | --- |
| `drive-catalog.json` | A scoped snapshot of Drive entries and listing metadata. The cache key combines the authorization cache identity with the configured Drive path. |
| Download manifest | Records managed copies by destination and Drive file ID. Each record ties a local name and downloaded version to that Drive entry. |
| Destination listing | Shows which local names currently exist and supplies their sizes. Removing a file from the device can therefore change its status even if its manifest record remains. |

If the app has no authorization record, an existing catalog for the same configured path can still be displayed offline. In that case the old folder chain is unavailable for requests. When an authorization record exists, a catalog with a different identity is rejected.

## Browsing, checking, and refreshing

Each file row shows the title and status on the first line. The second line shows the saved timestamp when available and the Drive modification timestamp in UTC when available. Rows with a saved copy have a fine dot pattern across the background and a dark bar on the left. Key focus switches a saved row to white text on black. Runtimes without pattern support use a solid dark fill and a focus outline. When several pages are needed, the native `ui:pager` sits at the bottom and changes the page of the cached list.

The header **Sync** action first scans the selected destination. If the scan succeeds, it fetches the complete Drive listing and saves it to the catalog cache. The app then checks the refreshed Drive IDs against the manifest and current local names in batches of 16 and reports present and missing eligible files. This compares metadata and leaves file contents untouched. A copy can count as present while its row reports that Drive has a newer version.

A full refresh resolves or verifies the configured folder and collects its immediate children. A failed or halted fetch leaves the previous catalog rows available. Confirmed single and bulk transfers also fetch the latest catalog before selecting files to download. Folder rows provide context, while transfers cover eligible files directly inside the configured folder.

## File row actions

| Row state | Tap or OK | Touch and hold |
| --- | --- | --- |
| Current local copy | Open the file in the system reader. | **Delete local file**, followed by a confirmation. |
| Local copy with a Drive update or rename | Confirm syncing this file. | **Delete local file**, followed by a confirmation. |
| Eligible file with no local copy | Confirm downloading this file. | No menu. |
| Folder | Explain that the app syncs files directly inside the configured folder. | No menu. |
| Name conflict or unavailable file | Show the relevant name-conflict or unavailable-file notice. | Offer **Delete local file** only when a managed copy exists. |

The reader opens eligible files in the default app folder directly. For a custom destination, the app prepares or reuses a local reader copy in the app folder.

- [Sync, storage, and interrupted writes](../workflows/sync-and-recovery.md)
- [Google Drive authorization and folder access](../integrations/google-drive-authorization.md)
- [Quickstart](../quickstart.md)
