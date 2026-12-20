import Foundation
import Testing
@testable import TokenDragon

@Test func languageChoicePreservesTheCountingCalendar() {
    for locale in ["zh-Hant-TW", "zh_CN", "zh-Hans", "ZH"] {
        #expect(LanguageChoice.system.resolve(preferred: [locale]) == .zh)
    }
    #expect(LanguageChoice.system.resolve(preferred: []) == .en)
    #expect(LanguageChoice.system.resolve(preferred: ["de-DE", "zh-Hans"]) == .en)
    #expect(LanguageChoice.en.resolve(preferred: ["zh-Hans"]) == .en)
    #expect(LanguageChoice.zh.resolve(preferred: ["en"]) == .zh)
    #expect(DragonClock.countdown(86401, language: .en) == "1d 00:00:01")
    #expect(DragonClock.countdown(86401, language: .zh) == "1天 00:00:01")
    #expect(Language.en.names.count == Growth.levels.count)
    #expect(Set(Language.en.names).count == Growth.levels.count)
    for kind in [Reminder.Kind.low, .charge, .rest, .full] {
        let alert = ToolAlert(source: "claude", window: "7d", kind: kind)
        #expect(Language.en.detail(alert.reminder(.en)).hasPrefix("Claude Code · Weekly"))
        #expect(Language.zh.detail(alert.reminder(.zh)).hasPrefix("Claude Code · 每周额度"))
        #expect(Language.en.title(alert.reminder(.en)) != Language.zh.title(alert.reminder(.zh)))
    }
}

@Test func hoveringOverUsageAndQuotas() {
    let day = DailyUsage(day: "2026-04-05", desktop: .init(total: 50, input: 40, output: 10, cached: 20),
                         cli: .init(total: 10, input: 9, output: 1), tools: ["codex": 50, "claude": 10])
    let history = UsageReport(desktop: 121, historical: 101, estimated: 61, historyPercent: 37)
    #expect(UsageHint.today(day.combined, .en).rows.map { $0.1 } == ["60 tokens", "49", "20", "11"])
    #expect(UsageHint.day(day, .zh).rows.map { $0.1 } == ["60 Token", "50", "10", "10", "50"])
    #expect(UsageHint.counted(history, .en).rows.map { $0.1 } == ["57 tokens", "101", "61", "37", "20"])
    #expect(UsageHint.growth(Growth(0), .en).rows.last?.1 == "Lv.5")
    #expect(UsageHint.growth(Growth(Int64.max), .en).rows.last?.1 == "Max level")
    let now = Date()
    let window = LimitWindow(remaining: 29, resetsAt: now)
    let hint = UsageHint.quota("codex", title: "Weekly", window: window, observed: now,
                               expired: false, today: 50, language: .en)
    #expect(hint.rows.first?.1 == "71% / 29%")
    #expect(hint.rows.last?.1 == "50 tokens")
    let expired = UsageHint.quota("codex", title: "Weekly", window: window, observed: now,
                                  expired: true, today: nil, language: .en)
    #expect(expired.rows.first?.1 == "Pending reset")
    #expect(expired.rows.last?.1 == "No data")
    let missing = UsageHint.quota("codex", title: "5h", window: nil, observed: nil,
                                  expired: false, today: nil, language: .zh)
    #expect(missing.rows.allSatisfy { $0.1 == "暂无数据" })
    let selection = HintSelection()
    selection.update("first", visible: true)
    selection.update("second", visible: true)
    selection.update("first", visible: false)
    #expect(selection.active == "second")
    selection.update("second", visible: false)
    #expect(selection.active == nil)
}

@Test func historyPreviewRoundsOnlyOnce() {
    let report = UsageReport(desktop: 10_000_003, cli: 1_000_000, historical: 10_000_003)
    #expect(report.preview(at: 0) == 1_000_000)
    #expect(report.preview(at: 37) == 4_700_001)
    #expect(report.preview(at: 50) == 6_000_001)
    #expect(report.preview(at: 100) == 11_000_003)
    #expect(Growth(report.preview(at: 50)).level == 19)
    #expect(Growth(report.preview(at: 20)).level == 13)
    #expect(UsageReport(desktop: Int64.max, historical: Int64.max).preview(at: 100) == Int64.max)
}

private func legacySave(in directory: URL) throws -> URL {
    let file = directory.appendingPathComponent("legacy.tdsave")
    let key = Data(repeating: 0, count: 32).base64EncodedString()
    let contents = """
    {"version":2,"ledger":{"cutoffs":{"codex":1700000000},"pending":{},"sessions":{
      "\(key)":{"source":"codex","cli":false,"baseline":10000003,"ranges":[
        {"start":10000003,"historical":false,"day":"2026-04-05",
         "tokens":{"total":1000000,"input":900000,"output":100000,"cached":1200}}
      ]}}}}
    """
    try contents.write(to: file, atomically: true, encoding: .utf8)
    return file
}

@Test func configurationAndPortableGallery() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let core = DragonCore(directory: root)
    let empty = try core.perform("cached")
    #expect(empty.historyPercent == 50 && !empty.historyConfirmed && empty.highestStage == 0)
    let old = try legacySave(in: root)
    let initial = try core.perform("import", file: old)
    #expect(initial.highestStage == 2 && !initial.historyConfirmed)
    #expect(initial.days.first?.tools == ["codex": 1_000_000])
    for percent in [0, 37, 50, 100, 0] {
        let report = try core.perform("configure", language: .en, historyPercent: percent)
        #expect(report.coreExperience == initial.preview(at: percent))
        #expect(report.total == initial.total)
        #expect(report.days == initial.days)
        #expect(report.historyConfirmed && report.historyPercent == percent)
        #expect(report.highestStage == 2)
        #expect(try core.perform("cached") == report)
        #expect(try core.perform("import", file: old) == report)
    }
    do {
        _ = try core.perform("configure", language: .en, historyPercent: 101)
        Issue.record("An invalid history percentage was accepted.")
    } catch let failure as DragonCore.Failure {
        #expect(failure.localizedDescription.contains("100"))
        #expect(failure.localizedDescription.unicodeScalars.allSatisfy { $0.isASCII })
    }
    let backup = root.appendingPathComponent("dragon.tdsave")
    _ = try core.perform("export", file: backup)
    let other = DragonCore(directory: root.appendingPathComponent("other"))
    _ = try other.perform("configure", historyPercent: 20)
    let merged = try other.perform("import", file: backup)
    #expect(merged.highestStage == 2 && merged.historyPercent == 20)
    #expect(Growth(merged.experience).stage == 1)
    #expect(try other.perform("restore").highestStage == 2)
    #expect(try other.perform("clear").highestStage == 0)
}

@Test @MainActor func pausedUpgradeAndLanguageChangeDoNotAnimateOrResume() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let suite = "test.tokendragon." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    prefs.set(true, forKey: "paused")
    prefs.set(true, forKey: "introSeen")
    prefs.set(false, forKey: "live")
    prefs.set(false, forKey: "alerts")
    prefs.set(Date(), forKey: "lastImport")
    let core = DragonCore(directory: root)
    _ = try core.perform("cached")
    _ = try core.perform("import", file: legacySave(in: root))
    let model = AppModel(defaults: prefs, directory: root)
    var requests = 0
    model.requestSetup = { requests += 1 }
    model.start()
    for _ in 0..<100 where !model.needsSetup { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(model.needsSetup && requests == 1)
    #expect(model.growth.stage == 0 && model.highestStage == 2 && model.introStage == nil)
    model.configure(75)
    #expect(!model.configuring && model.needsSetup)
    let old = model.updated
    for percent in [20, 100, 0] {
        model.configure(percent, setup: model.needsSetup)
        for _ in 0..<100 where model.configuring { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(!model.needsSetup && model.report.historyPercent == percent)
        #expect(model.lastGain == 0 && model.pose == .idle)
        #expect(model.highestStage == 2 && model.updated == old)
    }
    model.setLanguage(.zh)
    #expect(model.menuTip(now: Date()).contains("已暂停"))
    model.setLanguage(.en)
    #expect(model.menuTip(now: Date()).contains("Paused"))
    #expect(!model.loading && !model.checking && model.paused)
    model.shutdown()
    let restart = AppModel(defaults: prefs, directory: root)
    restart.start()
    for _ in 0..<100 where restart.updated == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(restart.languageChoice == .en && !restart.needsSetup)
    #expect(restart.growth.level == 8 && restart.highestStage == 2)
    #expect(restart.paused && !restart.live && !restart.alerts)
    restart.setLanguage(.system)
    #expect(restart.language == LanguageChoice.system.resolve())
    restart.shutdown()
}

@Test @MainActor func settingsCannotOverwriteHistoryDuringStartupOrPause() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let suite = "test.tokendragon." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    prefs.set(false, forKey: "live")
    let core = DragonCore(directory: root)
    _ = try core.perform("configure", historyPercent: 37)
    let original = try core.perform("import", file: legacySave(in: root))

    // Pause before the first accepted scan. No provider scan is run in this fixture.
    let first = AppModel(defaults: prefs, directory: root)
    first.page = .settings
    first.configure(50)
    first.configure(50, setup: true)
    #expect(!first.configuring && !first.needsSetup)
    first.setPaused(true)
    for _ in 0..<100 where !first.report.historyConfirmed { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(first.report == original && first.hasUsage && first.updated == nil)
    #expect(!first.loading && !first.checking && first.paused)
    first.shutdown()

    let restart = AppModel(defaults: prefs, directory: root)
    restart.start()
    restart.page = .settings
    restart.configure(50)
    restart.configure(50, setup: true)
    #expect(!restart.configuring)
    for _ in 0..<100 where !restart.report.historyConfirmed { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(restart.canConfigure(setup: false) && !restart.canConfigure(setup: true))
    #expect(try core.perform("cached") == original)
    restart.shutdown()
}

@Test @MainActor func pendingErrorsFollowCurrentLanguage() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let suite = "test.tokendragon." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    prefs.set(true, forKey: "paused")
    prefs.set("zh", forKey: "language")
    let directory = root.appendingPathComponent("store")
    _ = try DragonCore(directory: directory).perform("configure", historyPercent: 37)
    let model = AppModel(defaults: prefs, directory: directory)
    model.start()
    for _ in 0..<100 where !model.report.historyConfirmed { try await Task.sleep(nanoseconds: 10_000_000) }

    model.transfer("restore")
    model.setLanguage(.en)
    for _ in 0..<100 where model.transferring { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(model.saveMessage?.contains("Could not process") == true)

    try FileManager.default.moveItem(at: directory, to: root.appendingPathComponent("backup"))
    try Data().write(to: directory)
    model.configure(99)
    model.setLanguage(.zh)
    for _ in 0..<100 where model.configuring { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(model.configurationError?.contains("无法保存") == true)
    #expect(model.report.historyPercent == 37)
    model.shutdown()
}
