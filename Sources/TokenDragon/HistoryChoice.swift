import SwiftUI

struct LanguagePicker: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let l = model.language
        Picker(l("语言", "Language"), selection: Binding(get: { model.languageChoice }, set: model.setLanguage)) {
            Text(l("跟随系统", "System")).tag(LanguageChoice.system)
            Text("简体中文").tag(LanguageChoice.zh)
            Text("English").tag(LanguageChoice.en)
        }
        .pickerStyle(.segmented).labelsHidden()
    }
}

private final class HistoryDraft: ObservableObject {
    @Published var percent: Int
    var previous = 50
    init(_ percent: Int) { self.percent = percent }
}

struct HistoryChoice: View {
    @ObservedObject var model: AppModel
    @StateObject private var draft: HistoryDraft
    private var percent: Int { draft.percent }
    private let setup: Bool

    init(model: AppModel, setup: Bool = false) {
        self.model = model
        self.setup = setup
        _draft = StateObject(wrappedValue: HistoryDraft(model.report.historyPercent))
    }

    private func row(_ label: String, _ value: String, highlight: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(highlight ? Color.violet : .primary)
        }.lineLimit(1).minimumScaleFactor(0.8)
    }

    var body: some View {
        let l = model.language
        let report = model.report
        let count = report.preview(at: percent)
        let g = Growth(count)
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                let label = l("计入历史 Token", "Include past tokens")
                Text(label).fontWeight(.semibold)
                Spacer()
                Toggle(label, isOn: Binding(
                    get: { percent != 0 },
                    set: { enabled in
                        if !enabled { draft.previous = max(1, percent) }
                        draft.percent = enabled ? draft.previous : 0
                    }
                )).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            HStack(spacing: 10) {
                Slider(value: Binding(get: { Double(percent) }, set: { draft.percent = Int($0.rounded()) }),
                       in: 0...100)
                    .accessibilityLabel(l("历史计入比例", "History percentage"))
                    .accessibilityValue("\(percent)%")
                Stepper(value: $draft.percent, in: 0...100) {
                    Text("\(percent)%").monospacedDigit().bold().frame(width: 42, alignment: .trailing)
                }.fixedSize()
            }
            row(l("原始历史用量", "Past tokens"), report.historical.exact)
            row(l("折算后历史用量", "Past tokens counted"), (count - report.newTokens).exact)
            row(l("新增用量", "New tokens"), report.newTokens.exact)
            Divider()
            row(l("累计用量", "Counted total"), count.exact + l.tokenUnit, highlight: true)
            HStack(spacing: 10) {
                DragonSprite(stage: g.stage, animated: false).frame(width: 63, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Lv.\(String(g.level))  " + l.names[g.stage])
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(count.exact + " EXP").monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Text(l("预览", "Preview")).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.violet)
            }.padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.violet.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            Text(l("新增用量始终按 1∶1 计入。调整比例会改变等级和当前形态，已解锁的图鉴和原始记录都会保留。",
                   "New tokens count in full. Changing the percentage can change your level and form. Unlocked forms and original records are kept."))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error = model.configurationError { Text(error).foregroundStyle(.orange) }
            HStack {
                if !setup {
                    Button(l.cancel) { draft.percent = report.historyPercent }
                        .disabled(percent == report.historyPercent)
                }
                Spacer()
                if model.configuring { ProgressView().controlSize(.small) }
                Button(setup ? l("确认并开始", "Confirm and start") : l("确认调整", "Apply changes")) {
                    model.configure(percent, setup: setup)
                }.buttonStyle(.borderedProminent)
                    .disabled(!setup && percent == report.historyPercent)
            }
        }
        .disabled(!model.canConfigure(setup: setup))
        .onChange(of: report.historyPercent) { _, value in draft.percent = value }
    }
}

struct HistoryWelcome: View {
    @ObservedObject var model: AppModel
    var body: some View {
        let l = model.language
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("TokenDragon").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Color.violet)
                    Spacer()
                    if model.paused { Text(l.paused).foregroundStyle(.secondary) }
                }
                LanguagePicker(model: model)
                VStack(alignment: .leading, spacing: 6) {
                    Text(l("历史用量计入多少？", "How much history counts?"))
                        .font(.system(size: 21, weight: .bold))
                    Text(l("默认按 50% 计入累计用量和经验，可随时在设置里修改。",
                           "By default, 50% counts toward total usage and EXP. You can change this in Settings."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HistoryChoice(model: model, setup: true).padding(15)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
            }.padding(20)
        }
    }
}
