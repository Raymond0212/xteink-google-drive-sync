1. 创建 Google Cloud 项目与 OAuth 客户端

1) 打开 Google Cloud Console (https://console.cloud.google.com/) 的项目选择器，点击“新建项目（New Project）”，输入名称（例如 Xteink Drive Sync），点击“创建（Create）”并选中该项目。
2) 前往“API 和服务 → 库”（https://console.cloud.google.com/apis/library/drive.googleapis.com），搜索 Google Drive API 并点击“启用（Enable）”。
3) 打开 Google Auth Platform (https://console.cloud.google.com/auth/overview)，点击“开始使用（Get started）”，填写应用名称、支持电子邮件和联系电子邮件。个人 Google 账号请将受众（Audience）选为“外部（External）”。若应用处于“测试中（Testing）”状态，请前往“受众 → 测试用户 → 添加用户”，添加用于授权网盘的 Google 账号。
4) 在“数据访问权限（Data Access）”下点击“添加或移除范围（Add or remove scopes）”，选择或手动添加 https://www.googleapis.com/auth/drive.readonly 并保存。
5) 前往“客户端 → 创建客户端”（https://console.cloud.google.com/auth/clients），类型选择“Web 应用（Web application）”并命名。在“已获授权的重定向 URI（Authorized redirect URIs）”中精确填入 https://developers.google.com/oauthplayground （末尾不要加斜杠 /），“已获授权的 JavaScript 来源”保持留空，点击“创建”。
6) 在创建弹窗中复制“客户端 ID（Client ID）”和“客户端密钥（Client Secret）”。关闭弹窗前请妥善保存密钥，Google 仅在创建时显示一次。【请勿将上述信息分享给任何人】

2. 首次安装应用以获取二维码

1) 在阅星曈商店网页中打开 Google Drive Sync 页面，并将 Xteink 设备连接至 Wi-Fi。
2) 点击“安装到设备（Install to Device）”，在“安装前配置（Pre-install Configuration）”中按以下说明填写：
   - Google OAuth Client ID (CLIENT_ID)：填入 Google Cloud Console 生成的客户端 ID。
   - Google OAuth Client Secret (CLIENT_SECRET)：填入同一客户端的客户端密钥。
   - Google Drive Folder (DRIVE_PATH)：填入网盘文件夹路径，例如 /Books；如需访问根目录请填 /。
   - Google OAuth Authorization Code (AUTHORIZATION_CODE)：首次安装时请保持留空。
3) 在 Xteink 设备上完成安装。从设备的应用列表中打开 Google Drive Sync，在缺少授权码的提示中选择「重新授权」，即可显示 Connect Google Drive 二维码。

3. 在 OAuth 2.0 Playground 获取授权码

1) 使用手机扫描设备屏幕上的二维码，页面将自动打开 Google OAuth 2.0 Playground，并预填好你的 OAuth 客户端信息及 Drive 只读权限范围。请注意保护二维码隐私，其中包含你的客户端密钥。
2) 在 Step 1 中点击“Authorize APIs”，登录拥有目标网盘文件夹权限的 Google 账号，并同意只读访问授权请求。
3) 返回 Playground 页面，在 Step 2 中复制生成的 Authorization code（授权码）。请勿点击“Exchange authorization code for tokens”按钮，该一次性授权码需要留给 XTApp 使用。【请勿将授权码分享给任何人】

4. 填入授权码并重新安装

1) 返回阅星曈商店，针对同一项目和设备再次点击“安装到设备（Install to Device）”。
2) 在“安装前配置”中保持原有的 Client ID、Client Secret 和文件夹路径不变，将复制的授权码粘贴至 Google OAuth Authorization Code，并尽快完成第二次安装。
3) 在 Xteink 上重新打开 Google Drive Sync，点击右上角的“同步”（若仍停留在二维码界面则点击“Retry connection”）。应用会自动兑换并保存授权凭证。同步会先检查本地下载目录，再更新云端清单并汇总已有和缺少的文件。随后即可选择单个文件下载，或前往 Settings → Sync all files 同步全部文件。

注意事项：
在「文件」页可按「全部／未下载／已下载」筛选。按键设备可通过「文件操作」选择已下载文件并删除本地副本，触摸设备可长按已下载的文件行打开同一菜单。在「设置」里可查看上次检查时间和本地文件数、断开本机授权或清空云端清单与临时阅读缓存。

如果授权码过期或已被使用，请重新执行第 3 步和第 4 步获取新的授权码。若 Google 提示 redirect_uri_mismatch 错误，请检查第 1 步中的重定向 URI 是否填写完全一致。个人安装包内含敏感凭证，请妥善保管切勿外传。
