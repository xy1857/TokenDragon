import Foundation

struct TokenBreakdown: Codable, Equatable {
    var total: Int64 = 0
    var input: Int64 = 0
    var output: Int64 = 0
    var cached: Int64 = 0

    static func + (a: Self, b: Self) -> Self {
        .init(total: a.total + b.total, input: a.input + b.input,
              output: a.output + b.output, cached: a.cached + b.cached)
    }
}

struct DailyUsage: Codable, Equatable {
    var day: String
    var desktop: TokenBreakdown
    var cli: TokenBreakdown
    var tools: [String: Int64] = [:]
    var combined: TokenBreakdown { desktop + cli }
}

struct UsageReport: Codable, Equatable {
    var days: [DailyUsage] = []
    var desktop: Int64 = 0
    var cli: Int64 = 0
    var historical: Int64 = 0
    var estimated: Int64 = 0
    var latestLimits: LimitSnapshot? = nil
    var sources: [ToolUsage] = []
    var quotas: [ToolQuota] = []
    var alerts: [ToolAlert] = []
    var unresolved = 0
    var backup = false

    var total: Int64 { desktop + cli }
    var historyPercent = 50
    var historyConfirmed = false
    var highestStage = 0
    var coreExperience: Int64?

    enum CodingKeys: String, CodingKey {
        case days, desktop, cli, historical, estimated, latestLimits, sources, quotas, alerts, unresolved, backup
        case historyPercent, historyConfirmed, highestStage
        case coreExperience = "experience"
    }

    var newTokens: Int64 { max(0, total - historical) }
    var experience: Int64 { coreExperience ?? preview(at: historyPercent) }
    var creditedHistory: Int64 { experience - newTokens }

    /// Only the draft and synthetic fixtures use local math. Committed totals come from Rust.
    func preview(at percent: Int) -> Int64 {
        let weight = Int64(min(100, max(0, percent)))
        return newTokens + (historical / 100) * weight + (historical % 100) * weight / 100
    }

    func summary(at now: Date) -> UsageSummary {
        UsageSummary(report: self, at: now)
    }
}

enum DragonClock {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }
    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func clock(_ date: Date, includeDay: Bool = false) -> String {
        let c = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        return (includeDay ? "\(c.month!)/\(c.day!) " : "") +
            String(format: "%02d:%02d", c.hour!, c.minute!)
    }
    static func countdown(_ interval: TimeInterval, language: Language = .zh) -> String {
        if interval <= 0 { return language("等待确认", "Pending") }
        let s = Int(ceil(interval))
        return (s >= 86400 ? "\(s / 86400)" + language("天 ", "d ") : "") + String(format: "%02d:%02d:%02d", (s / 3600) % 24, (s / 60) % 60, s % 60)
    }
}

struct UsageSummary {
    var last30: [DailyUsage]
    var today: TokenBreakdown
    var week: TokenBreakdown
    var month: TokenBreakdown
    var all: TokenBreakdown

    init(report: UsageReport, at now: Date) {
        let c = DragonClock.calendar
        let firstWeek = DragonClock.key(c.dateInterval(of: .weekOfYear, for: now)!.start)
        let firstMonth = DragonClock.key(c.dateInterval(of: .month, for: now)!.start)
        let key = DragonClock.key(now)
        var indexed = [String: DailyUsage]()
        var w = TokenBreakdown(), m = TokenBreakdown(), sum = TokenBreakdown()
        for row in report.days where row.day <= key {
            indexed[row.day] = row
            if row.day >= firstWeek { w = w + row.combined }
            if row.day >= firstMonth { m = m + row.combined }
            sum = sum + row.combined
        }
        last30 = (-29...0).map { offset in
            let day = DragonClock.key(c.date(byAdding: .day, value: offset, to: now)!)
            return indexed[day] ?? DailyUsage(day: day, desktop: .init(), cli: .init())
        }
        today = indexed[key]?.combined ?? .init()
        week = w
        month = m
        all = sum
    }
}

struct Growth {
    static let levels = [1, 5, 15, 30, 60, 100, 150, 220, 300, 420, 500, 650, 820, 1000]
    static let names = ["龙蛋", "破壳幼龙", "萌芽龙", "火苗龙", "赤鳞龙", "独角龙", "双角龙",
                        "飞翼龙", "烈焰龙", "雷霆龙", "星翼龙", "虚空龙", "远古神龙", "创世龙"]
    let xp: Int64
    let level: Int
    let stage: Int
    var name: String { Self.names[stage] }
    var next: Int64 { level == 1000 ? 0 : Self.threshold(level + 1) - xp }
    var progress: Double {
        guard level < 1000 else { return 1 }
        let base = Self.threshold(level)
        return Double(xp - base) / Double(Self.threshold(level + 1) - base)
    }
    static func threshold(_ level: Int) -> Int64 {
        Int64(level - 1) * Int64(level - 1) * 18_000
    }
    init(_ xp: Int64) {
        self.xp = max(xp, 0)
        let l = min(1000, 1 + Int(sqrt(Double(max(xp, 0)) / 18_000)))
        level = l
        stage = Self.levels.lastIndex(where: { $0 <= l }) ?? 0
    }
}

extension Int64 {
    var compact: String {
        for (base, unit) in [(1_000_000_000_000 as Int64, "T"), (1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K")] where self >= base {
            let n = Double(self) / Double(base)
            return String(format: n < 100 ? "%.2f" : "%.1f", n) + unit
        }
        return String(self)
    }
    var exact: String { formatted(.number.locale(Locale(identifier: "en_US"))) }
}
