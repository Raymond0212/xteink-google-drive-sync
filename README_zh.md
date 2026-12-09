# 适用于 Xteink 的 Google Drive 同步

[阅星曈商店中的云盘同步](https://inkapp.xteink.cn/3332-google-drive-sync)

在你的 Xteink 上浏览 Google Drive 文件夹、下载支持的文件，并在阅读器中打开本地副本。该 XTApp 仅使用 Google Drive 的**只读**访问权限。

- **文件** 页面会显示已缓存的 Google Drive 文件夹，并标记出已保存在设备上的文件。你可以浏览列表并离线阅读已下载的文件。
- 点按已保存且为最新版本的文件即可打开。点按未保存或有更新的文件时，可确认下载或同步。按键设备可通过 **文件操作** 选择并删除已下载的文件。触屏设备可长按已保存的文件打开同一菜单。通过 **设置 → 同步全部文件** 可批量传输。传输期间可继续浏览列表，点按顶部栏的暂停图标可停止同步。应用会通过弹窗显示同步结果，需要重新授权时会显示 **重新授权**。
- 在 **文件** 页面，可按 **全部**、**未下载** 或 **已下载** 筛选。在 **设置** 页面，可查看上次检查云盘的时间和本地文件数量，或选择 **断开授权**、**清空缓存**。
- 顶部栏的 **同步** 会先扫描下载目录，再更新云端清单，并汇总本地已有和缺少的文件。**同步全部文件** 会根据 Drive 提供的校验和，下载缺少及已更新的文件。
- 设备上最多可保留 **300** 个同步文件，且支持自定义保存位置。

请注意，此应用仅同步指定文件夹中的单层文件，不会同步子文件夹及其内容，也不支持将文件上传至 Drive。

使用前提：一台运行 **甘草固件**（支持 XTApp API 2.41）的 Xteink 设备、Wi-Fi 网络连接，以及拥有该 Drive 文件夹访问权限的 Google 账号。默认语言为英语；若设备系统设为中文，则会显示中文界面。

## 1. 创建 Google Cloud 项目与 OAuth 客户端

1. 打开 Google Cloud 控制台的项目选择器，选择 **新建项目**，输入名称（例如 **Xteink Drive Sync**），点击 **创建**，然后选中新项目。[Google Cloud 控制台](https://console.cloud.google.com/)
2. 打开 **API 和服务 → 库**，搜索 **Google Drive API** 并点击 **启用**。[Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com)
3. 打开 **Google Auth Platform**，点击 **开始使用**，填写应用名称、用户支持电子邮件和联系电子邮件。个人 Google 账号请选择 **外部** 受众。如果应用处于测试状态，请前往 **受众 → 测试用户 → 添加用户**，添加用于授权 Drive 的 Google 账号。[Google Auth Platform](https://console.cloud.google.com/auth/overview)
4. 在 **数据访问权限** 中，点击 **添加或移除范围**，选择或添加 `https://www.googleapis.com/auth/drive.readonly`，然后保存。
5. 打开 **客户端 → 创建客户端**。应用类型选择 **Web 应用**，并为客户端命名。在 **已获授权的重定向 URI** 中填入 `https://developers.google.com/oauthplayground`，末尾不要加斜杠。将 **已获授权的 JavaScript 来源** 留空，然后点击 **创建**。[Google OAuth 客户端](https://console.cloud.google.com/auth/clients)
6. 从弹窗中复制 **客户端 ID** 和 **客户端密钥**。Google 仅在创建客户端时显示密钥，请在关闭弹窗前妥善保存。**请勿分享这些信息。**

## 2. 安装应用以显示二维码

1. 在阅星曈商店打开 **云盘同步**，并将 Xteink 连接至 Wi-Fi。
2. 选择 **安装到设备**，在 **安装前配置** 中按下表填写。

   | 安装页面上的字段 | 填写内容 |
   | --- | --- |
   | **Google OAuth Client ID** | 在 Google Cloud 控制台创建的客户端 ID。 |
   | **Google OAuth Client Secret** | 同一 OAuth 客户端的客户端密钥。 |
   | **Google Drive Folder** | 云盘文件夹路径，例如 `/Books`。要同步「我的云端硬盘」根目录，请输入 `/`。 |
   | **Google OAuth Authorization Code** | 首次安装时留空。 |

3. 安装完成后，从设备的应用列表打开 **云盘同步**。在缺少授权码的弹窗中选择 **重新授权**，进入 **连接 Google Drive** 页面并查看二维码。

## 3. 在 OAuth 2.0 Playground 中获取授权码

1. 使用手机扫描设备上的二维码。手机将打开 Google OAuth 2.0 Playground，并自动预填你的 OAuth 客户端信息及 Drive 只读权限范围。由于二维码包含你的客户端密钥，请妥善保管、切勿外泄。
2. 在 **Step 1** 中点击 **Authorize APIs**。使用有权访问该 Drive 文件夹的 Google 账号登录，并同意只读访问请求。
3. 返回 Playground 后，在 **Step 2** 中从 **Authorization code** 字段复制授权码。跳过 **Exchange authorization code for tokens** 按钮，将一次性授权码留给云盘同步使用。**请勿分享授权码。**

## 4. 填入授权码并重新安装

1. 返回阅星曈商店，为同一设备再次选择 **安装到设备**。
2. 在 **安装前配置** 中，保留原有的客户端 ID、客户端密钥和云盘文件夹路径。将复制的授权码粘贴到 **Google OAuth Authorization Code**，然后尽快完成安装。
3. 在设备上重新打开 **云盘同步**，选择顶部栏的 **同步**。如果仍停留在二维码页面且显示 **重试连接**，可选择该按钮。应用会兑换授权码并将授权信息保存在设备上。随后可选择单个文件下载，或进入 **设置 → 同步全部文件**。
