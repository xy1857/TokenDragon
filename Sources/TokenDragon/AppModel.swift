import AppKit
import SwiftUI
import ServiceManagement

protocol QuotaSource: AnyObject {
    func fetch() throws -> LimitSnapshot
    func cancel()
}
extension LimitClient: QuotaSource, @unchecked Sendable {}

private final class UsageReader: @unchecked Sendable {
    let queue = DispatchQueue(label: "local.tokendragon.usage", qos: .utility)
    let database: URL
    let core: DragonCore
    init(database: URL) {
        self.database = database
        core = DragonCore(directory: database.deletingLastPathComponent())
    }
}

enum SectionPage: String, CaseIterable {
    case home = "概览", gallery = "成长图鉴", stats = "使用统计", settings = "设置"
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .gallery: return "square.grid.2x2.fill"
        case .stats: return "chart.bar.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

extension Reminder.Kind {
    var pose: DragonPose {
        switch self {
        case .low: return .tired
        case .charge: return .charging
        case .rest: return .resting
        case .full: return .restored
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    nonisolated static let dataDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/TokenDragon", isDirectory: true)
    @Published var selectedTool = "codex"
    @Published var saveMessage: String?
    @Published private(set) var transferring = false
    var pickingFile: ((Bool) -> Void)?
    private var lastProviderCheck = Date.distantPast
    @Published var page = SectionPage.home {
        didSet { confirmRestore = false; confirmClear = false; viewedStage = nil }
    }
    @Published var chartDays = 7
    @Published var viewedStage: Int?
    @Published var confirmRestore = false
    @Published var confirmClear = false
    @Published private(set) var report = UsageReport()
    @Published private(set) var totals = UsageReport().summary(at: Date())
    @Published private(set) var updated: Date?
    @Published private(set) var loading = false
    @Published private(set) var checking = false
    @Published private(set) var scanError: String?
    @Published private(set) var offline = false
    @Published private(set) var journal = QuotaJournal()
    @Published private(set) var paused: Bool
    @Published private(set) var clearing = false
    @Published private(set) var loginEnabled = false
    @Published private(set) var loginMessage: String?
    @Published private(set) var pose = DragonPose.idle
    @Published private(set) var lastGain: Int64 = 0
    @Published private(set) var introStage: Int?
    @Published var panelVisible = false
    @Published var alerts: Bool { didSet { defaults.set(alerts, forKey: "alerts") } }
    @Published var motion: Bool { didSet { defaults.set(motion, forKey: "motion") } }
    @Published var live: Bool {
        didSet {
            defaults.set(live, forKey: "live")
            if live { refresh(force: true) }
            else { stopClient(); DragonCore.cancel(); offline = false; useLog() }
        }
    }
    var growth: Growth { Growth(report.experience) }
    var stage: Int { introStage ?? growth.stage }
    var snapshot: LimitSnapshot? { journal.latest }
    var notice: ((Reminder) -> Void)?
    var evolved: ((Int) -> Void)?
    var dismissNotices: (() -> Void)?

    private let defaults: UserDefaults
    private let reader: UsageReader
    private var request: QuotaSource?
    private let limitQueue = DispatchQueue(label: "local.tokendragon.quota", qos: .utility)
    private var cancelFlag = Progress(totalUnitCount: 1)
    private var lastScan = Date.distantPast
    private var lastCheck = Date.distantPast
    private var retryReset = Date.distantPast
    private var lastDay = DragonClock.key(Date())
    private var momentTask: Task<Void, Never>?
    private var introTask: Task<Void, Never>?
    private var transient: DragonPose?

    init(defaults: UserDefaults = .standard,
         directory: URL = AppModel.dataDirectory) {
        self.defaults = defaults
        reader = UsageReader(database: directory.appendingPathComponent("usage.sqlite"))
        paused = defaults.bool(forKey: "paused")
        live = defaults.object(forKey: "live") as? Bool ?? true
        alerts = defaults.object(forKey: "alerts") as? Bool ?? true
        motion = defaults.object(forKey: "motion") as? Bool ?? true
        if let data = defaults.data(forKey: "journal"),
           let saved = try? JSONDecoder().decode(QuotaJournal.self, from: data) { journal = saved }
    }

    func start() {
        if !paused { refresh(force: true); return }
        let reader = reader
        guard FileManager.default.fileExists(atPath: reader.database.path) else { return }
        reader.queue.async { [weak self] in
            let result = Result { try reader.core.perform("cached") }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.paused, !self.clearing else { return }
                guard case .success(let report) = result else {
                    self.scanError = "本地进度读取失败，原数据已保留。"
                    return
                }
                self.report = report
                self.totals = report.summary(at: Date())
                self.updated = self.defaults.object(forKey: "lastImport") as? Date
            }
        }
    }

    func syncLoginState() {
        let status = SMAppService.mainApp.status
        loginEnabled = status == .enabled || status == .requiresApproval
        loginMessage = status == .requiresApproval ? "请在系统设置的「登录项」中允许启动。" : nil
    }

    func changeLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            syncLoginState()
        } catch {
            syncLoginState()
            loginMessage = "请将应用移至「应用程序」后重试，或在系统设置中管理登录项。"
        }
    }

    func setPaused(_ value: Bool) {
        guard !clearing, !transferring else { return }
        paused = value
        defaults.set(value, forKey: "paused")
        if value {
            cancelFlag.cancel()
            DragonCore.cancel()
            loading = false
            stopClient()
            momentTask?.cancel()
            transient = nil
            skipIntro()
            pose = .idle
            dismissNotices?()
        } else {
            refresh(force: true)
        }
    }

    func clear() {
        guard !clearing, !transferring else { return }
        setPaused(true)
        clearing = true
        let reader = reader
        reader.queue.async { [weak self] in
            let result = Result { try reader.core.perform("clear") }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.clearing = false
                switch result {
                case .success:
                    self.scanError = nil
                    self.saveMessage = nil
                    self.report = UsageReport()
                    self.totals = self.report.summary(at: Date())
                    self.updated = nil
                    self.journal = QuotaJournal()
                    self.offline = false
                    self.defaults.removeObject(forKey: "journal")
                    self.defaults.removeObject(forKey: "introSeen")
                    self.defaults.removeObject(forKey: "lastImport")
                case .failure: self.scanError = "清空本机统计失败，请重试。"
                }
            }
        }
    }

    func shutdown() {
        cancelFlag.cancel()
        DragonCore.cancel()
        stopClient()
        introTask?.cancel()
        momentTask?.cancel()
        dismissNotices?()
        // Allow the client's bounded cancellation/reaping path to complete before exiting.
        limitQueue.sync {}
        reader.queue.sync {}
    }

    func refresh(force: Bool = false) {
        guard !paused else { return }
        let now = Date()
        if force || now.timeIntervalSince(lastScan) > 8 { scan(force: force || now.timeIntervalSince(lastProviderCheck) >= 60) }
        if live && (force || now.timeIntervalSince(lastCheck) > 60) { checkLimits() }
    }

    func tick(now: Date) {
        let day = DragonClock.key(now)
        if day != lastDay { lastDay = day; totals = report.summary(at: now) }
        guard !paused else { return }
        let providerDue = live && otherQuotas.contains { q in
            guard let reset = q.expires else { return false }
            return reset <= now && lastProviderCheck < reset
        }
        if providerDue || now.timeIntervalSince(lastScan) >= 30 || lastScan > now {
            scan(force: providerDue)
        }
        let due = WindowKind.allCases.contains { kind in
            guard let reset = snapshot?[kind]?.resetsAt else { return false }
            return reset <= now && lastCheck < reset
        }
        if live && (now.timeIntervalSince(lastCheck) >= 300 || now < lastCheck ||
                    (due && now >= retryReset)) {
            if due { retryReset = now.addingTimeInterval(30) }
            checkLimits()
        }
        if let reset = snapshot, WindowKind.allCases.contains(where: {
            guard let d = reset[$0]?.resetsAt else { return false }
            return d <= now && now.timeIntervalSince(d) < 300
        }), live, now.timeIntervalSince(lastCheck) >= 60 { checkLimits() }
        var next = journal
        let events = next.tick(now: now)
        if !events.isEmpty { save(next, events) }
        updatePose()
    }

    private func scan(force: Bool = false) {
        guard !loading, !paused, !transferring else { return }
        loading = true
        let flag = Progress(totalUnitCount: 1)
        cancelFlag = flag
        let now = Date()
        lastScan = now
        let online = live && (force || now.timeIntervalSince(lastProviderCheck) >= 300 || now < lastProviderCheck)
        if online { lastProviderCheck = now }
        let reader = reader
        reader.queue.async { [weak self] in
            guard !flag.isCancelled else { return }
            let result = Result { try reader.core.perform("scan", online: online) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !flag.isCancelled else { return }
                self.loading = false
                switch result {
                case .success(let value): self.accept(value)
                case .failure(let error):
                    self.scanError = (error as? LocalizedError)?.errorDescription ?? "本地统计暂不可用，请稍后重试。"
                }
            }
        }
    }

    private func accept(_ value: UsageReport) {
        let previous = growth.stage
        let delta = updated == nil ? 0 : value.experience - report.experience
        report = value
        totals = value.summary(at: Date())
        updated = Date()
        defaults.set(updated, forKey: "lastImport")
        scanError = nil
        if !live || offline || snapshot == nil { useLog() }
        for event in value.alerts where event.source != "codex" {
            if event.kind == .full { flash(.restored, seconds: 5) }
            if alerts { notice?(event.reminder) }
        }
        updatePose()
        if delta > 0, introStage == nil {
            if growth.stage > previous {
                flash(.evolving, seconds: 3.5)
                if alerts { evolved?(stage) }
            } else if transient == nil {
                lastGain = delta
                flash(.feeding, seconds: 2.7)
            }
        }
        showIntroIfNeeded()
    }

    private func stopClient() {
        request?.cancel()
        request = nil
        checking = false
    }

    private func checkLimits() {
        guard live, !checking, !paused else { return }
        checking = true
        lastCheck = Date()
        let client = LimitClient()
        request = client
        limitQueue.async { [weak self] in
            let response = try? client.fetch()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.request === client else { return }
                self.request = nil
                self.checking = false
                self.offline = response == nil
                if let response { self.receive(response) }
                else { self.useLog() }
            }
        }
    }

    private func useLog() {
        if let log = report.latestLimits { receive(log) }
    }

    private func receive(_ snapshot: LimitSnapshot) {
        guard snapshot.observedAt > (journal.latest?.observedAt ?? .distantPast) else { return }
        var next = journal
        let events = next.receive(snapshot, now: Date())
        save(next, events)
    }

    private func save(_ next: QuotaJournal, _ events: [Reminder]) {
        journal = next
        if let data = try? JSONEncoder().encode(journal) { defaults.set(data, forKey: "journal") }
        for event in events {
            if event.kind == .full { flash(.restored, seconds: 5) }
            if alerts { notice?(event) }
        }
        updatePose()
    }

    func replayIntro() {
        guard !paused, updated != nil else { return }
        defaults.removeObject(forKey: "introSeen")
        page = .home
        showIntroIfNeeded()
    }

    var showWelcome: Bool { !paused && !defaults.bool(forKey: "introSeen") }

    func showIntroIfNeeded() {
        guard panelVisible, showWelcome, updated != nil,
              introTask == nil, page == .home else { return }
        if !motion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            defaults.set(true, forKey: "introSeen")
            return
        }
        let target = growth.stage
        introTask = Task { [weak self] in
            for i in 0...target {
                guard !Task.isCancelled, let self else { return }
                self.introStage = i
                self.updatePose()
                try? await Task.sleep(nanoseconds: i == 0 || i == target ? 850_000_000 : 360_000_000)
            }
            if !Task.isCancelled { self?.skipIntro() }
        }
    }

    func skipIntro() {
        if introTask != nil { defaults.set(true, forKey: "introSeen") }
        introTask?.cancel()
        introTask = nil
        introStage = nil
        updatePose()
    }

    private func flash(_ value: DragonPose, seconds: Double) {
        transient = value
        updatePose()
        momentTask?.cancel()
        momentTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.transient = nil
            self.lastGain = 0
            self.updatePose()
        }
    }

    var otherQuotas: [ToolQuota] { report.quotas.filter { $0.source != "codex" } }
    func lowestRemaining(at now: Date) -> Int? {
        let extra = otherQuotas.filter { $0.active(now) }.map { $0.value.remaining }
        return (extra + [snapshot?.remaining(at: now)].compactMap { $0 }).min()
    }

    private func quotaPose() -> DragonPose? {
        let now = Date()
        let active = otherQuotas.filter { $0.active(now) }.compactMap { QuotaJournal.state($0.value, now: now) }
        let kinds = active + [journal.currentState(now: now)].compactMap { $0 }
        return [.charge, .rest, .low].first(where: kinds.contains)?.pose
    }

    func transfer(_ op: String, file: URL? = nil) {
        guard !transferring, !clearing else { return }
        transferring = true
        saveMessage = "正在处理存档…"
        let reader = reader
        reader.queue.async { [weak self] in
            let result = Result { try reader.core.perform(op, file: file) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.transferring = false
                switch result {
                case .success(let value):
                    let gain = value.experience - self.report.experience
                    self.report = value
                    self.totals = value.summary(at: Date())
                    if op == "export" { self.saveMessage = "已导出本机成长存档。" }
                    else {
                        self.updated = Date()
                        self.defaults.set(self.updated, forKey: "lastImport")
                        self.saveMessage = op == "import" ? "合并完成，新增 " + gain.exact + " EXP。" : "已恢复合并前的进度。"
                    }
                    self.scanError = nil
                    self.updatePose()
                case .failure(let error):
                    self.saveMessage = (error as? DragonCore.Failure)?.errorDescription ?? "存档处理失败，请检查文件。"
                }
            }
        }
    }

    private func updatePose() {
        let next: DragonPose = paused ? .idle : (introStage != nil ? .evolving :
                        (transient ?? quotaPose() ?? .idle))
        if next != pose { pose = next }
    }
}

#if DEBUG
extension AppModel {
    /// Deterministic counts for documentation. Do not open a real index or run Codex.
    func loadDemo() {
        let now = Date()
        let amounts: [Int64] = [2, 4, 3, 8, 2, 5, 4, 3, 1, 5, 7, 5, 3, 4, 7, 6, 2, 4, 8, 9, 5, 4, 6, 3, 7, 4, 11, 8, 14, 9]
        let days = amounts.enumerated().map { index, count -> DailyUsage in
            let date = DragonClock.calendar.date(byAdding: .day, value: index - 29, to: now)!
            func parts(_ n: Int64) -> TokenBreakdown {
                .init(total: n, input: n * 9 / 10, output: n / 10, cached: n / 2)
            }
            return .init(day: DragonClock.key(date), desktop: parts(count * 800_000), cli: parts(count * 200_000))
        }
        let total: Int64 = 1_600_000_000
        let liveTokens: Int64 = 134_000_000
        let measured = amounts.reduce(0, +) * 1_000_000
        report = .init(days: days, desktop: total * 4 / 5, cli: total / 5,
                       historical: total - liveTokens, estimated: total - measured)
        totals = report.summary(at: now)
        updated = now
        paused = false
        var demo = QuotaJournal()
        _ = demo.receive(.init(observedAt: now, fiveHour: .init(remaining: 68, resetsAt: now.addingTimeInterval(8850)),
                               weekly: .init(remaining: 42, resetsAt: now.addingTimeInterval(209340)), isLive: false), now: now)
        journal = demo
    }
}
#endif
