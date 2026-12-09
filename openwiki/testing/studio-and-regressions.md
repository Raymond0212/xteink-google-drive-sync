---
type: testing
title: XTApp Studio and regression testing
description: Local regression checks, offline X4 browser preflight, XTApp Studio validation and final source synchronization for Google Drive Sync.
tags: [testing, xtapp, studio, regressions]
verified:
  - by: openwiki/0.9.0
    at: 2026-12-09T05:25:15.566Z
sources:
  - id: openwiki-source-4e0907c2cdcc8ee0ae5aeeb5
    resource: repo://.tests/request_deadlines.lua
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-a329c53139a3e7cc797d3c35
    resource: repo://lang/en.tsv
  - id: openwiki-source-6e3aff794a9fb050188e4e21
    resource: repo://lang/zh.tsv
  - id: openwiki-source-04bf692444c27c00cc3f3625
    resource: repo://lib/auth_view.lua
  - id: openwiki-source-12e84f58df6892557ba2d0ed
    resource: repo://lib/tr.lua
  - id: openwiki-source-de018642df39ba5b0c571846
    resource: repo://lib/view_controls.lua
  - id: openwiki-source-779ba13fab85c50a80c815bb
    resource: repo://x4-drive-simulator.html
generated: { by: "codex", at: "2026-12-09T05:25:15.566Z" }
---

# XTApp Studio and regression testing

## Local validation

Run these commands at the app root with Lua 5.5 available on your path.

```sh
luac -p ./*.lua ./lib/*.lua
lua .tests/request_deadlines.lua
python3 -m json.tool manifest.json >/dev/null
diff -u <(cut -f1 lang/en.tsv | sort) <(cut -f1 lang/zh.tsv | sort)
```

The last command uses a shell with process substitution, such as Bash or Zsh. The app keeps user-facing copy in the two TSV files and looks up strings through `lib/tr.lua`. The standalone Lua harness uses synthetic data and mocks XTApp storage, networking, timers, and UI.

| Scenario | Expected result |
| --- | --- |
| Returning offline launch | The cached list is visible and startup makes zero network calls. |
| Header **Sync** | The destination listing is scanned before the first Drive request. The app fetches all listing pages, then counts present and missing files from the new catalog without reading book contents or downloading file data. |
| Failed or halted catalog refresh | The previous rows remain available during a failed or halted fetch. A failed destination scan prevents Drive requests. |
| Download deadline and notice | The host gets 60 seconds for each media request. A completed single download shows **Download complete** in English and the equivalent Chinese title. |
| File-row actions | A tap on a current copy hands off to the reader. A changed row prompts for sync. Holding a saved row offers local deletion and asks before deleting. |
| Saved-row highlight | A saved row uses a full-width dot pattern, a solid focus state, and a solid fallback where patterns are unavailable. An unsaved row keeps the plain background. |
| Same or changed remote metadata | Unchanged copies are skipped. A changed checksum can trigger a staged download. An incorrect byte count is rejected before installation. |
| Cancellation and interruption | A halt preserves completed work. Test a halt between items and an interruption after a pending journal is saved. Verify recovery and the final manifest. |
| Expired authorization | A Drive operation can report the failure in a pop-up and expose **Re-Auth** while the cached view remains available. |

## Browser simulator preflight

After local validation, open [`x4-drive-simulator.html`](../../x4-drive-simulator.html) from the app root in a browser with WebAssembly support. Run this preflight before the official Studio tests and final Studio synchronization.

The HTML embeds the app's Lua entry point, modules, and English and Simplified Chinese translations. The WebAssembly runtime executes the embedded Lua. A browser host routes input to the Lua handlers and renders the drawing commands, with synthetic Drive, OAuth, SD storage, and reader handoff. The footer identifies the embedded source snapshot. Refresh the snapshot when Lua or translations change, then reopen the HTML. The embedded `sources` data holds `entry`, the app modules in `modules`, and the TSV strings in `lang`. Keep the simulator's `sim_ui` module, mock `host`, and WebAssembly runtime when refreshing those app inputs.

1. On **X4 Classic**, use the arrow keys, Enter, and Esc, or the on-screen keys. Check row focus and both directions of the pager. Hold OK on a downloaded row to open **File actions**.
2. On **X4 Pro**, tap and hold rows, test the pager, and check dialog buttons and the halt control. Switch **Device language** between English and Simplified Chinese and check that the affected text and controls fit.
3. Choose a fixture under **Scenario** and repeat the affected path. **Relaunch** keeps mock device files, **Reset scenario** restores the fixture, and each model keeps its own session while the page is open.

| Scenario | Check in the browser |
| --- | --- |
| Returning device with a mixed catalog or no Wi-Fi | **Files** opens with zero mock requests. In the mixed catalog, header **Sync** logs a storage scan before the first mock Drive request. Paging alone leaves the request count unchanged. |
| Mixed catalog transfers | Try a download, a replacement, or a Drive rename. Start **Settings → Sync all files** and halt the queue while it runs. |
| First install or revoked access | Check the QR instructions, retry or reauthorization controls, and the available **Reinstall with demo code** action. |
| Wrong byte count, storage limit, or interrupted install | Check the error, capacity confirmation, or startup recovery. Use **Device activity** to follow mock requests and journal commits. |

Use the official Studio preview for firmware rendering and input checks. Verify physical QR scanning, system reader handoff, and live Drive authorization and transfers separately.

## Studio simulator

Use the official XTApp Studio MCP. Run `run_xtapp_preview` with the absolute app root and select **X4 Classic** or **X4 Pro**. Open the exact returned preview URL and use `get_xtapp_preview_status` to confirm that the app is running. Drive Classic navigation with `send_xtapp_preview_input` and Pro touch with `send_xtapp_preview_touch`. Use preview app-file tools for synthetic fixtures, `capture_xtapp_preview` for rendered frames, and `inspect_xtapp_preview_context` for runtime and layout diagnostics.

Check that the header **Sync** action can load a new catalog and refresh an existing one on both tabs. Compare saved and unsaved rows, use a Pro tap to open a current sample, and use a Pro hold to open the deletion menu. Use a Classic key press to check focus. Exercise menu and pager focus, then page through **Files** while a synthetic transfer is running. Check the count and halt button, and verify the completion, cancellation, or authorization pop-up. On the retry screen in English and Simplified Chinese, check the Step 2 reference, secret warning, reinstall instruction, and action buttons beneath the QR code. The layout measures this copy and gives the QR image the remaining vertical space.

## Device verification and final sync

A simulator run verifies the rendered UI and supported synthetic flows. Track physical QR scanning, live Drive authorization and downloads, and reader handoff as separate device/account checks. Use sample files and synthetic credentials for shared captures.

After the last app change, sync the root to Studio and confirm the accepted revision. Keep the sync scoped to the Studio project associated with this checkout.

- [Contributor guide](../../AGENTS.md)
- [Sync, storage, and interrupted writes](../workflows/sync-and-recovery.md)
- [Google Drive authorization and folder access](../integrations/google-drive-authorization.md)
