---
type: quickstart
title: Google Drive Sync quickstart
description: Install the Xteink Google Drive XTApp, browse its offline library and choose the right documentation for common tasks.
tags: [quickstart, google-drive, xtapp, offline]
sources:
  - id: openwiki-source-7bc0757a753af0774cfb81f0
    resource: repo://drive.lua
  - id: openwiki-source-afc6fb1dcc5f1ebeac3caf27
    resource: repo://index.lua
  - id: openwiki-source-de018642df39ba5b0c571846
    resource: repo://lib/view_controls.lua
  - id: openwiki-source-b25e71362ad2d0521bb4e04c
    resource: repo://manifest.json
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
  - id: openwiki-source-0dc84f92f8a8bc361e4bdd44
    resource: repo://sync_check.lua
  - id: openwiki-source-189918b53dc5c0e168be6226
    resource: repo://sync.lua
generated: { by: "codex", at: "2026-12-09T04:55:53.733Z" }
verified:
  - by: openwiki/0.7.2
    at: 2026-12-09T04:55:53.733Z
---

# Google Drive Sync quickstart

Google Drive Sync is an Xteink Lua XTApp that lists the immediate contents of one configured Google Drive folder. It keeps managed copies on the device and provides read-only Drive access. The checked-in manifest uses XTApp Lua API **2.41**.

## Get a file onto the reader

1. Follow the [installation walkthrough](../README.md#1-create-your-google-cloud-project-and-oauth-client) to configure a Google OAuth web client, install the XTApp with the desired folder path, and obtain an authorization code from the device's QR flow.
2. Reinstall the same app with the authorization code. Open **Files** and choose **Sync** in the header to load the catalog. If the authorization screen is open, choose **Retry connection** when available.
3. Select an eligible file to download it, or choose **Settings → Sync all files** to download missing files and apply Drive updates across the folder.
4. Tap a current downloaded file in **Files** to open it directly. Reader handoff supports EPUB, TXT, XTC, XTCH, and XTCZ when the device can open the selected file. If Drive has an update, tapping the row asks whether to sync that file. Hold a row with a local copy to find **Delete local file**.

Keep credentials, authorization codes, and credential-bearing QR codes private.

## Choose the right action

| Action | What it does |
| --- | --- |
| Open **Files** on a returning launch | Browse the saved list and open device copies without contacting Drive. |
| Header **Sync** | Scan the download destination, fetch the latest Drive listing, and report which eligible files are present or missing. |
| **Sync all files** | Refresh the listing and run the transfer queue in the background. The top-right control shows progress and can halt the queue. |
| **Re-Auth** | Return to the authorization screen after a Drive operation encounters an authorization error. |

## Interaction scenarios

These pages describe expected outcomes from the current implementation. For test coverage and instructions, see [XTApp Studio and regression testing](testing/studio-and-regressions.md).

| I want to know what happens when I… | Scenario reference |
| --- | --- |
| Open the app offline, scan the QR code, retry, or reauthorize | [Startup and authorization](interactions/startup-and-authorization.md) |
| Browse, tap, or hold a file row, or hand a saved file to the reader | [File list and reader](interactions/files-and-reader.md) |
| Refresh the list, download, sync all, or halt | [Sync and downloads](interactions/sync-and-downloads.md) |
| Change destination, remove a copy, hit the local limit, or recover a write | [Settings and local storage](interactions/settings-and-storage.md) |

## Find a topic

| I want to… | Read |
| --- | --- |
| Understand what is available offline or why a row shows a particular status | [Offline library and cached catalog](architecture/offline-library.md) |
| Change a download destination or investigate a failed, halted, or interrupted sync | [Sync, storage, and interrupted writes](workflows/sync-and-recovery.md) |
| Set up a Google OAuth client or fix an expired code | [Google Drive authorization and folder access](integrations/google-drive-authorization.md) |
| Check a Lua change, drive the Studio simulator, or verify the synced revision | [XTApp Studio and regression testing](testing/studio-and-regressions.md) |
