---
type: scenario-reference
title: Startup and authorization scenarios
description: Expected screens and outcomes for first launch, offline reopening, QR setup, retry, cancellation, and Drive authorization failures.
tags: [interactions, startup, authorization, oauth, offline]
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
  - id: openwiki-source-04bf692444c27c00cc3f3625
    resource: repo://lib/auth_view.lua
  - id: openwiki-source-de018642df39ba5b0c571846
    resource: repo://lib/view_controls.lua
  - id: openwiki-source-7870342924d5a560c9bffc7c
    resource: repo://oauth.lua
generated: { by: "codex", at: "2026-12-09T04:55:53.733Z" }
---

# Startup and authorization scenarios

## Launch and return

| Condition | What happens |
| --- | --- |
| First visit with no usable OAuth record, download manifest, or loaded Drive catalog | **Connect Google Drive** opens with an OAuth Playground QR code, setup instructions, and **Back**. A usable configured code can make **Retry connection** available on this first visit. |
| Returning visit, or a visit with saved app data | **Files** opens. The app reads saved authorization, the catalog and manifest, and the local file listing. Launch makes no Drive request and does not refresh the token. |
| Saved catalog exists but the token record is unavailable | A valid cache for the same configured Drive path can be browsed offline. Its saved folder chain is unavailable for requests. A later explicit operation handles authorization. |
| Configured path or authenticated catalog identity changes | The old cache does not qualify for the new source. An explicit refresh obtains the listing for the new source. Download records remain scoped to the selected local destination. |
| Startup storage recovery fails | **Operation incomplete** reports the storage or recovery error. Dismiss it with **OK** or Back. |

## QR setup and Retry connection

| Condition or action | Result |
| --- | --- |
| QR is generated with a valid configured client ID and a client secret | Scan to authorize in Playground and copy the code from Step 2. The device warns that the QR contains the client secret. |
| QR is generated without those client values | The QR instructions ask the user to enter OAuth credentials in Playground. |
| QR generation fails | The setup view asks the user to check the Studio configuration. |
| OAuth settings or code are unusable, or the saved account requires a new code | The QR view shows **Back** and omits **Retry connection**. Correct the install configuration or reinstall with a fresh code, as applicable. |
| Enter a fresh one-time code in Studio, reinstall, and choose **Retry connection** on the QR view | The screen shows **Connecting to Google Drive…**. The app checks private key storage before exchanging a new code. A successful exchange assigns a new catalog identity, returns to the originating tab, and loads the catalog. |
| Enter a fresh code and reopen directly into **Files** | Choose header **Sync**, or confirm a transfer that reaches Drive. The explicit network action exchanges the code before fetching metadata. |
| Back from QR setup | Return to the originating tab. |
| Back while connecting | Cancel the active job and return to the originating tab. A late app callback cannot reopen the QR screen or start a refresh. |
| Retry succeeds with the same catalog identity on a reauthorization flow | Return to the originating tab with **Connected**. Manually start the action that originally failed. |
| Retry fails | Return to the QR view with the reason. **Retry connection** remains available when the configuration still permits it. |

The setup flow expects the authorization code from Step 2, before the phone exchanges it for tokens. Keep client secrets, codes, and credential-bearing QR images private. [Installation walkthrough](../../README.md#3-get-the-authorization-code-in-oauth-20-playground)

## Connection and credential outcomes

| Condition | Result |
| --- | --- |
| Wi-Fi remains disconnected during OAuth exchange | The short request ends with **Connect to Wi-Fi and try again** after up to 30 seconds of waiting for Wi-Fi. |
| The response stalls after Wi-Fi is observed | The short request ends with **The connection timed out. Try again** after the connected request's eight-second deadline, unless an earlier host result has already completed it. |
| Google rejects a consumed or expired grant, requires the original PKCE verifier, rejects the redirect URI, or rejects client settings | The QR notice or operation result identifies the reason when recognized. A rejected one-time code or missing refresh token requires another authorization. |
| Private key storage cannot be prepared for a fresh grant | The attempt stops before the code exchange and reports unavailable app storage. |
| Tokens work but the encrypted record cannot be updated, or legacy storage cannot be removed | The current session can continue with the in-memory record. A supported result reports the corresponding storage warning once. |
| A token approaches expiry with a valid device clock | The next authorized Drive action refreshes the token before sending its request. |
| Drive returns an initial HTTP 401 | The app refreshes once and retries the request. A failed grant or another 401 can end the operation and expose **Re-Auth** on the current tab after the pop-up. |
| Drive denies permission with HTTP 403 | The operation reports that Drive denied access and refers to the read-only scope and file permissions. |

- [File list and reader outcomes](files-and-reader.md)
- [Sync and download outcomes](sync-and-downloads.md)
- [OAuth configuration and cache design](../integrations/google-drive-authorization.md)
