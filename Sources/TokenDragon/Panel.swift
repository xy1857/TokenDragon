import SwiftUI
import AppKit

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
    static let violet = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.68, green: 0.60, blue: 1, alpha: 1)
        : NSColor(srgbRed: 0.35, green: 0.26, blue: 0.84, alpha: 1)
    })
}

struct DragonPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    var height: CGFloat = 606
    var body: some View {
        VStack(spacing: 0) {
            if model.page == .home {
                HomeView(model: model)
            } else {
                HStack(spacing: 10) {
                    IconButton(icon: "chevron.left", help: "返回概览") { model.page = .home }
                    Text(model.page.rawValue).font(.system(size: 17, weight: .bold))
                    Spacer()
                    Image(systemName: model.page.icon).foregroundStyle(Color.violet)
                }
                .padding(.horizontal, 16).frame(height: 52)
                Divider()
                ScrollView {
                    Group {
                        switch model.page {
                        case .gallery: GalleryView(model: model)
                        case .settings: SettingsView(model: model)
                        case .stats: StatsView(model: model)
                        case .home: EmptyView()
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            Divider()
            HStack(spacing: 0) {
                ForEach(SectionPage.allCases, id: \.self) { page in
                    let active = model.page == page
                    Button {
                        model.skipIntro()
                        model.page = page
                        if page == .settings { model.syncLoginState() }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: page.icon).font(.system(size: 14))
                            Text(page.rawValue).font(.system(size: 10, weight: active ? .semibold : .medium))
                        }
                        .foregroundStyle(active ? Color.violet : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(active ? [.isSelected] : [])
                }
            }.padding(.horizontal, 5).frame(height: 54)
        }
        .frame(width: 360, height: height)
        .background(scheme == .dark ? Color(rgb: 0x191925) : Color(rgb: 0xf8f8fd))
        .font(.system(size: 12)).tint(Color.violet)
    }
}

struct IconButton: View {
    var icon: String
    var help: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                .frame(width: 27, height: 27)
                .background(Color.primary.opacity(0.09), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct Meter: View {
    let value: Double
    var color: Color = .violet
    var background: Color = .secondary.opacity(0.15)
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(background)
                Capsule().fill(color).frame(width: geo.size.width * min(1, max(0, value)))
            }
        }.frame(height: 6)
    }
}

private struct NightSky: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            func block(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
                ctx.fill(Path(CGRect(x: x, y: y, width: width, height: height)), with: .color(color))
            }
            for i in 0..<48 {
                let x = CGFloat((i * 139 + 45) % 354)
                let y = CGFloat((i * 41 + i * i * 7) % 84) + 28
                let c = Color.white.opacity(i.isMultiple(of: 4) ? 0.82 : 0.37)
                block(x, y, 1.6, 1.6, c)
                if i.isMultiple(of: 11) {
                    block(x - 2, y, 6, 1.5, c)
                    block(x, y - 2, 1.5, 6, c)
                }
            }
            // Pixel crescent, three ridgelines and a pine forest.
            for row in -6...6 {
                for col in -6...6 where col * col + row * row <= 36 &&
                        (col - 3) * (col - 3) + (row + 2) * (row + 2) > 28 {
                    block(62 + CGFloat(col * 2), 71 + CGFloat(row * 2), 2, 2, Color(rgb: 0xffe1a6))
                }
            }
            func ridge(_ seed: Int, _ y: CGFloat, _ color: Color) {
                for n in 0...Int(w / 4) {
                    let a = Double(n + seed)
                    let v = CGFloat(sin(a * 0.13) * 5 + cos(a * 0.32) * 2 + sin(a * 0.72))
                    let top = (y + v * 2 + sin(.pi * CGFloat(n) / (w / 4)) * 16).rounded()
                    block(CGFloat(n * 4), top, 4.2, h - top, color)
                }
            }
            ridge(35, 94, Color(rgb: 0x625490))
            ridge(17, 106, Color(rgb: 0x3e386e))
            ridge(34, 119, Color(rgb: 0x272546))
            for k in 0..<29 {
                let x = CGFloat((k * 37) % 365)
                if x > 108 && x < 248 { continue }
                let y = CGFloat(115 + k * 9 % 22)
                for t in 0...5 {
                    let r = CGFloat(t + 1) * 1.6
                    block(x - r, y + CGFloat(t * 4) - 18, r * 2, 8, Color(rgb: 0x22213e))
                }
            }
        }
        .background(LinearGradient(colors: [Color(rgb: 0x191934), Color(rgb: 0x3f3c82), Color(rgb: 0xa07bbb)],
                                   startPoint: .top, endPoint: .init(x: 0.5, y: 0.62)))
        .overlay(LinearGradient(colors: [.clear, Color(rgb: 0x1b1a35), Color(rgb: 0x18182f)],
                                startPoint: .init(x: 0.5, y: 0.6), endPoint: .bottom))
        .clipped()
    }
}

private struct HomeView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            Hero(model: model)
            VStack(spacing: 0) {
                HStack(spacing: 18) {
                    Metric(title: "今日消耗", value: model.totals.today.total, icon: "bolt.fill",
                           color: Color(rgb: 0xe69a33), waiting: model.updated == nil)
                    Divider().frame(height: 30)
                    Metric(title: model.report.estimated > 0 ? "累计消耗 · 含估算" : "累计消耗",
                           value: model.report.total, icon: "square.stack.3d.up.fill",
                           color: .violet, waiting: model.updated == nil)
                }
                .padding(.horizontal, 2).frame(height: 67)
                Divider()
                Spacer(minLength: 6)
                if model.panelVisible {
                    TimelineView(.periodic(from: .now, by: 1)) { time in
                        QuotaCard(model: model, now: time.date)
                    }
                } else {
                    QuotaCard(model: model, now: Date())
                }
                Spacer(minLength: 8)
                Divider()
                Spacer(minLength: 5)
                if let issue = model.scanError {
                    Text(issue).font(.system(size: 12)).foregroundStyle(.orange).frame(maxWidth: .infinity, minHeight: 62)
                } else {
                    HStack {
                        Text("最近 7 天").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button { model.page = .stats } label: {
                            HStack(spacing: 4) {
                                Text(model.totals.last30.suffix(7).reduce(Int64(0)) { $0 + $1.combined.total }.compact + " Token")
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                            }
                        }.buttonStyle(.plain).foregroundStyle(.secondary).font(.system(size: 11))
                    }
                    UsageChart(rows: Array(model.totals.last30.suffix(7))).frame(minHeight: 42, maxHeight: 69)
                        .padding(.top, 6)
                }
                Spacer(minLength: 10)
            }
            .padding(.horizontal, 19)
        }
    }
}

private struct Hero: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let g = model.growth
        let stage = model.stage
        let progress = model.introStage.map { Double($0) / Double(max(1, g.stage)) } ?? g.progress
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles").foregroundStyle(Color(rgb: 0xffd580))
                Text("TokenDragon").font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                if model.introStage != nil {
                    Button("跳过") { model.skipIntro() }.buttonStyle(.plain).padding(.trailing, 4)
                } else if model.paused {
                    Button("已暂停 · 继续") { model.setPaused(false) }.buttonStyle(.plain).disabled(model.clearing)
                } else if model.checking || model.loading {
                    ProgressView().controlSize(.small).tint(.white)
                }
                IconButton(icon: "arrow.clockwise", help: "刷新用量和额度") { model.refresh(force: true) }
                    .disabled(model.paused || model.checking || model.loading)
                IconButton(icon: "gearshape", help: "设置") { model.skipIntro(); model.syncLoginState(); model.page = .settings }
            }.padding(.horizontal, 14).padding(.top, 9)
            DragonSprite(stage: stage, pose: model.pose, animated: model.motion && model.panelVisible && !model.paused)
                .frame(width: 130, height: 110)
                .shadow(color: Color(rgb: 0x67d6ff).opacity(model.pose == .feeding ? 0.95 : 0.2), radius: 12)
                .overlay(alignment: .trailing) {
                    if model.pose == .feeding && model.lastGain > 0 {
                        Text("+\(model.lastGain.compact)").font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(rgb: 0x8ff5d0)).offset(x: 47, y: -20)
                    }
                }
            HStack(spacing: 7) {
                Text("Lv.\(String(model.introStage == nil ? g.level : Growth.levels[stage]))")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color(rgb: 0x6556c5), in: Capsule())
                Text(Growth.names[stage]).font(.system(size: 17, weight: .bold))
            }
            HStack(spacing: 8) {
                Meter(value: progress, color: Color(rgb: 0xb699ff), background: Color.white.opacity(0.14))
                    .animation(.easeInOut(duration: 0.55), value: progress)
                Text("\(Int(progress * 100))%").font(.system(size: 11, weight: .bold, design: .rounded))
            }.padding(.horizontal, 40).padding(.top, 7)
            Text(status).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                .padding(.top, 3).padding(.bottom, 12).help("当前经验 \(g.xp.exact) EXP")
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark).background(NightSky())
    }
    private var status: String {
        if model.updated == nil { return model.paused ? "已暂停监测" : model.loading ? "正在导入历史用量…" : "等待本机数据" }
        if model.introStage != nil { return "正在吸收历史经验…" }
        if model.pose == .evolving { return "进化成功 · 解锁新形态" }
        return model.growth.level == 1000 ? "已满级 · 经验仍在累积" : "距升级还需 \(model.growth.next.compact) EXP"
    }
}

struct Metric: View {
    var title: String
    var value: Int64
    var icon: String
    var color: Color
    var waiting = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).foregroundStyle(color).font(.system(size: 10))
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            Text(waiting ? "—" : value.compact).font(.system(size: 21, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(waiting ? "等待数据" : value.exact + " Token")
    }
}

struct QuotaCard: View {
    @ObservedObject var model: AppModel
    var now: Date

    private var selected: String { model.selectedTool }
    private var quotas: [ToolQuota] {
        model.otherQuotas.filter { $0.source == selected }.sorted { $0.window < $1.window }
    }
    private var source: String {
        if selected != "codex" {
            if let q = quotas.max(by: { $0.observed < $1.observed }) {
                return (model.paused ? "已暂停" : q.originName) + " · " +
                    DragonClock.clock(q.observedAt, includeDay: DragonClock.key(q.observedAt) != DragonClock.key(now))
            }
            return "暂无额度快照"
        }
        guard let snap = model.snapshot else { return model.checking ? "查询中…" : "暂无额度快照" }
        let stale = now.timeIntervalSince(snap.observedAt) > 600
        let label = model.paused ? "已暂停" : (snap.isLive ? (stale || model.offline || !model.live ? "上次查询" : "官方客户端") : "本地快照")
        return label + " · " + DragonClock.clock(snap.observedAt, includeDay: DragonClock.key(snap.observedAt) != DragonClock.key(now))
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Menu {
                    ForEach(["codex", "claude", "opencode", "cursor", "antigravity", "grok"], id: \.self) { id in
                        Button { model.selectedTool = id } label: {
                            if id == selected { Label(Tool.name(id), systemImage: "checkmark") }
                            else { Text(Tool.name(id)) }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(Tool.name(selected)).font(.system(size: 14, weight: .bold, design: .rounded))
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    }.foregroundStyle(Color.violet)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Text("剩余额度").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Text(source).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            if selected == "codex" {
                ForEach(WindowKind.allCases, id: \.self) { kind in
                    QuotaLine(title: kind.title, window: model.snapshot?[kind], now: now, teal: kind == .fiveHour)
                }
            } else if selected == "claude" {
                ForEach(["5h", "7d"], id: \.self) { key in
                    let quota = quotas.first { $0.window == key }
                    QuotaLine(title: Tool.title(key), window: quota?.value, now: now,
                              teal: key == "5h", stale: quota?.active(now) == false)
                }
            } else {
                VStack(spacing: 9) {
                    ForEach(quotas.prefix(2), id: \.window) { q in
                        QuotaLine(title: Tool.title(q.window), window: q.value, now: now,
                                  teal: q == quotas.first, stale: !q.active(now))
                    }
                    if quotas.count < 2 {
                        if quotas.isEmpty { Text("暂无数据").foregroundStyle(.secondary) }
                        if let usage = model.report.sources.first(where: { $0.source == selected }) {
                            Text(usage.note).foregroundStyle(.secondary).font(.system(size: 11))
                        }
                    }
                }.frame(maxWidth: .infinity, minHeight: 68)
            }
        }
    }
}

struct QuotaLine: View {
    let title: String
    let window: LimitWindow?
    let now: Date
    var teal = false
    var stale = false
    var body: some View {
        let seconds = window?.resetsAt?.timeIntervalSince(now)
        let expired = (seconds ?? 1) <= 0 || stale
        let left = window?.remaining ?? 0
        let color: Color = left < 20 ? .orange : (teal ? Color(rgb: 0x259e93) : .violet)
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).help(title)
                if let seconds, !expired, let reset = window?.resetsAt {
                    Text(DragonClock.countdown(seconds)).font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary).fixedSize().help("重置时间 " + DragonClock.clock(reset, includeDay: true))
                }
                Spacer()
                if window == nil || expired {
                    Text(expired ? "待确认重置" : "暂无数据").foregroundStyle(.secondary).font(.system(size: 11)).fixedSize()
                } else {
                    Text("\(left)%").foregroundStyle(color).font(.system(size: 13, weight: .bold, design: .rounded)).fixedSize()
                }
            }
            Meter(value: expired ? 0 : Double(left) / 100, color: color)
        }
    }
}
