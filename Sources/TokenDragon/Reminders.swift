import Foundation

enum WindowKind: String, CaseIterable, Codable {
    case fiveHour, weekly
    var title: String { self == .fiveHour ? "5 小时额度" : "每周额度" }
}

extension LimitSnapshot {
    subscript(_ kind: WindowKind) -> LimitWindow? { kind == .weekly ? weekly : fiveHour }
    func remaining(at now: Date) -> Int? {
        WindowKind.allCases.compactMap { kind -> Int? in
            guard let w = self[kind], w.resetsAt.map({ $0 > now }) ?? true else { return nil }
            return w.remaining
        }.min()
    }
}

struct Reminder: Equatable {
    enum Kind: String, Codable { case low, rest, charge, full }
    var window: WindowKind
    var kind: Kind
    var label: String? = nil
    var title: String {
        switch kind {
        case .low: return "小龙有点累了"
        case .rest: return "小龙进入休息状态"
        case .charge: return "小龙正在蓄力"
        case .full: return "满血复活！"
        }
    }
    var detail: String {
        switch kind {
        case .low: return (label ?? window.title) + "剩余不足 20%"
        case .rest: return (label ?? window.title) + "将在 30 分钟内重置"
        case .charge: return (label ?? window.title) + "将在 10 分钟内重置"
        case .full: return (label ?? window.title) + "已确认恢复至 100%"
        }
    }
}

struct QuotaJournal: Codable {
    private struct Cycle: Codable {
        var deadline: Date?
        var used: Bool
        var fired: Set<Reminder.Kind> = []
    }
    private var cycles: [WindowKind: Cycle] = [:]
    private(set) var latest: LimitSnapshot?

    /// Only a fresh measurement after a known deadline can confirm a reset.
    mutating func receive(_ update: LimitSnapshot, now: Date) -> [Reminder] {
        if let previous = latest, update.observedAt <= previous.observedAt { return [] }
        guard update.observedAt <= now.addingTimeInterval(60) else { return [] }
        latest = update
        var events = [Reminder]()
        for kind in WindowKind.allCases {
            guard let value = update[kind] else { continue }
            let old = cycles[kind]
            if let old, let deadline = old.deadline, old.used, update.observedAt >= deadline,
               now.timeIntervalSince(update.observedAt) < 300, value.remaining == 100,
               value.resetsAt.map({ $0 > now }) ?? true {
                events.append(Reminder(window: kind, kind: .full))
            }
            if old == nil || old?.deadline != value.resetsAt {
                cycles[kind] = Cycle(deadline: value.resetsAt, used: value.remaining < 100)
            } else if value.remaining < 100 { cycles[kind]?.used = true }
        }
        return events + tick(now: now)
    }

    static func state(_ value: LimitWindow, now: Date) -> Reminder.Kind? {
        if let deadline = value.resetsAt {
            let seconds = deadline.timeIntervalSince(now)
            guard seconds > 0, value.remaining < 100 else { return nil }
            if seconds <= 600 { return .charge }
            if seconds <= 1800 { return .rest }
        }
        return value.remaining < 20 ? .low : nil
    }

    func currentState(now: Date) -> Reminder.Kind? {
        let active = WindowKind.allCases.compactMap { kind in latest?[kind].flatMap { Self.state($0, now: now) } }
        return [.charge, .rest, .low].first(where: active.contains)
    }

    mutating func tick(now: Date) -> [Reminder] {
        var events = [Reminder]()
        for kind in WindowKind.allCases {
            guard let value = latest?[kind], var cycle = cycles[kind],
                  let state = Self.state(value, now: now), !cycle.fired.contains(state) else { continue }
            cycle.fired.insert(state)
            if state == .charge { cycle.fired.insert(.rest) }
            if state == .charge || state == .rest { cycle.fired.insert(.low) }
            cycles[kind] = cycle
            events.append(Reminder(window: kind, kind: state))
        }
        return events
    }
}
