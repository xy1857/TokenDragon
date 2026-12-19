import UniformTypeIdentifiers
import ServiceManagement
import SwiftUI
import AppKit

struct UsageChart: View {
    var rows: [DailyUsage]

    var body: some View {
        let peak = max(1, rows.map(\.combined.total).max() ?? 0)
        let dense = rows.count > 7
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: dense ? 3 : 8) {
                ForEach(rows, id: \.day) { row in
                    let last = row.day == rows.last?.day
                    let height = max(2, (geo.size.height - (dense ? 1 : 18)) * Double(row.combined.total) / Double(peak))
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: dense ? 2 : 4, style: .continuous)
                            .fill(Color.violet.opacity(row.combined.total == 0 ? 0.16 : last ? 1 : 0.46))
                            .frame(maxWidth: dense ? 9 : 22).frame(height: height)
                        if !dense {
                            Text(last ? "今天" : String(row.day.suffix(5)).replacingOccurrences(of: "-", with: "/"))
                                .font(.system(size: 10, weight: last ? .semibold : .regular, design: .rounded))
                                .foregroundStyle(last ? Color.violet : Color.secondary)
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(Rectangle())
                    .help("\(row.day)   \(row.combined.total.exact) Token\nDesktop   \(row.desktop.total.exact)\nCLI   \(row.cli.total.exact)")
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
        let current = model.growth.stage
        let selection = min(current, model.viewedStage ?? current)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 13) {
                DragonSprite(stage: selection, animated: model.motion && model.panelVisible && !model.paused)
                    .frame(width: 90, height: 75)
                VStack(alignment: .leading, spacing: 6) {
                    Text(Growth.names[selection]).font(.system(size: 19, weight: .bold))
                    Text("已解锁 \(current + 1) / 14 个形态").foregroundStyle(.white.opacity(0.8))
                    if current < 13 {
                        Text("下一形态  Lv.\(String(Growth.levels[current + 1]))")
                            .font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Color(rgb: 0xffdd9a))
                    } else { Text("图鉴已集齐").foregroundStyle(.yellow) }
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 5).foregroundStyle(.white)
            .background(LinearGradient(colors: [Color(rgb: 0x25244a), Color(rgb: 0x574797)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 15))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 7) {
                ForEach(0..<Growth.names.count, id: \.self) { stage in
                    let unlocked = stage <= current
                    Button { model.viewedStage = stage } label: {
                        VStack(spacing: 2) {
                            DragonSprite(stage: stage, silhouette: !unlocked, animated: false)
                                .frame(width: 56, height: 44).opacity(unlocked ? 1 : 0.75)
                            Text(unlocked ? Growth.names[stage] : "未解锁").font(.system(size: 11, weight: .medium))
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
                    Label("重播进化动画", systemImage: "play.circle.fill")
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
        let report = model.report
        let totals = model.totals
        let rows = Array(totals.last30.suffix(model.chartDays))
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Metric(title: "今日", value: totals.today.total, icon: "bolt.fill", color: .orange)
                Metric(title: "本周", value: totals.week.total, icon: "calendar", color: .violet)
                Metric(title: "本月", value: totals.month.total, icon: "moon.fill", color: .teal)
            }.padding(.horizontal, 6)
            InfoGroup {
                HStack {
                    Text("用量趋势").bold()
                    Spacer()
                    Picker("", selection: $model.chartDays) {
                        Text("7 天").tag(7)
                        Text("30 天").tag(30)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 120)
                }
                UsageChart(rows: rows).frame(height: 73)
                HStack {
                    Text("\(rows.first?.day.suffix(5) ?? "") 至今天")
                    Spacer()
                    Text("共 " + rows.reduce(Int64(0)) { $0 + $1.combined.total }.exact + " Token")
                }.font(.system(size: 11)).foregroundStyle(.secondary)
            }
            InfoGroup {
                line("累计 Token", report.total, color: .violet)
                Meter(value: Double(report.desktop) / Double(max(1, report.total)), color: .violet,
                      background: report.total == 0 ? .secondary.opacity(0.14) : .teal)
                source("Desktop", report.desktop)
                source("CLI", report.cli)
                Divider()
                line("已核实明细", totals.all.total)
                line("历史估算部分", report.estimated)
            }
            InfoGroup {
                Text("已核实的 Token 构成").bold()
                line("输入（含缓存）", totals.all.input)
                line("其中缓存命中", totals.all.cached)
                line("输出", totals.all.output)
            }
            InfoGroup {
                Text("工具明细").bold()
                ForEach(report.sources, id: \.source) { tool in
                    Divider()
                    HStack {
                        Text(Tool.name(tool.source)).bold()
                        Spacer()
                        Text(tool.total == 0 ? "暂无用量" : tool.total.exact + " Token")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                    }
                    Text(tool.note).font(.system(size: 11)).foregroundStyle(.secondary)
                    if tool.total > 0 {
                        Text("今日 " + tool.today.compact + "   ·   Desktop " + tool.desktop.compact + "   ·   CLI " + tool.cli.compact)
                            .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                    }
                    ForEach(model.otherQuotas.filter { $0.source == tool.source }, id: \.window) { q in
                        TimelineView(.periodic(from: .now, by: 1)) { time in
                            QuotaLine(title: Tool.title(q.window), window: q.value, now: time.date, stale: !q.active(time.date))
                        }
                        Text(q.originName + " · " + DragonClock.clock(q.observedAt, includeDay: true))
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
            InfoGroup {
                Text("成长记录").bold()
                line("历史 Token × 50%", report.historical / 2)
                line("新增 Token × 100%", report.total - report.historical)
                line("累计 EXP", report.experience, color: .violet)
            }
            Text("按上海时间统计，周一为一周的开始。每日用量仅含可核实的记录。缺少明细的历史会话按累计值估算，已计入总量及初始经验。缓存已包含在输入中。")
                .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .textSelection(.enabled)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    private func selectSave(export: Bool) {
        let panel: NSSavePanel = export ? NSSavePanel() : NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "tdsave") ?? .data]
        if export {
            panel.nameFieldStringValue = "TokenDragon-\(Int(Date().timeIntervalSince1970)).tdsave"
            panel.message = "请使用新文件名，已有存档会保留。"
        } else {
            panel.message = "自动合并重叠记录，并保留合并前的进度。"
            panel.prompt = "合并存档"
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
                setting("监测本机用量", isOn: Binding(get: { !model.paused }, set: { model.setPaused(!$0) }))
                    .disabled(model.clearing)
                setting("通过官方客户端刷新额度", isOn: $model.live).disabled(model.clearing)
                setting("额度与进化浮窗", isOn: $model.alerts)
                setting("小龙动画", isOn: $model.motion)
                setting("登录时启动", isOn: Binding(get: { model.loginEnabled }, set: { model.changeLogin($0) }))
                if let message = model.loginMessage {
                    Text(message).foregroundStyle(.orange)
                    Button("打开系统登录项设置") { SMAppService.openSystemSettingsLoginItems() }
                }
            }.toggleStyle(.switch).controlSize(.small)
            InfoGroup {
                Text("同步状态").bold()
                HStack {
                    Text("本机用量").foregroundStyle(.secondary)
                    Spacer()
                    Text(model.paused ? "已暂停" : model.updated.map { DragonClock.clock($0, includeDay: true) } ?? "等待导入")
                }
                HStack {
                    Text("Codex 额度").foregroundStyle(.secondary)
                    Spacer()
                    Text(model.paused ? "已暂停" : !model.live ? "仅本地" : model.checking ? "查询中…"
                         : model.offline ? "连接失败，保留最近快照" : model.snapshot?.isLive == true ? "已连接" : "等待查询")
                }
                if let message = model.scanError { Text(message).foregroundStyle(.orange) }
                Text("每 30 秒检查本机用量，每 5 分钟更新额度。暂停后停止读取，恢复时补计可用明细。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            InfoGroup {
                Text("成长存档").bold()
                Text("手动在不同电脑间迁移。重叠区间只计一次，合并前自动备份一份进度。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("导出…") { selectSave(export: true) }
                    Button("导入并合并…") { selectSave(export: false) }
                    if model.report.backup {
                        Button("恢复备份…") { model.confirmRestore.toggle() }
                    }
                }
                if model.report.backup && model.confirmRestore {
                    Text("将撤销最近一次合并和此后的进度。建议先导出当前存档。").foregroundStyle(.orange)
                    HStack {
                        Button("取消") { model.confirmRestore = false }
                        Button("确认恢复") { model.confirmRestore = false; model.transfer("restore") }
                    }
                }
                if let message = model.saveMessage { Text(message).foregroundStyle(Color.violet) }
                if model.report.unresolved > 0 {
                    Text("有 \(model.report.unresolved) 条记录时间冲突，重叠部分暂未计入经验。").foregroundStyle(.orange)
                }
            }.disabled(model.transferring || model.clearing)
            InfoGroup {
                Text("数据与隐私").bold()
                Text("统计仅存本机。只提取日志计量信息，不解析对话正文或读取密钥。额度查询可由 Codex 和 Antigravity 客户端联网完成。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.confirmClear {
                    Text("清除本工具的经验、统计和提醒记录并暂停。原始日志和外部存档不受影响，恢复监测后会重新定级。")
                        .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("取消") { model.confirmClear = false }
                        Spacer()
                        Button("确认清空", role: .destructive) { model.confirmClear = false; model.clear() }
                    }
                } else {
                    Button("清空本地统计…") { model.confirmClear = true }.disabled(model.clearing)
                }
            }
            HStack {
                Text("TokenDragon  2.0 Preview").foregroundStyle(.secondary)
                Spacer()
                Button("退出 TokenDragon") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }.lineSpacing(2)
    }
}
