<p align="center">
  <img src="Preview/Showcase.png" alt="TokenDragon，像素小龙从龙蛋成长为飞翼龙" width="100%">
</p>

# TokenDragon · 算力小龙

每台电脑养一只像素小龙。Codex、Claude Code、OpenCode、Cursor、Antigravity 和 Grok Build 的编程用量可以一起喂养它。点开菜单栏或托盘，查看今日消耗、额度倒计时和成长进度。

**macOS · Windows · Linux**　｜　**14 阶形态 · Lv.1–1000**　｜　**SQLite 本机存储**

[下载预览版](https://github.com/xy1857/TokenDragon/releases/tag/v2.0.0-preview.1) · [六款工具的配置](docs/SOURCES.md) · [安装与卸载](RELEASE.md) · [更新记录](CHANGELOG.md) · [个人使用许可](LICENSE)

## 下载安装

选择系统与处理器对应的文件。下表指向 **v2.0.0-preview.1** 的 Release 附件，五个包通过验证后一起开放下载。GitHub 的 Source code 压缩包仅含源码。

| 系统 | Intel / AMD x64 | ARM64 |
| --- | --- | --- |
| macOS 14 及以上 | [通用 DMG](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.1/TokenDragon-macOS-Universal.dmg) | [同一通用 DMG](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.1/TokenDragon-macOS-Universal.dmg) |
| Windows | [x64 安装程序](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.1/TokenDragon-Windows-x64.exe) | [ARM64 安装程序](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.1/TokenDragon-Windows-arm64.exe) |
| Linux | [x64 AppImage](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.1/TokenDragon-Linux-x64.AppImage) | [ARM64 AppImage](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.1/TokenDragon-Linux-arm64.AppImage) |

安装前可对照 [SHA256SUMS](https://github.com/xy1857/TokenDragon/releases/download/v2.0.0-preview.1/SHA256SUMS) 校验下载。Mac 包采用本地临时签名，未经 Apple 公证。Windows 与 Linux 版本未做发布者签名。Windows 需要 WebView2，Linux 包以 Ubuntu 24.04 为构建基线。更多系统要求及实测范围见[发布说明](RELEASE.md)。

> **个人可免费安装和运行官方原版，包括日常工作。** 源码公开供查阅，保留源码和美术权利。组织部署、修改及再分发等额外使用须另获书面授权。详见 [LICENSE](LICENSE)。

## 界面预览

<p align="center">
  <img src="Preview/Overview.png" width="31%" alt="概览，显示额度、重置倒计时和七天趋势">
  <img src="Preview/Collection.png" width="31%" alt="深色模式成长图鉴，已解锁八种形态">
  <img src="Preview/Statistics.png" width="31%" alt="统计，区分 Desktop、CLI 和历史估算值">
</p>

上图由 macOS 原生版使用模拟数据生成。额度窗口以当前账号实际返回的内容为准。

## 使用说明

- **看额度**　Mac 菜单栏显示有效窗口中最低的剩余百分比。点击工具名称切换额度，悬停在倒计时上可查看重置时间。官方客户端只返回周额度时，5 小时一栏显示「暂无数据」。
- **看用量**　查看今日、本周、本月和累计 Token。切换 7 天或 30 天趋势，悬停在柱状图上查看当天的 Desktop 和 CLI 明细。统计使用上海时区，每周从周一开始。
- **看成长**　每款工具首次导入的历史 Token 按 50% 计入经验，此后每个核实的新增 Token 增加 1 EXP。图鉴保留未解锁形态的剪影，可重播进化动画。
- **控制监测**　右键菜单栏小龙可以暂停或退出。在设置里可关闭在线额度查询、浮窗或动画。登录启动默认关闭。Mac 版没有 Dock 图标。Linux 桌面没有托盘时，重新启动应用可唤出窗口。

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

**换机**　在设置里导出新的 `.tdsave` 文件，传到另一台电脑后选择导入并合并。每台电脑独立成长，没有自动云同步。存档包含摘要标识、计数区间、日期和历史分界，不含实时额度、偏好或原始日志。请像保护其他个人使用记录一样保管存档。

**恢复**　有变更的合并会保留一份本机旧进度。重复导入同一份存档不会覆盖备份。冲突计量单列，重叠部分不会再次计入。恢复会撤销最近合并及之后的本地进度，请先导出当前进度。应用不会覆盖同名存档。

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

清空统计需二次确认，清空后保持暂停，恢复时重新导入历史。Codex 原始记录不受影响。

**统计限制**　历史估算可能包含无法识别的继承量。缓存命中已计入输入，不可重复相加。日志缺失或 Codex 存储格式变化可能导致明细不完整，统计结果仅供参考。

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
