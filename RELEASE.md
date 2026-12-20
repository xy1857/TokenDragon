# TokenDragon 2.0.0 Preview 2 · 算力小龙

在 Mac 菜单栏或 Windows、Linux 托盘里养一只像素龙。六款编程工具可以共同贡献经验。每台电脑独立保存进度，换机可手动导出、导入存档。导入前会自动备份，同一笔可识别的记录只计算一次。

## Preview 2 新增功能

- **悬停查看明细**　在今日消耗、累计消耗、每日趋势柱、额度条、经验条上直接查看数据。菜单栏或托盘小龙显示摘要。额度百分比来自上游，工具今日用量来自本机记录。
- **历史用量自己定**　首次安装或升级时预选 50%。可按 1% 调整至 0%–100%，先预览等级和形态，确认后同时应用于累计用量和经验。所有新增 Token 全额计入。调低比例会改变等级，已解锁图鉴仍可查看。
- **中英文切换**　默认跟随系统，中文环境使用简体中文，其余使用英文。首次打开和设置中都可手动选择。语言选择保存在本机，切换不影响统计日期或提醒周期。

### 升级与存档

升级前先导出旧存档，退出旧版并备份本机数据。保留 50% 可延续旧版经验，概览累计会从原始总量改为折算值。「使用统计」仍保留原始累计和可核实的每日明细。

Preview 2 支持导入 v2、v3 的 `.tdsave`，仅导出 v3。Preview 1 无法读取 v3。导入后使用目标电脑的计入比例，合并和恢复均保留已解锁的最高阶段。旧存档没有记录最高阶段，只能按原有 50% 规则推算存档时的形态。清空本地统计会同时清空图鉴进度和导入前备份。

## 选择下载包

从本页 **Assets** 下载对应平台的文件和 `SHA256SUMS`。GitHub 另列的 Source code 是源码归档。升级前请先退出旧版，保留本地数据备份。

| 系统 | 文件 | 安装与卸载 |
| --- | --- | --- |
| macOS 14+，Apple Silicon 和 Intel | `TokenDragon-macOS-Universal.dmg` | 打开 DMG，把应用拖到「应用程序」，启动后点菜单栏小龙。卸载时退出再移除应用。 |
| Windows x64 | `TokenDragon-Windows-x64.exe` | 运行安装程序，在当前用户下安装。卸载时退出，在「设置 → 应用 → 已安装的应用」中移除。 |
| Windows ARM64 | `TokenDragon-Windows-arm64.exe` | 同上。安装器可能通过 x86 仿真运行，应用本体为 ARM64。 |
| Linux x64 | `TokenDragon-Linux-x64.AppImage` | 允许文件作为程序执行，再双击运行。卸载时退出并删除 AppImage。 |
| Linux ARM64 | `TokenDragon-Linux-arm64.AppImage` | 同上。使用与处理器匹配的文件。 |

Mac 版使用本地临时签名，未经 Apple 公证。Windows 版未做 Authenticode 签名，可能需要 WebView2。Linux 版未做发布者签名，基于 Ubuntu 24.04 构建，运行环境可能需要 FUSE 2 和 WebKitGTK 4.1。若系统安全策略阻止启动，请遵守设备管理要求。

**Linux 托盘**　建议使用支持 StatusNotifierItem 的桌面环境或扩展。悬停没有提示时，可在托盘菜单首行查看同一摘要。桌面未显示托盘时，再次启动 TokenDragon 可唤出窗口。

对下载文件计算 SHA-256，与 `SHA256SUMS` 中同名文件的值比较。结果不一致时请停止安装。校验值仅用于比对文件完整性。

- 在 macOS 终端运行 `shasum -a 256 TokenDragon-macOS-Universal.dmg`
- 在 Windows PowerShell 中运行 `Get-FileHash .\TokenDragon-Windows-x64.exe -Algorithm SHA256`
- 在 Linux 终端运行 `sha256sum TokenDragon-Linux-x64.AppImage`

## 首次使用与限制

- Codex 读取本机 Desktop 和 CLI 计量数据。Claude Code 和 OpenCode 读取已有的本地计量。Antigravity CLI 可通过官方客户端查询部分额度。
- Claude Code 额度和 Antigravity 的会话计数需要自行配置可选的 Python 状态栏脚本。Cursor 使用手动导出的 CSV。Grok Build 可读取 CLI 计量文件或兼容的编辑器 CSV。不同来源没有统一请求 ID 时，**请勿重复导入同一批使用记录**。详见[数据来源与配置](https://github.com/xy1857/TokenDragon/blob/v2.0.0-preview.2/docs/SOURCES.md)。
- 各工具可提供的字段不同。「暂无数据」不表示额度为零。应用不上传使用记录，不直接读取 API Key。官方客户端查询额度时可能联网。卸载前请关闭登录启动并撤掉自己添加的状态栏命令。移除应用后本地数据和导出的存档可能仍保留。
- **验证范围**　自动检查覆盖两种 Mac 架构和 Windows、Linux 的 x64 与 ARM64。安装包中的程序使用隔离样本验证计量、比例设置、存档合并与恢复。真实账号、桌面托盘、悬停交互、唤醒与系统安全提示未逐项在全部设备上实测。请勿在公开反馈中附上原始日志、账户信息或存档。

**个人可免费安装和运行官方原版，包括日常工作。** 企业统一部署、修改、重新打包、转售或再分发须另获授权。源码和美术保留版权。详见[权利声明](https://github.com/xy1857/TokenDragon/blob/v2.0.0-preview.2/LICENSE)。

## English

**Preview 2** adds usage details on hover, adjustable history credit, and a language selector. Hover over Today, the counted total, daily bars, quotas, the EXP bar or the tray icon. Chinese systems default to Simplified Chinese and other systems to English. Override this in Settings.

**Upgrading**　Export your old save, quit the previous version and back up local data. Choose 0%–100% of past tokens to include in both the displayed total and EXP. Keeping 50% preserves your previous EXP. New tokens count in full. You can still see the raw total in Usage. Changing the rate can lower your level while keeping unlocked forms in the gallery.

Preview 2 imports v2 and v3 saves and exports v3 only. Preview 1 cannot open v3. Merging uses the destination computer's percentage and retains unlocked forms. For older saves, the app can only reconstruct the stage implied by the old 50% rule. Clearing local data resets the gallery and removes the pre-import backup.

Choose the matching file in **Assets** and compare its SHA-256 hash with `SHA256SUMS` before installing.

- **macOS 14+**. Drag the app from the universal DMG to Applications. Open it from the menu bar. The build uses an ad hoc signature and has no Apple notarization. Quit and remove the app to uninstall.
- **Windows**. Run the x64 or ARM64 installer for your user account. The installer is unsigned and may require WebView2. Remove the app from Settings → Apps → Installed apps.
- **Linux**. Make the matching AppImage executable and launch it. Ubuntu 24.04 is the build environment. FUSE 2 and WebKitGTK 4.1 may be required. Use a desktop or extension with StatusNotifierItem support. If tooltips are hidden, open the tray menu for the summary. If the icon is missing, launch TokenDragon again to reopen the window. Quit and remove the unsigned file to uninstall.

One dragon grows per computer. Transfer saves manually. Some tools require a CSV export or the optional status-line script. Avoid importing the same usage twice from different sources. Remove any status-line integration separately. Official clients may go online to refresh quotas.

Automated package checks use synthetic data for metering, history credit, save merging and restore. Real accounts, tray behavior, hover interactions, wake events and security prompts have limited manual coverage across devices.

Personal installation and use of the unmodified official app are free, including day-to-day work. The permission excludes organizational rollout, modification, repackaging, resale and redistribution. See the [rights notice](https://github.com/xy1857/TokenDragon/blob/v2.0.0-preview.2/LICENSE).
