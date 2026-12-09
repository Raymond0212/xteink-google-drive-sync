# Google Drive Sync contributor guide

Work from the directory containing `manifest.json` and `index.lua`. The project currently declares XTApp Lua API `2.41` and is maintained in Codex on macOS. Check the public XTApp Lua contract before using or changing a runtime API. Treat an API version or permission change as a compatibility change.

## Development standards

- Before every commit, update [CHANGELOG.md](CHANGELOG.md) to summarize the changes in that commit. Stage the changelog with the related changes and verify that the staged diff includes the update before committing. Add pending changes under `Unreleased`. When releasing, move those entries into a dated section for the release version in `manifest.json`.
- Keep changes focused and reuse the existing modules. `index.lua` handles navigation and input, `lib/auth_view.lua` renders authorization screens, and `lib/view_controls.lua` builds shared controls. `oauth.lua` handles authorization, and `drive.lua` and `catalog.lua` handle Drive requests and listing. `sync.lua`, `sync_files.lua`, `sync_recovery.lua`, and `manifest_store.lua` handle transfers, journaling, and recovery. Put new screens in their own `require` modules and keep Lua files within Studio's recommended 800 lines and 30 KB.
- Keep Drive access read-only. Returning launches open the cached Google Drive catalog in **Files** without contacting Drive or refreshing OAuth. Page through the cached list using `ui:pager` and mark rows on the device. Use Drive for an explicit catalog refresh or transfer.
- Keep one sync operation active. The header shows progress and a halt control during work and **Re-Auth** after an authentication failure. Show outcomes in pop-ups and allow at least 500 ms between files in a download queue.
- The header's **Sync** action scans the selected destination before fetching Drive metadata, then checks presence against the saved manifest and refreshed Drive list. Use Drive's listed `md5Checksum` as version metadata. Check the transfer byte count and record the Drive checksum after a successful install. Keep local file hashing and extra checksum requests out of checking, transfers, and recovery.
- Preserve compatibility with existing manifests and interrupted writes. Keep staging and backups until the manifest commit succeeds. Serialize competing writes and guard against stale callbacks after cancellation. Preserve the existing 300-file and 8 MiB per-file limits.
- Keep drawing lightweight and split long work across callbacks. Use `lib/tr.lua` for user-facing strings and update `lang/en.tsv` and `lang/zh.tsv` together. Check text at the rendered width, including longer English strings and Simplified Chinese wrapping.
- Keep OAuth credentials, tokens, authorization codes, credential-bearing QR codes, and personal files private. Use synthetic credentials and sample files for fixtures and shared screenshots.

## XTApp Studio MCP

Use the official **XTApp Studio MCP** (`mcp__xtapp_studio`). The `xtapp-contracts` and `xtapp-open-preview` skills describe the contract and preview workflows.

- Use `search_xtapp_knowledge` for public API examples and constraints. Use `inspect_xtapp_preview_context` for Lua errors, layout diagnostics, and runtime logs.
- Run `run_xtapp_preview` with the absolute app root as `projectDir` and select `x4_classic` or `x4_pro` as needed. Keep the exact returned `previewUrl` open and use `get_xtapp_preview_status` to confirm the current source is running. If sign-in is required, have the user sign in on the official page. Keep preview sync scoped to the plugin-owned project for this directory.
- Use `send_xtapp_preview_input` for device keys and `send_xtapp_preview_touch` for Pro touch. Use `capture_xtapp_preview` for device screenshots. Use the preview app-file tools for simulator storage fixtures. The browser opens the preview page while Studio MCP drives the simulator.

## Testing

1. **Local validation.** From the app root, run `luac -p ./*.lua ./lib/*.lua` and `lua .tests/request_deadlines.lua` with Lua 5.5, then run `python3 -m json.tool manifest.json >/dev/null`. Check translation key parity when editing copy. For behavior changes, reproduce the issue with a focused Lua harness, mock the XTApp storage and network boundaries, and run the same check after the fix.
2. **Behavior regressions.** Exercise the affected paths with sample files. For startup and sync changes, cover offline launch, a missing local file, unchanged and updated Drive metadata, wrong byte counts, cancellation, authorization failure, and interrupted writes. Assert zero network requests during returning launch, a local scan before the first header **Sync** request, and zero local MD5 calculations.
3. **Browser simulator.** Before opening XTApp Studio, open [`x4-drive-simulator.html`](x4-drive-simulator.html) from the app root. It runs an embedded Lua snapshot with synthetic XTApp services. Refresh the embedded Lua and translations after app changes before relying on its results. Check X4 Classic key focus and paging, X4 Pro taps and holds, and the affected flows in English and Simplified Chinese. Use the scenario selector and activity log to check request order and errors. See [Browser simulator preflight](openwiki/testing/studio-and-regressions.md#browser-simulator-preflight).
4. **Studio simulator validation.** Preview UI changes on X4 Classic and X4 Pro. Check Classic key focus, Pro touch targets, and English and Simplified Chinese layouts. For OAuth changes, inspect the full Step 2 instruction, client-secret warning, reinstall instruction, and retry controls. Use Studio captures to verify clipping or overlap.
5. **Device and account validation.** Track physical QR scanning, actual reader handoff, and live Drive authorization and transfers separately from mock and simulator results. Report which checks ran and any checks that remain unverified.
6. **Final Studio sync.** After the last app change and validation, sync the app root to XTApp Studio and confirm that Studio accepted the current source and assets. Treat an existing file watcher as a convenience and verify the final revision before reporting completion. If the sync is blocked, report the exact Studio preview link and what is needed to complete it.

<!-- OPENWIKI:START -->

## OpenWiki

This repository has a generated `openwiki/` evidence index. It is optional just-in-time context, not required startup reading.

- Do not enumerate, preload, or search wikis at task start. Use retrieval when the user asks for it, when unfamiliar architecture or dependency behavior materially affects the task, or when source inspection leaves an important uncertainty. Stop once the question is grounded.
- When those conditions apply and OpenWiki retrieval tools are available, use `openwiki_search` for just-in-time context and `openwiki_read` for the relevant complete sections. If search returns `workspace_required`, ask which listed workspace to use and retry with its ID.
- Use `openwiki_list_workspaces` or `openwiki_list_wikis` when workspace membership itself needs to be discovered.
- If the retrieval tools are unavailable, read `openwiki/quickstart.md` and follow its links to the relevant pages.
- Treat source code and tests as authoritative. A brief's unknowns and review items are verification gaps, not automatic requirements.
- Prefer the narrowest quiet validation that proves the changed behavior. Preserve complete failure output.

The scheduled OpenWiki GitHub Actions workflow refreshes the repository wiki. Do not hand-edit generated OpenWiki pages unless explicitly asked; prefer updating source code/docs and letting OpenWiki regenerate.

<!-- OPENWIKI:END -->
