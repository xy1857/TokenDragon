import Foundation
import CoreFoundation

struct LimitWindow: Codable, Equatable {
    /// 0...100. A partially used window must never be reported as fully restored.
    var remaining: Int
    var resetsAt: Date?
}

struct LimitSnapshot: Codable, Equatable {
    var observedAt: Date
    var fiveHour: LimitWindow?
    var weekly: LimitWindow?
    /// True for observations from the official CLI, false for local log snapshots.
    var isLive: Bool

    static func fromLog(_ object: [String: Any], at: Date) -> LimitSnapshot? {
        parse(object, at: at, live: false)
    }

    /// Accept the result object from account/rateLimits/read, without storing any
    /// accompanying account, billing or credit information. A named model's
    /// allowance is separate from the general Codex quota.
    static func fromClient(_ result: [String: Any], at: Date) -> LimitSnapshot? {
        let byID = result["rateLimitsByLimitId"] as? [String: Any]
        guard let limits = (byID?["codex"] ?? result["rateLimits"]) as? [String: Any] else {
            return nil
        }
        return parse(limits, at: at, live: true)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    private static func parse(_ limits: [String: Any], at: Date, live: Bool) -> LimitSnapshot? {
        if let id = (limits["limitId"] ?? limits["limit_id"]) as? String,
           !id.isEmpty, id != "codex" { return nil }
        var result = LimitSnapshot(observedAt: at, fiveHour: nil, weekly: nil, isLive: live)
        for key in ["primary", "secondary"] {
            guard let item = limits[key] as? [String: Any],
                  let minutes = number(item["windowDurationMins"] ?? item["window_minutes"]),
                  let used = number(item["usedPercent"] ?? item["used_percent"]), used >= 0
            else { continue }
            // Both primary and secondary are optional. On some plans primary
            // is a weekly window and there is no five-hour window at all.
            let timestamp = number(item["resetsAt"] ?? item["resets_at"])
            let reset = timestamp.flatMap { (0..<253_402_300_800).contains($0) && $0 > 0
                ? Date(timeIntervalSince1970: $0) : nil }
            let window = LimitWindow(remaining: 100 - Int(ceil(min(used, 100))), resetsAt: reset)
            switch minutes {
            case 300: result.fiveHour = window
            case 10_080: result.weekly = window
            default: continue
            }
        }
        return result.fiveHour != nil || result.weekly != nil ? result : nil
    }
}
