---
type: workflow
title: Sync, storage, and interrupted writes
description: How a Drive listing becomes a local copy, when queued work stops, and how the device recovers interrupted installations.
tags: [sync, storage, recovery, workflow]
sources:
  - id: openwiki-source-ed746b2311e566820ea0b93b
    resource: repo://destination.lua
  - id: openwiki-source-7bc0757a753af0774cfb81f0
    resource: repo://drive.lua
  - id: openwiki-source-afc6fb1dcc5f1ebeac3caf27
    resource: repo://index.lua
  - id: openwiki-source-a329c53139a3e7cc797d3c35
    resource: repo://lang/en.tsv
  - id: openwiki-source-6e3aff794a9fb050188e4e21
    resource: repo://lang/zh.tsv
  - id: openwiki-source-6dd611d6481ba281da984065
    resource: repo://manifest_store.lua
  - id: openwiki-source-7870342924d5a560c9bffc7c
    resource: repo://oauth.lua
  - id: openwiki-source-cc9e822d2c672d769cd67599
    resource: repo://sync_files.lua
  - id: openwiki-source-c2038fb02ac8850c630b8ad4
    resource: repo://sync_recovery.lua
  - id: openwiki-source-189918b53dc5c0e168be6226
    resource: repo://sync.lua
generated: { by: "codex", at: "2026-12-09T04:34:55.636Z" }
verified:
  - by: openwiki/0.7.2
    at: 2026-12-09T04:34:55.636Z
---

# Sync, storage, and interrupted writes

## Build and run the queue

Use the header **Sync** control to scan the destination, fetch the Drive listing, and check local presence. Select a file or choose **Settings → Sync all files** to download content.

A confirmed individual download or **Settings → Sync all files** refreshes the configured Drive list first. Single-file selection is matched by Drive ID in that fresh listing. The queue accepts immediate children with downloadable metadata, a valid local name, and a listed size up to **8 MiB**. Entries already current are counted and skipped. Destination names are compared case-insensitively for ownership and conflict checks.

An existing file can be reused for a rename when its size and saved Drive checksum still match the listing. The rename retains the original download timestamp and order. A changed version uses a media download into `__drive_sync_stage.tmp` in the app folder. Each media request gets at most 60 seconds from the host. The app applies the 8 MiB eligibility rule independently of that deadline. Before installation, both the response byte count and the staged size must match the listed size. This check verifies length. The manifest records the Drive listing's `md5Checksum` as version metadata, and the transfer performs no local MD5 calculation or separate checksum request.

The app serializes work and waits 500 ms before starting another queued item. The header shows queue progress and a halt button while the list remains available. A halt cancels an in-flight transfer when safe. If a manifest write, pending install, or eviction is in progress, the operation marks the run as cancelling and lets that step settle before stopping. Already committed downloads remain available. A successful single download shows **Download complete**. Bulk sync reports totals, including a count of skipped items when applicable.

## Install and commit

1. Recheck the destination size against the value observed earlier. An unexpected change becomes a conflict.
2. Back up an existing target and, when needed, the original under a renamed source. Persist a pending manifest record that identifies the destination, new entry and applicable backups.
3. Copy staged bytes into the destination, then remove the old name for a rename. Local copy work yields in bounded chunks.
4. Commit the new manifest entry and clear the pending record. Remove temporary files after the commit succeeds.

The version 4 manifest stores pages plus an index in private app storage. Changed pages are staged before publishing an index that points to them. A restart can read those staged pages and finish promoting them. The loader also accepts older supported manifest formats and converts them to its current in-memory record layout.

## Recover and manage storage

During startup or before new transfers, a pending journal can complete an install from the stage or restore the previous file from backup. When a target already contains bytes, recovery can compare its prefix with the stage or backup in chunks. Unknown content can produce a recovery conflict without overwriting it. Files involved in a pending install are unavailable for reader handoff until recovery settles.

The default destination is `/AppFiles/google-drive`. On supported devices, selecting a parent under Downloads, Documents, or Public creates a `google-drive` child directory there. Managed records are scoped to each destination. The **300-file** capacity limit is across destinations. When verified-present older copies need to be removed for space, the UI asks before evicting them. Deletion and eviction affect the device only.

- [Offline library and cached catalog](../architecture/offline-library.md)
- [Google Drive authorization and folder access](../integrations/google-drive-authorization.md)
- [XTApp Studio and regression testing](../testing/studio-and-regressions.md)
