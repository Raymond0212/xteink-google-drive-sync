---
type: integration
title: Google Drive authorization and folder access
description: How Studio installation, Google OAuth Playground, private token storage and read-only Drive requests fit together.
tags: [google-drive, oauth, integration, configuration]
sources:
  - id: openwiki-source-62d71933e70cc6005d4fde7d
    resource: repo://catalog.lua
  - id: openwiki-source-5496e600e035097117701ce7
    resource: repo://docs/studio.configuration.json
  - id: openwiki-source-7bc0757a753af0774cfb81f0
    resource: repo://drive.lua
  - id: openwiki-source-afc6fb1dcc5f1ebeac3caf27
    resource: repo://index.lua
  - id: openwiki-source-04bf692444c27c00cc3f3625
    resource: repo://lib/auth_view.lua
  - id: openwiki-source-de018642df39ba5b0c571846
    resource: repo://lib/view_controls.lua
  - id: openwiki-source-7870342924d5a560c9bffc7c
    resource: repo://oauth.lua
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
generated: { by: "codex", at: "2026-12-09T04:34:55.636Z" }
verified:
  - by: openwiki/0.7.2
    at: 2026-12-09T04:34:55.636Z
---

# Google Drive authorization and folder access

## Install and authorize

The XTApp receives `CLIENT_ID`, `CLIENT_SECRET`, `AUTHORIZATION_CODE`, and `DRIVE_PATH` from Studio's pre-install configuration. For the first install, leave the one-time code blank. Use `/` for My Drive or an absolute folder path such as `/Books`. The [installation walkthrough](../../README.md#1-create-your-google-cloud-project-and-oauth-client) covers the Google Cloud and Studio setup together.

Use a web OAuth client with the exact redirect URI `https://developers.google.com/oauthplayground`. The first-run QR opens OAuth 2.0 Playground with the `drive.readonly` scope. When the app has client credentials, the QR includes them and displays a client-secret warning. Keep the QR, codes, and personalized install package private.

Authorize with the Google account that can read the folder. Copy the code from Playground Step 2 and give it to Studio for the second install. Leave the code exchange to the app. Open the reinstalled app and choose **Sync** in the header, or **Retry connection** if the QR screen is still open.

## Code exchange and refresh

- Before using a new code, the app checks that private storage can hold its encryption key. It exchanges the code at Google's token endpoint and requires a refresh token. The app stores credentials in an AES-GCM record bound to the client ID, with the key in private app storage.
- The record tracks the used code's SHA-256 identifier. Token refresh preserves both the code identifier and the catalog identity. A successful new code exchange changes the catalog identity, which prevents reuse of a prior account's active folder chain.
- On an explicit Drive request, the app refreshes an access token approaching expiry when device time is valid. It also attempts refresh and one retry after an initial HTTP 401. Turning on the device and opening the cached list does not refresh tokens.

## Folder requests and failure handling

Drive folder metadata, child listings, and file content use authenticated GET requests. OAuth code exchange and refresh are POST requests to the token endpoint. The application does not write to Drive. Folder resolution follows named path segments from My Drive and fails when a segment matches multiple folders. A cached folder chain is verified before reuse.

OAuth exchanges and catalog requests wait up to 30 seconds for Wi-Fi, then use an eight-second deadline once the connection is observed. Media downloads use the host's full 60-second request deadline.

A sync authorization failure shows a pop-up and exposes **Re-Auth** in the header. An expired or consumed code calls for a fresh code and another install. A redirect mismatch calls for checking the registered URI against the exact value above. The app's diagnostics report allowlisted outcomes, HTTP status, and timing. Use synthetic credentials when reproducing issues or taking preview captures.

- [Offline library and cached catalog](../architecture/offline-library.md)
- [XTApp Studio and regression testing](../testing/studio-and-regressions.md)
