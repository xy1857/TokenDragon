<p align="center">
  <img src="Preview/Showcase.png" alt="TokenDragon，像素小龙从龙蛋成长为飞翼龙" width="100%">
</p>

# TokenDragon · 算力小龙

每台电脑养一只像素小龙。Codex、Claude Code、OpenCode、Cursor、Antigravity 和 Grok Build 的编程用量可以一起喂养它。点开菜单栏或托盘，查看今日消耗、额度倒计时和成长进度。

**macOS · Windows · Linux**　｜　**14 阶形态 · Lv.1–1000**　｜　**简体中文 · English**　｜　**本机存储**

[下载预览版](https://github.com/xy1857/TokenDragon/releases/tag/v2.0.0-preview.2) · [六款工具的配置](docs/SOURCES.md) · [安装与卸载](RELEASE.md) · [更新记录](CHANGELOG.md) · [个人使用许可](LICENSE)

**Preview 2** 支持悬停查用量、自定历史计入比例、切换中英文。首次安装或从旧版升级时，先预览等级与形态，再确认历史用量按多少计入。新增用量始终按 1 Token = 1 EXP 计算。

[English quick start](#english-quick-start) · [Install and upgrade](RELEASE.md#english)

## 下载安装

选择系统与处理器对应的文件。下表指向 **v2.0.0-preview.2** 的 Release 附件，五个包通过验证后一起开放下载。GitHub 的 Source code 压缩包仅含源码。

| 系统 | Intel / AMD x64 | ARM64 |
| --- | --- | --- |
| macOS 14 及以上 | [通用 DMG](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.2/TokenDragon-macOS-Universal.dmg) | [同一通用 DMG](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.2/TokenDragon-macOS-Universal.dmg) |
| Windows | [x64 安装程序](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.2/TokenDragon-Windows-x64.exe) | [ARM64 安装程序](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.2/TokenDragon-Windows-arm64.exe) |
| Linux | [x64 AppImage](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.2/TokenDragon-Linux-x64.AppImage) | [ARM64 AppImage](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.2/TokenDragon-Linux-arm64.AppImage) |

安装前可对照 [SHA256SUMS](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.2/SHA256SUMS) 校验下载。Mac 包采用本地临时签名，未经 Apple 公证。Windows 与 Linux 版本未做发布者签名。Windows 需要 WebView2，Linux 包以 Ubuntu 24.04 为构建基线。更多系统要求及实测范围见[发布说明](RELEASE.md)。

> **个人可免费安装和运行官方原版，包括日常工作。** 源码公开供查阅，保留源码和美术权利。组织部署、修改及再分发等额外使用须另获书面授权。详见 [LICENSE](LICENSE)。

## 界面预览

<p align="center">
  <img src="Preview/Overview.png" width="31%" alt="概览，显示额度、重置倒计时和七天趋势">
  <img src="Preview/Collection.png" width="31%" alt="深色模式成长图鉴，已解锁八种形态">
  <img src="Preview/Statistics.png" width="31%" alt="统计，区分 Desktop、CLI 和历史估算值">
</p>

<p align="center">
  <img src="Preview/History.png" width="31%" alt="首次打开时预览历史计入比例和初始等级">
  <img src="Preview/Settings-en.png" width="31%" alt="English settings with language and past usage preferences">
  <img src="Preview/Hover-en.png" width="31%" alt="Daily usage details by client and tool on hover">
</p>

以上为 macOS 原生版的模拟数据。示例中，14.66 亿历史 Token 按 50% 计入，再加上 1.34 亿新增 Token，概览显示 **8.67 亿**，统计页仍能查到 **16 亿**原始累计。额度窗口以当前账号实际返回的内容为准。

## 第一次打开

1. **选择语言**　默认跟随系统。中文系统使用简体中文，其余使用英文。在首次设置页或「设置」中可手动切换并记住选择。切换后，界面、图鉴、托盘菜单和后续提醒使用新语言。
2. **选择计入比例**　默认 50%，可按 1% 调整至 0%–100%。关闭历史计入等同于 0%。每款工具以首次取得计量记录的时间为分界，所有工具共用本机比例。预览不会解锁形态。
3. **确认并开始成长**　累计用量和经验都等于「历史总量 × 所选比例，向下取整」加上全部新增用量。以后在设置中重选比例，等级和当前形态随之更新，已解锁的图鉴保留。旧版用户选择 50% 能延续原有经验，概览的累计数字会改为折算值。

## 使用说明

| 鼠标停留的位置 | 可以看到的明细 |
| --- | --- |
| 今日消耗 | 精确用量、输入、其中缓存命中和输出 |
| 累计消耗 | 原始历史、估算部分、折算比例与结果、新增量 |
| 每日趋势柱 | 日期、已核实总量、Desktop / CLI 和各工具用量 |
| 额度进度条 | 已用和剩余百分比、重置与更新时间、该工具今日实测用量 |
| 经验条 | 累计经验、升级所需经验和下一形态解锁等级，满级后仍累计经验 |
| 菜单栏或托盘小龙 | 今日用量、等级及额度或暂停状态 |

点击工具名称可切换额度。只返回周额度时，5 小时一栏显示「暂无数据」。系统决定托盘提示的显示方式，部分 Linux 桌面请打开托盘菜单查看摘要。没有托盘时可再次启动应用唤出窗口。

「使用统计」提供今日、本周、本月、原始累计和 7 天或 30 天趋势。按上海时间划分日期，周一开始新的一周。调整历史比例或切换语言不改变这些明细。

右键菜单栏小龙可暂停或退出。在设置里可关闭在线额度查询、提醒或动画。登录启动默认关闭。Mac 版没有 Dock 图标。

| 触发条件 | 小龙的动作 |
| --- | --- |
| 剩余额度低于 20% | 收起翅膀，显示橙色提醒 |
| 距重置 30 分钟 | 趴下休息 |
| 距重置 10 分钟 | 起身蓄力 |
| 已用额度的窗口到期后，新快照确认恢复至 100% | 展翼喷火 |

每个窗口按重置周期去重。倒计时归零时会重新查询，等待新快照确认。单个窗口回满不能保证账号的其他限制也已解除。

<details>
<summary>查看经验公式与完整图鉴（含后期形态剧透）</summary>

等级按 `min(1000, 1 + floor(sqrt(EXP / 18000)))` 计算。满级后仍累计经验。

![小龙的 14 阶形态](Preview/Gallery.png)

</details>

## 工具与存档

| 工具 | 用量来源 | 额度 |
| --- | --- | --- |
| Codex Desktop / CLI | 本地会话索引与计量日志 | 官方客户端与本地快照 |
| Claude Code | 本地项目计量日志 | 可选状态栏脚本 |
| OpenCode | 本地 SQLite | 暂无 |
| Cursor | 手动导入用量 CSV | 暂无 |
| Antigravity CLI | 可选状态栏脚本 | 官方 CLI 或状态栏快照 |
| Grok Build | CLI 的 usage.json 或兼容的编程用量 CSV | 暂无 |

只展示上游实际提供的额度。部分工具需要配置或手动更新文件，详见[接入步骤与已知限制](docs/SOURCES.md)。同一请求可用共同标识去重。跨工具缺少共同标识时，请避免导入相互重叠的记录。

**换机**　在设置里导出新的 `.tdsave` 文件，传到另一台电脑后选择导入并合并。没有自动云同步。存档包含摘要标识、计数区间、日期、历史分界及最高解锁阶段。实时额度、语言、历史比例和原始日志留在本机。请像保护其他个人使用记录一样保管存档。

**存档兼容**　Preview 2 读取 v2、v3 存档，导出 v3。Preview 1 无法读取 v3，请保留旧存档。导入后按目标电脑的比例重算，图鉴取双方较高进度。v2 未记录最高阶段，只能按旧版 50% 规则还原存档当时能推算的形态。

**恢复**　合并改变账本时会保留一份本机旧进度。重复导入同一份存档不会覆盖备份。冲突计量单列，重叠部分不会再次计入。恢复会撤销最近合并及之后的用量变更，保留当前比例和已解锁形态。建议先导出当前进度。应用不会覆盖同名存档。

**从 Mac 1.0 升级**　先退出旧版。建议备份下方统计目录。新版在同一数据库中事务迁移，保留旧账本与偏好。回退前退出新版，旧版只识别升级前的账本，两个版本不应交替写入。清空统计会同时移除旧账本及合并备份。

## 数据与隐私

**用量与额度来自不同来源。** 本机日志用于经验和趋势，官方客户端当前登录账号决定在线额度。历史可能包含已同步或其他账号的会话。

| 数据 | 获取和保存方式 |
| --- | --- |
| 用量 | 每 30 秒检查本机可用数据源，仅提取计量信息，按会话和计数区间去重 |
| 缺失的历史明细 | 按索引中的会话累计值估算，单独标出。日、周、月和趋势只计算可核实的区间 |
| 额度 | 默认每 5 分钟通过已安装的官方 Codex 或 Antigravity 客户端查询。唤醒、展开面板、手动刷新和重置时按需更新。查询失败时显示最近可用快照及来源 |
| 本地存储 | 计数、哈希标识、读取位置和快照保存在本机。暂停后停止读取，恢复时补计仍可用的记录 |

TokenDragon 不自建服务、不上传用量、不解析对话正文，也不直接读取 API Key。启用在线额度时，已登录的官方客户端会自行联网。在设置中关闭「通过官方客户端刷新额度」即可停止由本工具发起的在线查询。

统计数据库为 `usage.sqlite`，存放在以下用户目录。

- macOS 使用 `~/Library/Application Support/TokenDragon/`
- Windows 使用 `%LOCALAPPDATA%\io.github.xy1857.tokendragon\`
- Linux 使用 `$XDG_DATA_HOME/io.github.xy1857.tokendragon/`，默认位于 `~/.local/share/` 下

清空统计需二次确认，会重置历史计入选择和图鉴进度，并保持暂停。恢复监测时仍可读取的记录会重新导入。Codex 原始记录不受影响。

**统计限制**　历史估算可能包含无法识别的继承量。缓存命中已计入输入，不可重复相加。日志缺失或 Codex 存储格式变化可能导致明细不完整，统计结果仅供参考。

## English quick start

Each computer raises one pixel dragon from local usage across six coding tools. [Download Preview 2](https://github.com/xy1857/TokenDragon/releases/tag/v2.0.0-preview.2) for macOS, Windows or Linux. See [installation, upgrade and verification notes](RELEASE.md#english).

1. Choose **System**, **简体中文** or **English**. The default follows your system, using Simplified Chinese for Chinese locales and English elsewhere. You can switch at any time in Settings.
2. Choose how much history counts toward both your total and EXP. The default is 50%, adjustable from 0% to 100%. All new tokens count in full. The Usage view keeps raw totals and verified daily trends. Dates follow Shanghai time, with weeks starting on Monday.
3. Hover over Today, the counted total, each daily bar, quota and EXP bars, or the tray icon. On Linux, open the tray menu for a summary if your desktop hides tooltips. Quota percentages come from the provider. Today's tokens come from local records.
4. Export a `.tdsave` file to move progress between computers. Preview 2 reads v2 and v3 and writes v3. Merges retain unlocked forms and use the receiving computer's percentage. Older saves can recover only the forms implied by their recorded usage. Keep a backup before upgrading.

Personal use of unmodified official releases is free, including day-to-day work. The source is public for inspection. See the [license](LICENSE) for restrictions on modification, distribution and organizational deployment.

## 构建说明

以下步骤供维护者和已获授权的使用者参考。各平台使用同一份 Rust 计量与存档实现。构建需要稳定版 Rust、Python 3 及各目标系统的工具链。Mac 原生应用使用 Swift 6 和 macOS SDK。

```sh
cargo test --locked --manifest-path core/Cargo.toml
rustup target add aarch64-apple-darwin x86_64-apple-darwin
bash build.sh --test
bash build.sh --universal
TokenDragon.app/Contents/MacOS/TokenDragon --self-test
```

Windows 和 Linux 使用 Tauri 2。先在 Mac 上运行 `bash Scripts/export-web.sh`，把生成的 `desktop/ui/art` 和 `desktop/src-tauri/icons` 传到目标系统相同路径，再按[工作流](.github/workflows/preview.yml)准备平台依赖、第三方许可并构建。前端自动化测试使用 Node.js 和 npm。

```sh
npm ci --prefix desktop --ignore-scripts
npm test --prefix desktop
python3 ci/notices.py desktop/src-tauri/Cargo.toml desktop/src-tauri/THIRD-PARTY.txt
cd desktop
npm exec --yes --package=@tauri-apps/cli@2.13.1 -- tauri build --ci --bundles nsis
```

Linux 将最后一行的 `nsis` 换成 `appimage`，Windows 可将 `python3` 换成 `python`。发布流程会从同一提交构建、检查包内应用架构和许可、运行隔离自测、生成校验值，最后一次性发布全部附件。

| 目录 | 内容 |
| --- | --- |
| [core](core) | 计量、区间去重、成长、额度周期、SQLite 与便携存档 |
| [Sources/TokenDragon](Sources/TokenDragon) | SwiftUI 与 AppKit 菜单栏、像素绘制、原生提醒 |
| [desktop](desktop) | Windows 和 Linux 客户端、界面与测试 |
| [Tests](Tests) | Swift 统计口径、进化、额度协议、迁移和重启测试 |
| [Scripts](Scripts) | 像素资源生成与可选的状态栏脚本 |
| [ci](ci) | 打包验收、发布、匿名下载校验 |

## 反馈与授权

可通过 [Issues](https://github.com/xy1857/TokenDragon/issues) 反馈问题或提出授权咨询。请勿公开原始会话、访问密钥、数据库、账号或真实用量截图。项目由仓库所有者维护，暂不接收外部代码修改。

Copyright © 2026 [xy1857](https://github.com/xy1857). All rights reserved. [查看完整权利声明](LICENSE)

本项目独立开发，与所列编程工具的厂商无隶属关系。
