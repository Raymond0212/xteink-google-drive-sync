# Changelog

## Unreleased

## 0.2.13 - 2026-12-13

- Enabled Sync on the first frame when local storage is ready, avoiding a redundant idle redraw. Interrupted writes still finish before Sync becomes available.
- Reduced startup font rendering work on X4 firmware by using built-in fonts for interface controls, notices, and authorization instructions.

## 0.2.12 - 2026-12-09

- Clarified the Google OAuth QR instructions in English and Simplified Chinese. The screen now explains how to authorize access, copy the code from Step 2 without exchanging it for tokens, and reinstall with the code.
- Added this changelog and made its update part of every commit.

## 0.2.11

First version recorded in this repository.

- Browse a Google Drive folder with read-only access. Returning launches open the cached catalog, and downloaded files can be opened offline.
- Download individual files or sync all missing and updated files. The app supports up to 300 synced files and an 8 MiB limit per file.
- Check local file presence with the header's **Sync** action. It scans the destination before refreshing the catalog and uses Drive's checksum metadata to track file versions.
- Connect through Google OAuth 2.0 Playground and use the app in English or Simplified Chinese.
