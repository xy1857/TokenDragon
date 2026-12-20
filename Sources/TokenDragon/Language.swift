import Foundation

/// Store the choice, not the resolved locale. The counting calendar is independent.
enum LanguageChoice: String, CaseIterable {
    case system, zh, en
    func resolve(preferred: [String] = Locale.preferredLanguages) -> Language {
        switch self {
        case .system:
            let code = preferred.first?.lowercased().prefix { $0 != "_" && $0 != "-" }
            return code == "zh" ? .zh : .en
        case .zh: return .zh
        case .en: return .en
        }
    }
}

enum Language: String {
    case zh, en
    func callAsFunction(_ chinese: String, _ english: String) -> String {
        self == .zh ? chinese : english
    }
    var noData: String { self("暂无数据", "No data") }
    var paused: String { self("已暂停", "Paused") }
    var cancel: String { self("取消", "Cancel") }
    var today: String { self("今日消耗", "Today") }
    var tokenUnit: String { self(" Token", " tokens") }
    var counted: String { self("累计消耗", "Counted total") }
    var weekly: String { self("每周额度", "Weekly") }
    var fiveHours: String { self("5 小时额度", "5 hours") }
    var nextStage: String { self("下一形态", "Next form") }
    var names: [String] {
        self == .zh ? Growth.names : [
            "Dragon Egg", "Hatchling", "Sprout", "Ember", "Redscale", "Onehorn", "Twin Horn",
            "Skywing", "Flame", "Thunder", "Starwing", "Void", "Ancient", "Genesis"
        ]
    }
    func page(_ page: SectionPage) -> String {
        switch page {
        case .home: return self("概览", "Overview")
        case .gallery: return self("成长图鉴", "Gallery")
        case .stats: return self("使用统计", "Usage")
        case .settings: return self("设置", "Settings")
        }
    }
    func title(_ window: String) -> String {
        switch window {
        case "5h": return fiveHours
        case "7d": return weekly
        default: return window
        }
    }
    func origin(_ id: String) -> String {
        switch id {
        case "client", "agy": return self("客户端快照", "Client")
        case "bridge": return self("状态栏快照", "Status line")
        default: return self("本地快照", "Local")
        }
    }
    func title(_ event: Reminder) -> String {
        switch event.kind {
        case .low: return self("小龙有点累了", "Feeling tired")
        case .rest: return self("小龙进入休息状态", "Taking a rest")
        case .charge: return self("小龙正在蓄力", "Charging up")
        case .full: return self("满血复活！", "Back at full power!")
        }
    }
    func detail(_ event: Reminder) -> String {
        let name = event.label ?? (event.window == .weekly ? weekly : fiveHours)
        switch event.kind {
        case .low: return name + self("剩余不足 20%", " · Under 20% left")
        case .rest: return name + self("将在 30 分钟内重置", " · Resets in 30 min or less")
        case .charge: return name + self("将在 10 分钟内重置", " · Resets in 10 min or less")
        case .full: return name + self("已确认恢复至 100%", " · Restored to 100%")
        }
    }
}
