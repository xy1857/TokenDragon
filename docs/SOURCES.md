# 数据来源与接入

每台电脑独立养一只龙。多个工具共享经验，额度按工具、窗口分别显示。这里列出预览版已实现的读取方式。第三方客户端的版本、账号类型、日志保留期限和启动环境都会影响可用字段。未提供的额度保持空缺。

`~` 代表当前用户主目录，在 Windows 通常对应 `%USERPROFILE%`。以下环境变量仅在应用启动时可见且值为绝对路径时生效。从桌面启动应用时，终端中的环境变量可能没有传入。

| 编程工具 | Token 计量 | 剩余额度 | 限制 |
| --- | --- | --- | --- |
| Codex Desktop 与 CLI | `~/.codex/state_*.sqlite` 中的主会话及 `sessions`、`archived_sessions` 下的 JSONL 计量事件，支持 `CODEX_HOME` | 已登录的官方 `codex app-server`，也可使用本地计量日志中的额度快照 | 只展示明确返回的 5 小时或 7 天窗口。缺明细的历史累计值标记估算 |
| Claude Code | `~/.claude/projects` 下的 JSONL，支持 `CLAUDE_CONFIG_DIR` | 可选状态栏脚本读取 `rate_limits` | 只计有 ID、时间和用量的 assistant 消息。缓存写入和读取计入输入，缓存读取另列 |
| OpenCode | `~/.local/share/opencode/opencode.db` 中的 `message` 表，支持 `XDG_DATA_HOME`。Windows 也检查 `~/AppData/Local/opencode/opencode.db` | 暂无 | 优先使用消息的 `tokens.total`，缺失时汇总可用分项。旧版散装 JSON 暂不支持 |
| Cursor | 从用量页下载 CSV，放入 `~/.tokendragon/cursor/` | 暂无 | 需要自行更新 CSV。仅统计可识别的计量行 |
| Antigravity CLI | 可选状态栏脚本接收会话累计输入、输出 | 官方 `agy usage --json` 或状态栏提供的剩余百分比 | 不读取编辑器内部数据库。仅当脚本收到明确的 Pro 或 Ultra 字段时识别对应档位。只提供剩余次数、金额时不换算百分比 |
| Grok Build | `~/.grok/sessions` 下的 `usage.json`，支持 `GROK_HOME`。编辑器导出的兼容 CSV 也可放入 `~/.tokendragon/grok/` | 暂无 | 仅统计有结束时间、轮次、总量且未标为不完整的 CLI 轮次。范围限编程工具 |

## 如何核对用量

- **原始累计**包括已核实的计量记录和标明的历史估算。每款工具首次取得用量时建立独立的历史分界。历史包括分界前可核实的记录，也包括缺失明细时纳入的估算。
- **计入用量与经验**使用同一个本机比例。应用先去重，将各工具的历史总量合并后乘以所选比例，向下取整，再加上全部新增用量。比例按 1% 调整，预选 50%。设为 0% 后原始记录仍在，可以重新计入。
- **按日查看**只包含有日期、可核实的记录。今天、本周、本月和 7 天或 30 天趋势均按上海时间计算，周一开始新的一周。悬停每日柱可查看按客户端和按编程工具拆分的两组数字，两组描述同一批记录，不能相加。
- **额度**由上游提供。悬停额度条时展示的「该工具今日实测」来自本机计量，统计日期与上游的额度周期可能不同。只有额度快照时不会产生经验，也无法根据百分比反推出精确 Token 数。

## 换机与语言

Preview 2 可导入 v2 和 v3 存档，新导出的 v3 仅含账本和最高解锁阶段。升级时建议保留旧存档。旧版没有记录图鉴历史最高阶段，导入时按原 50% 规则推算可还原的形态。新版合并后按目标电脑的比例折算，保留已解锁形态。恢复用量备份也会保留图鉴和当前比例。手动清空本地统计会重置二者。

默认跟随系统语言，也可选择简体中文或 English。选择保存在当前电脑。切换语言不改变计量日期、工具分界和额度重置时间。Linux 建议使用支持 StatusNotifierItem 的桌面或扩展。托盘不显示提示时可打开托盘菜单查看摘要，找不到图标时可再次启动应用打开窗口。

## English · Usage and migration

Each tool establishes its own history cutoff when it first reports usage. TokenDragon combines deduplicated history across tools, applies one percentage for this computer, rounds down once, and adds new usage in full. This value drives both the counted total and EXP. The default is 50%. Choosing 0% preserves all raw records.

Daily, weekly, monthly and trend views use verified dated records in Shanghai time. Weeks start on Monday. Hover over a bar to compare clients or tools. Both breakdowns cover the same tokens. A provider's quota window may cover a different period than the local daily count. Quota snapshots alone never add EXP.

Preview 2 imports v2 and v3 saves. It exports v3 with ledger data and the highest unlocked stage. Older saves only support reconstructing the stage implied by the old 50% rate. The destination keeps its own percentage and language. Changing language leaves usage and quota times unchanged.

## 三端验证矩阵

表内是各系统的接入条件和应验证的行为。共享采集器使用合成样本验证，未逐一登录第三方账号或实测所有客户端版本，无法保证某个版本或套餐一定支持。即使安装包通过启动自检，仍需按实际版本确认数据。

| 工具 | macOS 原生版 | Windows x64 与 ARM64 | Linux x64 与 ARM64 | 核对方法 |
| --- | --- | --- | --- | --- |
| Codex | 检查本机索引，额度使用应用包内或固定路径的 Codex | 检查当前 Windows 用户的索引和原生 `codex.exe` | 检查 Linux 用户的索引和原生 `codex` | 对照同账号同时间的官方额度。活动会话新增计量一次，重复刷新不增加经验 |
| Claude Code | 项目 JSONL，可配置 `python3` | 项目 JSONL，可配置 `py -3` | 项目 JSONL，可配置 `python3` | 重复 assistant 消息不累加，状态栏额度不增加经验 |
| OpenCode | 用户数据目录的 SQLite | 用户数据目录或 `AppData/Local` 中的 SQLite | 默认数据目录或 `XDG_DATA_HOME` 中的 SQLite | 按消息 ID 核对用量。上游缺少额度时不显示剩余值 |
| Cursor | 用户主目录的 CSV | Windows 用户主目录的 CSV | Linux 用户主目录的 CSV | 两次导入相同请求只增加一次经验 |
| Antigravity CLI | 可执行的 `agy`、可选 Python 脚本 | 可执行的 `agy.exe`、可选 Python 脚本 | 可执行的 `agy`、可选 Python 脚本 | 对照状态栏窗口和剩余比例。连续两次累计值之差计入新增用量 |
| Grok Build | 本机 CLI 轮次文件或编辑器 CSV | 同 Windows 用户的 CLI 轮次文件或编辑器 CSV | 同 Linux 用户的 CLI 轮次文件或编辑器 CSV | 不完整轮次不计入。与 Cursor 共享请求 ID 的 CSV 行只计一次 |

只读取当前用户有权限访问的本地文件。运行在远程主机、容器、其他用户或 WSL 的工具可能把用量留在另一个文件系统。不要为了补齐数据授予管理员权限或把含凭证的整个配置目录复制到 TokenDragon。

## 官方客户端与离线使用

要限制为本机读取，在 macOS 设置中关闭「通过官方客户端刷新额度」，在 Windows 和 Linux 设置中关闭「允许官方客户端在线查询额度」。关闭后，TokenDragon 不再发起客户端额度查询，本机用量和已有的状态栏文件仍可更新。暂停监测还会停止 TokenDragon 的本机扫描。外部编程工具及其状态栏命令独立运行。

允许在线查询时，额度刷新会尝试调用已安装的官方客户端。官方客户端可能使用自己的登录状态并访问服务。TokenDragon 不主动读取 API Key、身份凭证或浏览器 Cookie，不代替用户登录。无法获取新额度时，保留已有快照的实际采集时间。过期快照无法证明额度已回满。

Windows 和 Linux 的 Codex 查询通过标准输入输出发送 `initialize`、`initialized` 和 `account/rateLimits/read`。macOS 由原生端执行 Codex 查询。跨平台采集器在固定安装位置寻找程序，包括用户目录的 `.local/bin`、Unix 的 `/usr/local/bin` 等。Windows 也检查用户目录内的部分 Codex Desktop 和 npm 安装路径。自定义安装、版本管理器和仅提供 shell 别名时可能找不到客户端。

## 导入 Cursor 和 Grok 编程工具 CSV

1. 在对应服务中导出个人用量 CSV。在主目录新建对应文件夹，将文件复制到该目录的第一层。不要把账号凭证放入该目录。
2. 文件使用 UTF-8 和英文列名。必须有时间列和总量列。时间可用带时区的 ISO 8601 或 Unix 秒、毫秒。以下为虚构示例。

```csv
Date,Model,Request ID,Total Tokens,Output Tokens,Cache Read
2026-01-01T08:00:00+08:00,example,example-001,3200,200,2400
```

3. 等待下次本机扫描或手动刷新。相同请求 ID 跨两个 CSV 目录去重，归入首次采集的来源。没有请求 ID 时根据原始时间字段、模型、总量、输出和缓存读取构造指纹。重叠导出应保持列和时间格式一致，否则可能重复计数。不同请求恰好具有相同指纹时可能少计。
4. **只导入与 CLI 无重叠的编辑器记录。** Grok CLI 的轮次与 CSV 的请求缺少通用标识，无法自动映射。同样，若多个工具都记录了同一调用，请只保留一种计量来源。

单个 CSV 文件上限为 128 MiB。只有总量时不推断输入和输出。删除 CSV 不会倒扣已入账经验。

## 可选状态栏脚本

仅在需要接入 Claude Code 额度或 Antigravity 状态栏数据时配置。使用 Python 3.8 或更新版本，无第三方依赖。先从本仓库下载 [meter_bridge.py](../Scripts/meter_bridge.py)，保存在稳定的个人目录。应用不会自动改写任何第三方设置。

如已配置自定义状态栏，先备份原配置。以下仅展示要合并的字段，请保留其他设置。已有命令时，应由自己的包装脚本把同一份标准输入分别传给两个命令，并仅显示想保留的输出。不要将原始输入写入日志或临时文件。

### Claude Code

将以下字段合并到 `~/.claude/settings.json`，替换命令中的绝对路径。运行 Claude Code 后，客户端在可用时提供 5 小时和每周额度。只有 Claude Code 本地 JSONL 计入经验，脚本不会再次累计 Token。

```json
{
  "statusLine": {
    "type": "command",
    "command": "python3 \"/absolute/path/meter_bridge.py\" claude"
  }
}
```

参考 [Claude Code 状态栏与额度字段](https://code.claude.com/docs/en/statusline#rate-limit-usage)。

### Antigravity CLI

将以下字段合并到 `~/.gemini/antigravity-cli/settings.json`。脚本只接受明确的剩余比例及单调累计的输入、输出。首次观测到的非零会话累计值无法精确归属日期，按历史估算处理。后续快照只记录相对前一次的增量，日期使用快照时间。

```json
{
  "statusLine": {
    "type": "command",
    "command": "python3 \"/absolute/path/meter_bridge.py\" antigravity",
    "stack_with_default": true
  }
}
```

Windows 上可根据本机 Python 启动器将命令改成 `py -3 \"C:/Tools/meter_bridge.py\" antigravity` 或相应的 `claude` 命令。客户端、脚本和 TokenDragon 需要使用同一个用户主目录。WSL 和 Windows 的主目录通常分开。

参考 [Antigravity CLI 状态栏](https://antigravity.google/docs/cli/statusline/) 和 [官方用量命令](https://antigravity.google/docs/cli/commands/usage/)。

### 停用与数据保留

恢复原状态栏配置并重启对应客户端，之后即可移除脚本。桥接脚本由外部客户端触发，暂停或退出 TokenDragon 不会停止客户端调用它。

该脚本不发起网络请求。Unix 系统中新建目录使用 `0700`，快照文件使用 `0600`。Windows 文件权限由用户目录的访问控制列表决定，请保存在个人目录内。脚本不会向符号链接指向的快照文件追加数据。

脚本以追加方式写入 `~/.tokendragon/claude/status.jsonl` 或 `~/.tokendragon/antigravity/status.jsonl`。只保留采集时间、额度窗口、剩余百分比和重置时间。Antigravity 还可包含明确返回的套餐档位、会话 ID 摘要、累计输入和输出。可以在停用后自行删除这些快照文件。清空应用内进度不会删除第三方日志、手动导入的 CSV 或脚本文件，下次扫描可能再次导入尚在本机的记录。

## 计量与隐私边界

- 本地 JSONL 文件可能同时包含对话和用量。采集器会扫描文件字节并跳过无关字段，只提取计量所需字段，不保存消息正文。会话标识、消息标识和路径使用摘要。Cursor 与 Grok 的原始 CSV 仍可能含有个人信息，请妥善保管。
- 账本按来源、标识与计数区间去重。不同来源没有统一请求 ID 时无法保证识别同一次底层 API 调用。会话来源或计数口径依上游字段而定，汇总用于个人趋势跟踪，不宜用作账单。
- 验证使用隔离临时目录和合成样本。可在仓库根目录执行 `cargo test --locked --manifest-path core/Cargo.toml` 检查计量、历史比例和存档迁移。真实账号、托盘与悬停行为仍取决于具体软件版本和桌面环境。
