# Google Drive Sync for Xteink

[Google Drive Sync on the international XTApp Store](https://inkapp.xteink.com/1400-google-drive-sync)

Browse a Google Drive folder on your Xteink, download supported files, and open local copies in the reader. The XTApp uses **read-only** Google Drive access.

- **Files** shows the cached Google Drive folder and marks the files saved on the device. Browse the list and read downloaded files offline.
- Tap a current saved row to open the file. Tap an unsaved or updated row to confirm a download or sync. On key-only devices, choose **File actions** to select a downloaded file for deletion. On touch devices, hold a saved row to see the same menu. Use **Settings → Sync all files** for bulk transfers. Browse the list while the header shows progress. Press the pause icon to halt. Outcomes appear in a pop-up, and **Re-Auth** appears when sync needs a new sign-in.
- In **Files**, use **All**, **Not downloaded**, or **Downloaded** to filter the cached list. In **Settings**, check the last Drive refresh and local file count, disconnect your account on this device, or clear the catalog and temporary reader cache.
- **Sync** in the header scans the download location first, refreshes the Drive list, and reports which files are present or missing. **Sync all files** downloads missing and updated files using Drive's checksum metadata.
- Keep up to **300** synced files on the device and choose where to save them.

Note that this app only sync flat files in the specified folder. It does not sync subfolders or their contents. The app does not upload files to Drive.

You'll need an Xteink running **Licorice firmware** with XTApp API 2.41, a Wi-Fi connection, and a Google account with access to the Drive folder. English is the default. Devices set to Chinese display the Chinese interface.

## 1. Create your Google Cloud project and OAuth client

1. Open the project selector in Google Cloud Console, choose **New Project**, give it a name such as **Xteink Drive Sync**, and choose **Create**. Select the new project. [Google Cloud Console](https://console.cloud.google.com/)
2. Open **APIs & Services → Library**, search for **Google Drive API**, and choose **Enable**. [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com)
3. Open **Google Auth Platform**. Choose **Get started** and complete the app name, support email, and contact email. For a personal Google account, choose **External** as the audience. If the app is in **Testing**, open **Audience → Test users → Add users** and add the Google account you will use to authorize Drive. [Google Auth Platform](https://console.cloud.google.com/auth/overview)
4. Under **Data Access**, choose **Add or remove scopes**, select or add `https://www.googleapis.com/auth/drive.readonly`, and save.
5. Open **Clients → Create client**. Select **Web application** and give the client a name. Under **Authorized redirect URIs**, add exactly `https://developers.google.com/oauthplayground` without a trailing slash. Leave **Authorized JavaScript origins** blank and choose **Create**. [Google OAuth clients](https://console.cloud.google.com/auth/clients)
6. Copy the **Client ID** and **Client Secret** from the creation dialog. Save the secret privately before closing the dialog. Google only displays it when you create the client. **_DO NOT SHARE THESE WITH ANYONE_**

## 2. Install the app to display the QR code

[Google Drive Sync on the international XTApp Store](https://inkapp.xteink.com/1400-google-drive-sync)

1. Open the **Google Drive Sync** project in XTApp Studio. Existing projects may still be listed as **云盘同步**. Connect the Xteink to Wi-Fi. [XTApp Studio](https://inkapp.xteink.cn/studio)
2. Choose **Install to Device** (安装到设备). In **Pre-install Configuration** (安装前配置), enter the following values.

   | Setting                                                    | What to enter                                                           |
   | ---------------------------------------------------------- | ----------------------------------------------------------------------- |
   | **Google OAuth Client ID** (`CLIENT_ID`)                   | The Client ID from Google Cloud Console.                                |
   | **Google OAuth Client Secret** (`CLIENT_SECRET`)           | The Client Secret from the same OAuth client.                           |
   | **Google Drive Folder** (`DRIVE_PATH`)                     | Your folder path, such as `/Books`. Enter `/` for the root of My Drive. |
   | **Google OAuth Authorization Code** (`AUTHORIZATION_CODE`) | Leave blank for this first install.                                     |

3. Complete the installation on your Xteink. Open **Google Drive Sync** from the device's app list and choose **Re-Auth** in the missing-code prompt to display the **Connect Google Drive** QR code.

## 3. Get the authorization code in OAuth 2.0 Playground

1. Scan the device's QR code with your phone. It opens Google OAuth 2.0 Playground with your OAuth client and the Drive read-only scope prefilled. Keep the QR code private because it contains your client secret.
2. In **Step 1**, choose **Authorize APIs**. Sign in with the Google account that has access to the Drive folder and approve the read-only access request.
3. Back in Playground, copy the **Authorization code** from **Step 2**. Leave **Exchange authorization code for tokens** untouched so the XTApp can use the one-time code. **_DO NOT SHARE Authorization code WITH ANYONE_**

## 4. Install again with the authorization code

1. Return to XTApp Studio and choose **Install to Device** again for the same project and device.
2. In **Pre-install Configuration**, keep the same Client ID, Client Secret, and Drive folder. Paste the code into **Google OAuth Authorization Code**, then complete the second installation promptly.
3. Open **Google Drive Sync** again on the Xteink. Choose **Sync** in the header, or **Retry connection** if the QR screen is open. The XTApp exchanges the code and saves your authorization on the device. Select a file to download, or choose **Settings → Sync all files**.

If a code expires or has already been used, repeat steps 3 and 4 with a fresh code. If Google reports `redirect_uri_mismatch`, check the exact redirect URI in step 1. Personal installation packages contain your credentials, so keep them private.

[Sync behavior, troubleshooting, and development notes](docs/README.md)
