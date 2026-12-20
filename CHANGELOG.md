# 更新记录

## [2.0.0-preview.2](https://github.com/xy1857/TokenDragon/releases/tag/v2.0.0-preview.2) · 用量明细与成长设置

- 在今日消耗、累计消耗、每日柱状图、额度条、经验条和菜单栏或托盘小龙上查看明细。Linux 托盘菜单也显示摘要。
- 新安装和旧版升级时可预览历史计入比例，默认 50%，范围 0%–100%。累计用量和经验共用一个比例，新增 Token 全额计入。统计保留原始总量与逐日实测数据。
- 下调比例时保留图鉴。支持读取 v2 和 v3 存档，新导出的 v3 记录最高解锁阶段。旧存档只能按当时账本推算阶段。合并使用目标电脑的比例。
- 新增跟随系统、简体中文和英文选项，覆盖界面、图鉴、菜单、悬停提示和后续提醒。

### English

- See exact figures on hover across the overview, daily chart and tray. Linux also shows a summary in the tray menu.
- Preview and choose how much past usage counts toward your total and EXP, from 0% to 100% with 50% selected initially. All new tokens count in full. Usage retains raw totals and verified daily trends.
- Keep unlocked forms when changing the rate. Import v2 or v3 saves and export v3 with gallery progress. Old saves can recover only the stage implied by their records. Merges use the receiving computer's rate.
- Follow the system language or choose Simplified Chinese or English for the app, gallery, menus, tips and future alerts.

## 2.0.0-preview.1 · 跨平台预览

- Mac 保留原生菜单栏并支持两种架构。Windows 和 Linux 新增 x64、ARM64 客户端。
- 六款工具在每台电脑上共同培养一只小龙。各工具的额度和历史分界独立计算。
- 旧版 Mac 账本自动迁移。新增便携存档、导入前备份、重叠区间合并、冲突计数与恢复。
- 新增五包联合预发布工作流、架构与安装检查、下载校验和第三方许可清单。
- 原版应用和配套脚本允许个人免费运行，包括日常工作。源码和美术继续保留权利。

## 1.0 · 首次公开源码

- 在 macOS 菜单栏显示像素小龙和 Codex 额度，支持深浅色模式。
- 增加 14 阶形态、1000 级成长、历史定级和动画重播。
- 增加 5 小时与每周窗口识别、重置倒计时和分阶段提醒。
- 汇总 Desktop 与 CLI 的用量，显示 7 天和 30 天趋势，区分核实值与历史估算。
- 支持本地增量读取、暂停、清空、登录启动和离线额度快照。
- 提供 Swift 测试、打包脚本及基于模拟数据的预览。

本次仅公布源代码和项目资料。使用范围以[权利声明](LICENSE)为准。
