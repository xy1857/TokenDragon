import UniformTypeIdentifiers
import ServiceManagement
import SwiftUI
import AppKit

struct UsageChart: View {
    var rows: [DailyUsage]
    var language: Language

    var body: some View {
        let peak = max(1, rows.map(\.combined.total).max() ?? 0)
        let dense = rows.count > 7
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(rows, id: \.day) { row in
                    let last = row.day == rows.last?.day
                    let height = max(2, (geo.size.height - (dense ? 1 : 18)) * Double(row.combined.total) / Double(peak))
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: dense ? 2 : 4, style: .continuous)
                            .fill(Color.violet.opacity(row.combined.total == 0 ? 0.16 : last ? 1 : 0.46))
                            .frame(maxWidth: dense ? 9 : 22).frame(height: height)
                        if !dense {
                            Text(last ? language("今天", "Today") : String(row.day.suffix(5)).replacingOccurrences(of: "-", with: "/"))
                                .font(.system(size: 10, weight: last ? .semibold : .regular, design: .rounded))
                                .foregroundStyle(last ? Color.violet : Color.secondary)
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .padding(.horizontal, dense ? 1 : 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .usageHint(.day(row, language))
                }
            }
        }
    }
}

private struct InfoGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 11, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .background(Color.primary.opacity(0.044), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct GalleryView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let l = model.language
        let current = model.highestStage
        let selection = min(current, model.viewedStage ?? model.growth.stage)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 13) {
                DragonSprite(stage: selection, animated: model.motion && model.panelVisible && !model.paused)
                    .frame(width: 90, height: 75)
                VStack(alignment: .leading, spacing: 6) {
                    Text(l.names[selection]).font(.system(size: 19, weight: .bold))
                    Text(l("已解锁 \(current + 1) / 14 个形态", "\(current + 1) / 14 forms unlocked")).foregroundStyle(.white.opacity(0.8))
                    if current < 13 {
                        Text(l.nextStage + "  Lv.\(String(Growth.levels[current + 1]))")
                            .font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Color(rgb: 0xffdd9a))
                    } else { Text(l("图鉴已集齐", "Gallery complete")).foregroundStyle(.yellow) }
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 5).foregroundStyle(.white)
            .background(LinearGradient(colors: [Color(rgb: 0x25244a), Color(rgb: 0x574797)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 15))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 7) {
                ForEach(0..<l.names.count, id: \.self) { stage in
                    let unlocked = stage <= current
                    Button { model.viewedStage = stage } label: {
                        VStack(spacing: 2) {
                            DragonSprite(stage: stage, silhouette: !unlocked, animated: false)
                                .frame(width: 56, height: 44).opacity(unlocked ? 1 : 0.75)
                            Text(unlocked ? l.names[stage] : l("未解锁", "Locked")).font(.system(size: 11, weight: .medium))
                            Text("Lv.\(String(Growth.levels[stage]))")
                                .font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 3)
                        .background(stage == selection ? Color.violet.opacity(0.13) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.violet.opacity(stage == selection ? 0.8 : 0)))
                    }.buttonStyle(.plain).disabled(!unlocked)
                }
            }
            if model.motion && !model.paused && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                Button { model.replayIntro() } label: {
                    Label(l("重播进化动画", "Replay evolution"), systemImage: "play.circle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.violet)
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.plain).disabled(model.updated == nil)
            }
        }
    }
}

struct StatsView: View {
    @ObservedObject var model: AppModel

    func line(_ title: String, _ number: Int64, color: Color = .primary) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(number.exact).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(color)
        }
    }
    func source(_ title: String, _ value: Int64) -> some View {
        let percent = Double(value) / Double(max(1, model.report.total))
        return line(title + "  " + String(format: "%.1f%%", percent * 100), value)
    }
    var body: some View {
        let l = model.language
        let report = model.report
        let totals = model.totals
        let rows = Array(totals.last30.suffix(model.chartDays))
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Metric(title: l("今日", "Today"), value: totals.today.total, icon: "bolt.fill", color: .orange)
                    .usageHint(.today(totals.today, l))
                Metric(title: l("本周", "This week"), value: totals.week.total, icon: "calendar", color: .violet)
                    .help(totals.week.total.exact + l.tokenUnit)
                Metric(title: l("本月", "This month"), value: totals.month.total, icon: "moon.fill", color: .teal)
                    .help(totals.month.total.exact + l.tokenUnit)
            }.padding(.horizontal, 6)
            InfoGroup {
                HStack {
                    Text(l("用量趋势", "Usage trend")).bold()
                    Spacer()
                    Picker("", selection: $model.chartDays) {
                        Text(l("7 天", "7 days")).tag(7)
                        Text(l("30 天", "30 days")).tag(30)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 120)
                }
                UsageChart(rows: rows, language: l).frame(height: 73)
                HStack {
                    Text("\(rows.first?.day.suffix(5) ?? "")" + l(" 至今天", " – today"))
                    Spacer()
                    Text(l("共 ", "") + rows.reduce(Int64(0)) { $0 + $1.combined.total }.exact + l.tokenUnit)
                }.font(.system(size: 11)).foregroundStyle(.secondary)
            }
            InfoGroup {
                line(l("原始累计 Token", "Raw total"), report.total, color: .violet)
                Meter(value: Double(report.desktop) / Double(max(1, report.total)), color: .violet,
                      background: report.total == 0 ? .secondary.opacity(0.14) : .teal)
                source("Desktop", report.desktop)
                source("CLI", report.cli)
                Divider()
                line(l("已核实明细", "Verified"), totals.all.total)
                line(l("历史估算部分", "Estimated"), report.estimated)
            }
            InfoGroup {
                Text(l("已核实的 Token 构成", "Verified token breakdown")).bold()
                line(l("输入（含缓存）", "Input incl. cache"), totals.all.input)
                line(l("其中缓存命中", "Cached input"), totals.all.cached)
                line(l("输出", "Output"), totals.all.output)
            }
            InfoGroup {
                Text(l("工具明细", "Usage by tool")).bold()
                ForEach(report.sources, id: \.source) { tool in
                    Divider()
                    HStack {
                        Text(Tool.name(tool.source)).bold()
                        Spacer()
                        Text(tool.total == 0 ? l("暂无用量", "No usage records") : tool.total.exact + l.tokenUnit)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                    }
                    Text(tool.note).font(.system(size: 11)).foregroundStyle(.secondary)
                    if tool.total > 0 {
                        let today = totals.last30.last?.tools[tool.source]?.compact ?? l.noData
                        Text(l("今日 ", "Today ") + today + "   ·   Desktop " + tool.desktop.compact + "   ·   CLI " + tool.cli.compact)
                            .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                    }
                    ForEach(model.otherQuotas.filter { $0.source == tool.source }, id: \.window) { q in
                        TimelineView(.periodic(from: .now, by: 1)) { time in
                            QuotaLine(language: l, tool: tool.source, today: totals.last30.last?.tools[tool.source],
                                      observed: q.observedAt, title: l.title(q.window), window: q.value,
                                      now: time.date, stale: !q.active(time.date))
                        }
                        Text(l.origin(q.origin) + " · " + DragonClock.clock(q.observedAt, includeDay: true))
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
            InfoGroup {
                Text(l("成长记录", "Growth")).bold()
                line(l("历史原始用量", "Raw history"), report.historical)
                line(l("历史计入", "History") + " × \(report.historyPercent)%", report.creditedHistory)
                line(l("新增 Token × 100%", "New tokens × 100%"), report.total - report.historical)
                line(l("累计 EXP", "Total EXP"), report.experience, color: .violet)
            }
            Text(l("按上海时间统计，周一为一周的开始。每日用量仅含可核实的记录。缺少明细的历史会话按累计值估算，计入原始总量。缓存已包含在输入中。", "Shanghai time (UTC+8). Weeks start on Monday. Daily usage includes verified records only. Raw totals include session estimates. Cached tokens are part of input."))
                .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .textSelection(.enabled)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    private var l: Language { model.language }

    private func selectSave(export: Bool) {
        let panel: NSSavePanel = export ? NSSavePanel() : NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "tdsave") ?? .data]
        if export {
            panel.nameFieldStringValue = "TokenDragon-\(Int(Date().timeIntervalSince1970)).tdsave"
            panel.message = l("请使用新文件名，已有存档会保留。", "Use a new name. Existing saves are preserved.")
        } else {
            panel.message = l("自动合并重叠记录，并保留合并前的进度。", "Overlapping records count once. Previous progress is backed up.")
            panel.prompt = l("合并存档", "Merge save")
        }
        model.pickingFile?(true)
        defer { model.pickingFile?(false) }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.transfer(export ? "export" : "import", file: url)
    }

    private func setting(_ name: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(name)
            Spacer()
            Toggle(name, isOn: isOn).labelsHidden()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InfoGroup {
                Text(l("语言", "Language")).bold()
                LanguagePicker(model: model)
            }
            if model.report.historyConfirmed {
                InfoGroup {
                    HistoryChoice(model: model)
                }
            }
            InfoGroup {
                setting(l("监测本机用量", "Monitor local usage"), isOn: Binding(get: { !model.paused }, set: { model.setPaused(!$0) }))
                    .disabled(model.clearing || model.configuring)
                setting(l("通过官方客户端刷新额度", "Check quotas via official clients"), isOn: $model.live).disabled(model.clearing || model.configuring)
                setting(l("额度与进化浮窗", "Quota and evolution alerts"), isOn: $model.alerts)
                setting(l("小龙动画", "Dragon animation"), isOn: $model.motion)
                setting(l("登录时启动", "Open at login"), isOn: Binding(get: { model.loginEnabled }, set: { model.changeLogin($0) }))
                if let message = model.loginMessage {
                    Text(message).foregroundStyle(.orange)
                    Button(l("打开系统登录项设置", "Open Login Items settings")) { SMAppService.openSystemSettingsLoginItems() }
                }
            }.toggleStyle(.switch).controlSize(.small)
            InfoGroup {
                Text(l("同步状态", "Sync status")).bold()
                HStack {
                    Text(l("本机用量", "Local usage")).foregroundStyle(.secondary)
                    Spacer()
                    Text(model.paused ? l("已暂停", "Paused") : model.updated.map { DragonClock.clock($0, includeDay: true) } ?? l("等待导入", "Waiting for import"))
                }
                HStack {
                    Text(l("Codex 额度", "Codex quota")).foregroundStyle(.secondary)
                    Spacer()
                    Text(model.paused ? l("已暂停", "Paused") : !model.live ? l("仅本地", "Local only") : model.checking ? l("查询中…", "Checking…")
                         : model.offline ? l("连接失败，保留最近快照", "Offline · last snapshot") : model.snapshot?.isLive == true ? l("已连接", "Connected") : l("等待查询", "Pending"))
                }
                if let message = model.scanError { Text(message).foregroundStyle(.orange) }
                Text(l("每 30 秒检查本机用量，每 5 分钟更新额度。暂停后停止读取，恢复时补计可用明细。", "Checks local usage every 30 seconds and quotas every 5 minutes. Pausing stops collection. Resuming includes any available records."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            InfoGroup {
                Text(l("成长存档", "Dragon saves")).bold()
                Text(l("手动在不同电脑间迁移。重叠区间只计一次，合并前自动备份一份进度，按本机设置的历史比例折算。", "Transfer across devices. Overlaps count once. A backup is made before merging. Your local history percentage applies."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button(l("导出…", "Export…")) { selectSave(export: true) }
                    Button(l("导入并合并…", "Merge…")) { selectSave(export: false) }
                    if model.report.backup {
                        Button(l("恢复备份…", "Restore…")) { model.confirmRestore.toggle() }
                    }
                }
                .controlSize(.small)
                if model.report.backup && model.confirmRestore {
                    Text(l("将撤销最近一次合并和此后的进度。建议先导出当前存档。", "This undoes the last merge and later usage. Export your current save first.")).foregroundStyle(.orange)
                    HStack {
                        Button(l("取消", "Cancel")) { model.confirmRestore = false }
                        Button(l("确认恢复", "Restore backup")) { model.confirmRestore = false; model.transfer("restore") }
                    }
                }
                if let message = model.saveMessage { Text(message).foregroundStyle(Color.violet) }
                if model.report.unresolved > 0 {
                    Text(l("有 \(model.report.unresolved) 条记录时间冲突，重叠部分暂未计入经验。",
                           "\(model.report.unresolved) conflicting records. Overlaps are excluded.")).foregroundStyle(.orange)
                }
            }.disabled(model.transferring || model.clearing || model.configuring)
            InfoGroup {
                Text(l("数据与隐私", "Data and privacy")).bold()
                Text(l("统计仅存本机。只提取日志计量信息，不解析对话正文或读取密钥。额度查询可由 Codex 和 Antigravity 客户端联网完成。", "Usage stays on this Mac. Only metering data is collected. Conversations and keys are not read. Codex and Antigravity can check quotas online."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.confirmClear {
                    Text(l("清除本工具的经验、图鉴、统计和提醒记录并暂停。原始日志和外部存档不受影响，恢复监测后会重新定级。", "Erase local EXP, gallery unlocks, usage and reminders, then pause. Source logs and exported saves are unaffected. Resuming recalculates your level."))
                        .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(l("取消", "Cancel")) { model.confirmClear = false }
                        Spacer()
                        Button(l("确认清空", "Erase data"), role: .destructive) { model.confirmClear = false; model.clear() }
                    }
                } else {
                    Button(l("清空本地统计…", "Erase local data…")) { model.confirmClear = true }.disabled(model.clearing || model.configuring)
                }
            }
            HStack {
                Text("TokenDragon  2.0 Preview 2").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(l("退出 TokenDragon", "Quit TokenDragon")) { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }.lineSpacing(2)
    }
}
