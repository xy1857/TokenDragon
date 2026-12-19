<p align="center">
  <img src="Preview/Showcase.png" alt="TokenDragon，像素小龙从龙蛋成长为飞翼龙" width="100%">
</p>

# TokenDragon · 算力小龙

在 Mac 菜单栏养一只像素龙。它会随 Codex Desktop 和 CLI 的用量成长，在额度即将重置时趴下休息、起身蓄力。点开小龙就能看到**还剩多少额度、何时重置、今天用了多少 Token**。

**macOS 14+** · **SwiftUI + AppKit** · **SQLite 本地存储** · **14 阶形态** · **Lv.1–1000**

[使用说明](#使用说明) · [数据与隐私](#数据与隐私) · [构建说明](#构建说明) · [更新记录](CHANGELOG.md) · [版权与授权](LICENSE)

> 公开源码供查阅，保留所有权利。修改、再分发、商用及其他额外使用须事先取得书面授权，法律或 GitHub 服务条款另有规定的除外。

## 界面预览

<p align="center">
  <img src="Preview/Overview.png" width="31%" alt="概览，显示额度、重置倒计时和七天趋势">
  <img src="Preview/Collection.png" width="31%" alt="深色模式成长图鉴，已解锁八种形态">
  <img src="Preview/Statistics.png" width="31%" alt="统计，区分 Desktop、CLI 和历史估算值">
</p>

上图由应用使用模拟数据生成。额度窗口以当前账号实际返回的内容为准。

## 使用说明

- **看额度**　菜单栏显示有效窗口中较低的剩余百分比。点击小龙查看 5 小时和每周窗口，悬停在倒计时上可查看重置时间。官方客户端只返回周额度时，5 小时一栏显示「暂无数据」。
- **看用量**　查看今日、本周、本月和累计 Token。切换 7 天或 30 天趋势，悬停在柱状图上查看当天的 Desktop 和 CLI 明细。统计使用上海时区，每周从周一开始。
- **看成长**　首次导入的历史 Token 按 50% 计入经验，此后每个核实的新增 Token 增加 1 EXP。图鉴保留未解锁形态的剪影，可重播进化动画。
- **控制监测**　右键菜单栏小龙可以暂停或退出。在设置里可关闭在线额度查询、浮窗或动画。登录启动默认关闭。应用没有 Dock 图标。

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

## 数据与隐私

**用量与额度来自不同来源。** 本机日志用于经验和趋势，官方客户端当前登录账号决定在线额度。历史可能包含已同步或其他账号的会话。

| 数据 | 获取和保存方式 |
| --- | --- |
| 用量 | 每 30 秒检查 Codex 本机索引与日志变化，仅提取主会话计量信息，按会话和计数区间去重 |
| 缺失的历史明细 | 按索引中的会话累计值估算，单独标出。日、周、月和趋势只计算可核实的区间 |
| 额度 | 默认每 5 分钟通过官方 `codex app-server` 查询。唤醒、展开面板、手动刷新和重置时按需更新。查询失败时显示最近可用快照及来源 |
| 本地存储 | 计数、哈希标识、读取位置和快照保存在本机。暂停后停止读取，恢复时补计仍可用的记录 |

TokenDragon 不自建服务、不上传用量、不解析对话正文，也不直接读取 API Key。启用在线额度时，已登录的官方客户端会自行联网。在设置中关闭「通过官方客户端刷新额度」即可停止由本工具发起的在线查询。

默认读取 `~/.codex/state_*.sqlite`、`sessions/` 和 `archived_sessions/`。启动环境可用绝对路径 `CODEX_HOME` 指定其他目录。统计库位于 `~/Library/Application Support/TokenDragon/usage.sqlite`。清空统计需二次确认，清空后保持暂停，恢复时重新导入历史。Codex 原始记录不受影响。

**统计限制**　历史估算可能包含无法识别的继承量。缓存命中已计入输入，不可重复相加。日志缺失或 Codex 存储格式变化可能导致明细不完整，统计结果仅供参考。

## 构建说明

以下步骤供维护者和已获授权的使用者参考。需要 macOS 14 或以上、支持 Swift Testing 的 Swift 6 工具链及 macOS SDK。已在 Apple Silicon 上验证。项目通过 Swift Package Manager 构建，无第三方包依赖。

在项目根目录执行以下命令，打包前先退出同名应用。

```sh
swift test
bash build.sh
open TokenDragon.app
```

脚本生成当前架构的应用图标和 Release 包，并验证本地签名。应用未经 Apple 公证。测试使用临时数据库、合成计量事件和模拟客户端。调试命令 `swift run TokenDragon --preview` 使用模拟数据生成深浅色预览，输出到 `.build/preview/`。

| 目录 | 内容 |
| --- | --- |
| [Sources/TokenDragon](Sources/TokenDragon) | 菜单栏、角色绘制、计量、额度与提醒 |
| [Tests/TokenDragonTests](Tests/TokenDragonTests) | 统计口径、进化、额度协议、取消与重启测试 |
| [Scripts](Scripts) | 应用元信息、图标、图鉴和横幅生成脚本 |
| [Preview](Preview) | 原创像素图和模拟界面截图 |

## 反馈与授权

可通过 [Issues](https://github.com/xy1857/TokenDragon/issues) 反馈问题或提出授权咨询。请勿公开原始会话、访问密钥、数据库、账号或真实用量截图。项目由仓库所有者维护，暂不接收外部代码修改。

Copyright © 2026 [xy1857](https://github.com/xy1857). All rights reserved. [查看完整权利声明](LICENSE)

本项目为独立开发的菜单栏工具，与 OpenAI 官方无隶属关系。
