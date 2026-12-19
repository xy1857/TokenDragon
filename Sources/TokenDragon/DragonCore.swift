import Foundation

@_silgen_name("td_request")
private func coreRequest(_ directory: UnsafePointer<CChar>, _ request: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
@_silgen_name("td_release")
private func releaseResponse(_ value: UnsafeMutablePointer<CChar>)
@_silgen_name("td_test")
private func runCoreTests() -> Bool
@_silgen_name("td_cancel")
private func cancelQuery()

enum Tool {
    static let names = ["codex": "Codex", "claude": "Claude Code", "opencode": "OpenCode",
                        "cursor": "Cursor", "antigravity": "Antigravity", "grok": "Grok Build"]
    static func name(_ source: String) -> String { names[source] ?? source }
    static func title(_ window: String) -> String {
        switch window {
        case "5h": return "5 小时额度"
        case "7d": return "每周额度"
        default: return window
        }
    }
}

struct ToolUsage: Codable, Equatable {
    let source: String
    let total, today, cli, desktop: Int64
    let note: String
}

struct ToolQuota: Codable, Equatable {
    let source, window: String
    let remaining: Double
    let reset, observed: TimeInterval
    let origin: String
    var observedAt: Date { Date(timeIntervalSince1970: observed) }
    var expires: Date? { reset > 0 ? Date(timeIntervalSince1970: reset) : nil }
    var value: LimitWindow { LimitWindow(remaining: Int(remaining.rounded(.down)), resetsAt: expires) }
    var originName: String {
        switch origin {
        case "client", "agy": return "客户端快照"
        case "bridge": return "状态栏快照"
        default: return "本地快照"
        }
    }
    func active(_ now: Date) -> Bool {
        expires.map { $0 > now } ?? (now.timeIntervalSince(observedAt) < 1800)
    }
}

struct ToolAlert: Codable, Equatable {
    let source, window: String
    let kind: Reminder.Kind
    var reminder: Reminder {
        Reminder(window: window == "7d" ? .weekly : .fiveHour, kind: kind,
                 label: Tool.name(source) + " · " + Tool.title(window) + " ")
    }
}

struct DragonCore {
    let directory: URL
    private struct Request: Encodable {
        let op: String
        let online: Bool
        let path: String?
    }
    private struct Status: Decodable {
        let ok: Bool
        let error: String?
    }
    struct Failure: LocalizedError { let errorDescription: String? }

    func perform(_ operation: String, online: Bool = false, file: URL? = nil) throws -> UsageReport {
        let bytes = try JSONEncoder().encode(Request(op: operation, online: online, path: file?.path))
        let call = String(decoding: bytes, as: UTF8.self)
        guard let raw = directory.path.withCString({ dir in call.withCString { coreRequest(dir, $0) } }) else {
            throw Failure(errorDescription: "无法启动本地统计引擎")
        }
        defer { releaseResponse(raw) }
        let data = Data(bytes: raw, count: strlen(raw))
        let decoder = JSONDecoder()
        let status = try decoder.decode(Status.self, from: data)
        guard status.ok else { throw Failure(errorDescription: status.error) }
        var report = try decoder.decode(UsageReport.self, from: data)
        let codex = report.quotas.filter { $0.source == "codex" }
        if let latest = codex.map(\.observedAt).max() {
            let current = codex.filter { $0.observedAt == latest }
            report.latestLimits = .init(observedAt: latest,
                fiveHour: current.first { $0.window == "5h" }?.value,
                weekly: current.first { $0.window == "7d" }?.value, isLive: false)
        }
        return report
    }

    static func cancel() { cancelQuery() }

    static func selfTest() -> Bool {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: work) }
        guard runCoreTests(), let report = try? Self(directory: work).perform("cached") else { return false }
        return report.total == 0 && report.sources.count == 6 && report.quotas.isEmpty
    }
}
