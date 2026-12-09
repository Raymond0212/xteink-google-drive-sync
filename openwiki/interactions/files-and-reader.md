---
type: scenario-reference
title: File list and reader scenarios
description: Expected Files navigation, row appearance, tap, hold, and reader handoff by local-copy and Drive state.
tags: [interactions, files, reader, offline, navigation]
sources:
  - id: openwiki-source-afc6fb1dcc5f1ebeac3caf27
    resource: repo://index.lua
  - id: openwiki-source-a329c53139a3e7cc797d3c35
    resource: repo://lang/en.tsv
  - id: openwiki-source-618e22dc041bd6e21d26e14c
    resource: repo://lib/files_view.lua
  - id: openwiki-source-de018642df39ba5b0c571846
    resource: repo://lib/view_controls.lua
  - id: openwiki-source-189918b53dc5c0e168be6226
    resource: repo://sync.lua
generated: { by: "codex", at: "2026-12-09T04:59:10.957Z" }
verified:
  - by: openwiki/0.9.0
    at: 2026-12-09T05:26:42.719Z
---

# File list and reader scenarios

## Browse and recognize file states

| Condition or action | Visible result and effect |
| --- | --- |
| No usable catalog has been saved for this session | **Files** shows **No saved Drive list**. Use the header action to load it when authorization and the destination are available. |
| The saved catalog is valid and empty | **Files** shows **No items**. |
| Choose **Files** or **Settings** | The selected tab opens. Switching tabs keeps the current file-list page. |
| The list needs multiple pages | The bottom pager changes the page of cached rows. Key navigation can page through the list as well. Neither action fetches Drive metadata. An out-of-range page from a previous view is clamped when the list shrinks. |
| A managed copy is present in the selected destination | The row gets a full-width dot pattern and a dark lead bar. A focused saved row uses white text on black. Runtimes without patterns use a dark fill and a separate focus outline. The fill can appear together with **Updated in Drive**. |
| A file shows timestamps | A saved timestamp comes from the local download record. The Drive timestamp comes from catalog metadata and is marked UTC. The app uses a shorter date format when the full line is too wide and labels missing Drive dates as unknown. |
| Press Back | A dialog dismisses first. From **Settings**, Back opens **Files**. With **Files** already visible and no dialog, the app leaves Back to the host. |

Presence is scoped to the selected destination. A copy needs a manifest record for the Drive ID, a matching filename in the local listing, and a name free of pending installation. A saved entry can show **Updated in Drive** when its recorded checksum or size differs, its local byte count differs, or Drive has renamed it. A missing local file can keep a manifest entry until a later transfer. The appearance reflects the last destination scan, and an attempted open checks the file again.

## Activate or hold a row

Activation means one tap or pressing OK on the focused row. The hold menu uses the UI library's long-press event.

| Row condition | Tap or OK | Long press |
| --- | --- | --- |
| Current managed copy | Open the local file in the system reader. | **File actions** offers **Delete local file**. |
| Managed copy with a newer or changed version in Drive | **Sync the Drive update?** explains that syncing replaces the local copy. **Sync file** starts the individual sync. | **Delete local file**. |
| Managed copy with a Drive rename | **Apply the Drive rename?** shows both names and explains that content updates will also be applied. **Sync file** starts the individual sync. | **Delete local file**. |
| Eligible file with no present managed copy | **Download this file?** shows the filename. **Download** starts individual sync. | Leaves the list in place. |
| Folder | A **Folder** notice explains that the app syncs files directly inside the configured folder. | Leaves the list in place. |
| Name conflict | **Operation incomplete** asks the user to move the other local file. | **Delete local file** appears only for a present managed copy. |
| Ineligible file or listed size over 8 MiB | **Operation incomplete** says **This file is unavailable for download.** A large item may still have a **Not downloaded** row label. | **Delete local file** appears only for a present managed copy. |

While work is busy, transfer and deletion actions are unavailable. Folder notices and opening a current row are handled before the general busy check. A modal disables the controls behind it. **Cancel** or Back closes a confirmation without starting its action. **OK** dismisses a notice.

## Reader outcomes

| Condition | Result |
| --- | --- |
| Current file in the default app folder | The app checks reader support and hands the local file to the system reader without using Drive. Supported extensions are EPUB, TXT, XTC, XTCH, and XTCZ, subject to host support. |
| Current file in a custom SD destination | The app opens a matching reader copy from its own folder when the cached size and version match. Otherwise it prepares a new local reader copy and opens it. |
| The file disappears, is too large to open, or the storage operation fails | **Operation incomplete** reports the file change or storage error. |
| The system reader cannot handle the file, the app is preparing another reader copy, or this file is being evicted | **Operation incomplete** reports an unsupported format or a local operation in progress, as applicable. |

The Lua fixture checks tap-to-open, update confirmation after a catalog refresh, the deletion-only long-press menu, and highlighter fallback.

- [Sync and download outcomes](sync-and-downloads.md)
- [Deletion and local storage outcomes](settings-and-storage.md)
- [Offline library design](../architecture/offline-library.md)
