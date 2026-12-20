import SwiftUI

/// A hover always reads the same snapshot as the figure under the pointer.
struct UsageHint {
    let id: String
    let title: String
    let rows: [(String, String)]

    static func today(_ day: TokenBreakdown, _ l: Language) -> Self {
        Self(id: "today", title: l.today, rows: [
            (l("已核实", "Verified"), day.total.exact + l.tokenUnit),
            (l("输入（含缓存）", "Input incl. cache"), day.input.exact),
            (l("其中缓存命中", "Cached input"), day.cached.exact),
            (l("输出", "Output"), day.output.exact)
        ])
    }

    static func counted(_ report: UsageReport, _ l: Language) -> Self {
        Self(id: "total", title: l.counted, rows: [
            (l("计入用量", "Counted"), report.experience.exact + l.tokenUnit),
            (l("历史原始用量", "Raw history"), report.historical.exact),
            (l("其中估算", "Estimated"), report.estimated.exact),
            (l("历史计入", "History") + " × \(report.historyPercent)%", report.creditedHistory.exact),
            (l("新增用量", "New usage"), report.newTokens.exact)
        ])
    }

    static func day(_ day: DailyUsage, _ l: Language) -> Self {
        var rows = [(l("已核实", "Verified"), day.combined.total.exact + l.tokenUnit),
                    ("Desktop", day.desktop.total.exact), ("CLI", day.cli.total.exact)]
        for id in day.tools.keys.sorted() {
            if let n = day.tools[id], n > 0 { rows.append((Tool.name(id), n.exact)) }
        }
        return Self(id: day.day, title: day.day, rows: rows)
    }

    static func growth(_ growth: Growth, _ l: Language) -> Self {
        var rows = [(l("累计经验", "Total EXP"), growth.xp.exact + " EXP")]
        if growth.level < 1000 {
            rows.append((l("距下一级", "To next level"), growth.next.exact + " EXP"))
            rows.append((l.nextStage, "Lv.\(Growth.levels[growth.stage + 1])"))
        } else {
            rows.append((l("当前等级", "Current level"), l("已满级", "Max level")))
        }
        return Self(id: "xp", title: l.names[growth.stage] + " · Lv.\(growth.level)", rows: rows)
    }

    static func quota(_ id: String, title: String, window: LimitWindow?, observed: Date?,
                      expired: Bool, today: Int64?, language l: Language) -> Self {
        let percent = window?.remaining
        let missing = expired ? l("待确认重置", "Pending reset") : l.noData
        let left = expired ? nil : percent
        let time: (Date) -> String = { DragonClock.clock($0, includeDay: true) + " UTC+8" }
        return Self(id: "quota-" + id + "-" + title, title: Tool.name(id) + " · " + title, rows: [
            (l("已用 / 剩余", "Used / left"), left.map { "\(100 - $0)% / \($0)%" } ?? missing),
            (l("重置时间", "Reset"), window?.resetsAt.map(time) ?? l.noData),
            (l("最后更新", "Updated"), observed.map(time) ?? l.noData),
            (l("该工具今日实测", "Today · verified"), today.map { $0.exact + l.tokenUnit } ?? l.noData)
        ])
    }
}

private struct ActiveHint {
    let hint: UsageHint
    let anchor: Anchor<CGRect>
}

private struct HintPreference: PreferenceKey {
    static var defaultValue: ActiveHint? { nil }
    static func reduce(value: inout ActiveHint?, nextValue: () -> ActiveHint?) {
        if let next = nextValue() { value = next }
    }
}

/// One active item per panel. A late exit from Monday cannot close Tuesday’s card.
final class HintSelection: ObservableObject {
    @Published private(set) var active: String?
    func clear() { active = nil }
    func update(_ id: String, visible: Bool) {
        if visible { active = id }
        else if active == id { active = nil }
    }
}

private struct HintTarget: ViewModifier {
    let hint: UsageHint
    @FocusState private var focused: Bool
    @EnvironmentObject private var selection: HintSelection

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onHover { selection.update(hint.id, visible: $0) }
            .onTapGesture { selection.update(hint.id, visible: true) }
            .focusable()
            .focused($focused)
            .onChange(of: focused) { _, value in selection.update(hint.id, visible: value) }
            .onKeyPress(keys: [.space, .return]) { _ in
                selection.update(hint.id, visible: selection.active != hint.id)
                return .handled
            }
            .onKeyPress(.escape) {
                guard selection.active == hint.id else { return .ignored }
                selection.update(hint.id, visible: false)
                return .handled
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(hint.title)
            .accessibilityValue(hint.rows.map { $0.0 + " " + $0.1 }.joined(separator: ", "))
            .anchorPreference(key: HintPreference.self, value: .bounds) {
                selection.active == hint.id ? ActiveHint(hint: hint, anchor: $0) : nil
            }
    }
}

struct UsageHintCard: View {
    let hint: UsageHint
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "chart.bar.xaxis")
                Text(hint.title).lineLimit(2)
            }.font(.system(size: 12, weight: .bold)).foregroundStyle(Color.violet)
            ForEach(hint.rows.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    Text(hint.rows[index].0).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(hint.rows[index].1)
                        .fontWeight(index == 0 ? .bold : .medium)
                        .monospacedDigit().layoutPriority(1)
                }.lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .font(.system(size: 12))
        .padding(14)
        .frame(width: 316)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.violet.opacity(0.35)))
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func usageHint(_ hint: UsageHint) -> some View {
        modifier(HintTarget(hint: hint))
    }

    /// Keep a single card inside the panel, opposite the target. This avoids
    /// clipping in scroll views and prevents a chart tooltip from stealing hover.
    func usageHintOverlay() -> some View {
        overlayPreferenceValue(HintPreference.self) { value in
            if let value {
                GeometryReader { proxy in
                    let frame = proxy[value.anchor]
                    if frame.maxY > 0, frame.minY < proxy.size.height {
                        UsageHintCard(hint: value.hint)
                            .padding(.vertical, 20)
                            .frame(maxWidth: .infinity, maxHeight: .infinity,
                                   alignment: frame.midY > proxy.size.height / 2 ? .top : .bottom)
                    }
                }.allowsHitTesting(false)
            }
        }
    }
}
