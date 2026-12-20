#if DEBUG
// Version 1 reference reader, used only for regression and migration tests.
import Foundation
import Darwin
import CryptoKit

private extension TokenBreakdown {
    init?(usage: Any?) {
        guard let dict = usage as? [String: Any], let total = dict["total_tokens"] as? Int64,
              (1...1_000_000_000_000_000).contains(total) else { return nil }
        func field(_ key: String) -> Int64 { min(total, max(0, dict[key] as? Int64 ?? 0)) }
        self.init(total: total, input: field("input_tokens"), output: field("output_tokens"),
                  cached: min(field("cached_input_tokens"), field("input_tokens")))
    }

    /// Clip a measurement to a non-overlapping counter interval.
    func portion(_ n: Int64) -> Self {
        guard n != total else { return self }
        func clip(_ x: Int64) -> Int64 { Int64(Double(x) * Double(n) / Double(total)) }
        return .init(total: n, input: clip(input), output: clip(output), cached: clip(cached))
    }
}

private struct UsageInterval: Codable, Equatable {
    var start: Int64
    var tokens: TokenBreakdown
    var day: String
    var historical: Bool
    var end: Int64 { start + tokens.total }
}

private struct UsageCursor: Codable, Equatable {
    var inode: UInt64 = 0
    var modified: Int64 = 0
    var length: Int64 = 0
    var offset: Int64 = 0
    var previous: TokenBreakdown?
    // Only a metering record is fingerprinted to detect same-inode log rewrites.
    var anchor: Int64 = 0
    var digest: Data?
}

struct UsageLedger: Codable, Equatable {
    let cli: Bool
    var baseline: Int64
    var ceiling: Int64 = 0
    fileprivate var cursor = UsageCursor()
    private var ranges: [UsageInterval] = []

    init(cli: Bool, baseline: Int64) { self.cli = cli; self.baseline = baseline }

    fileprivate mutating func record(_ info: [String: Any], day: String, historical: Bool) {
        guard let current = TokenBreakdown(usage: info["total_token_usage"]) else { return }
        let prior = cursor.previous ?? TokenBreakdown()
        let upper = current.total
        guard upper > prior.total else { return }
        cursor.previous = current
        var last = TokenBreakdown(usage: info["last_token_usage"])
        if last == nil && prior.total > 0 {
            let input = max(0, current.input - prior.input)
            last = .init(total: upper - prior.total, input: input, output: max(0, current.output - prior.output),
                         cached: min(input, max(0, current.cached - prior.cached)))
        }
        guard let last else { return }
        var lower = max(prior.total, upper - last.total)
        // Replacing or paginating the file may replay old intervals or fill gaps.
        // Insert only the as-yet unobserved parts of [lower, upper).
        var i = ranges.count
        while i > 0 && ranges[i - 1].end > lower { i -= 1 }
        while lower < upper {
            if i < ranges.count && ranges[i].start <= lower {
                lower = ranges[i].end
            } else {
                let end = i < ranges.count ? min(upper, ranges[i].start) : upper
                let part = last.portion(end - lower)
                if i > 0 && ranges[i - 1].end == lower && ranges[i - 1].day == day &&
                    ranges[i - 1].historical == historical && (ranges[i - 1].start >= baseline || end <= baseline) {
                    ranges[i - 1].tokens = ranges[i - 1].tokens + part
                    i -= 1
                } else {
                    ranges.insert(UsageInterval(start: lower, tokens: part, day: day, historical: historical), at: i)
                }
                lower = end
            }
            i += 1
        }
    }

    func add(to result: inout UsageReport, days: inout [String: DailyUsage]) {
        var total = baseline, estimated = baseline, history = baseline
        for span in ranges {
            let end = min(ceiling, span.end)
            guard end > span.start else { continue }
            let counted = span.tokens.portion(end - span.start)
            let covered = max(0, min(end, baseline) - span.start)
            estimated -= covered
            total += counted.total - covered
            if span.historical { history += counted.total - covered }
            var entry = days[span.day] ?? DailyUsage(day: span.day, desktop: .init(), cli: .init())
            if cli { entry.cli = entry.cli + counted } else { entry.desktop = entry.desktop + counted }
            entry.tools["codex", default: 0] += counted.total
            days[span.day] = entry
        }
        result.historical += history
        result.estimated += estimated
        if cli { result.cli += total } else { result.desktop += total }
    }
}

final class UsageScanner {
    private let roots: [String]
    private let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let seconds = ISO8601DateFormatter()
    private let marker = Data("\"token_count\"".utf8)
    private let tokenHeader = try! NSRegularExpression(
        pattern: #"^\s*\{(?:\s*"(?:timestamp|ordinal)"\s*:\s*(?:"[^"]*"|\d+)\s*,)*\s*"type"\s*:\s*"event_msg"\s*,\s*"payload"\s*:\s*\{\s*"type"\s*:\s*"token_count""#)
    private let sessionID = try! NSRegularExpression(pattern: #""id"\s*:\s*"([^"]+)""#)

    private let forkParent = try! NSRegularExpression(pattern: #""forked_from_id"\s*:\s*"[^"]+""#)
    private let startTime = try! NSRegularExpression(pattern: #""timestamp"\s*:\s*"([^"]+)""#)

    init(root: URL) {
        roots = ["sessions", "archived_sessions"].map { root.appendingPathComponent($0).path + "/" }
    }

    private func matches(_ path: String) -> Bool {
        roots.contains { path.hasPrefix($0) }
    }

    func update(path: String, id: String, item: inout UsageLedger, cutoff: Date, now: Date,
                limits: inout LimitSnapshot?, shouldStop: () -> Bool) throws {
        var metaStat = stat()
        guard matches(path), path.hasSuffix(".jsonl"), !path.utf8.contains(0),
              !path.contains("/../"), lstat(path, &metaStat) == 0,
              (metaStat.st_mode & S_IFMT) == S_IFREG else { return }
        let old = item.cursor
        let stamp = Int64(metaStat.st_mtimespec.tv_sec) &* 1_000_000_000 &+ Int64(metaStat.st_mtimespec.tv_nsec)
        if metaStat.st_ino == old.inode && metaStat.st_size == old.length &&
            old.modified == stamp && old.offset == old.length { return }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        guard matches(resolved), resolved.hasSuffix(".jsonl") else { return }
        let fd = open(resolved, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG,
              let file = fdopen(fd, "r") else { close(fd); return }
        defer { fclose(file) }
        let modified = Int64(st.st_mtimespec.tv_sec) &* 1_000_000_000 &+ Int64(st.st_mtimespec.tv_nsec)

        var buf: UnsafeMutablePointer<CChar>?
        var size = 0
        defer { free(buf) }
        let first = getline(&buf, &size, file)
        guard first > 0, let head = buf, head[first - 1] == 10 else { return }
        // Read only the header prefix. Do not decode the metadata payload (instructions etc).
        let meta = String(decoding: Data(bytes: head, count: min(2048, first)), as: UTF8.self)
        guard meta.prefix(200).contains("\"session_meta\""),
              let match = sessionID.firstMatch(in: meta, range: NSRange(meta.startIndex..., in: meta)),
              let range = Range(match.range(at: 1), in: meta), meta[range] == id else { return }
        // A fork can replay parent events as well as inheriting its high counter.
        // Only its own measurements are eligible for the daily view and experience.
        var forkStart: Date?
        let metaRange = NSRange(meta.startIndex..., in: meta)
        if forkParent.firstMatch(in: meta, range: metaRange) != nil {
            item.baseline = 0
            if let match = startTime.firstMatch(in: meta, range: metaRange),
               let range = Range(match.range(at: 1), in: meta) {
                let stamp = String(meta[range])
                forkStart = fractional.date(from: stamp) ?? seconds.date(from: stamp)
            }
        }

        var canResume = old.inode == st.st_ino && old.length <= st.st_size && old.offset >= first &&
            (old.length < st.st_size || old.modified == modified)
        if canResume, let digest = old.digest {
            canResume = fseeko(file, old.anchor, SEEK_SET) == 0
            let n = canResume ? getline(&buf, &size, file) : -1
            canResume = n > 0 && n <= 262144 && Data(SHA256.hash(data: Data(bytes: buf!, count: n))) == digest
        }
        if !canResume { item.cursor = UsageCursor(inode: st.st_ino, offset: Int64(first)) }
        guard fseeko(file, item.cursor.offset, SEEK_SET) == 0 else { return }
        item.cursor.length = st.st_size
        item.cursor.modified = modified
        var lines = 0
        while item.cursor.offset < st.st_size {
            if lines % 256 == 0 && shouldStop() { throw CancellationError() }
            lines += 1
            let n = getline(&buf, &size, file)
            guard n > 0, let line = buf, line[n - 1] == 10 else { break } // retry incomplete tail
            let offset = item.cursor.offset
            item.cursor.offset += Int64(n)
            guard n <= 262144 else { continue }
            let prefix = Data(bytesNoCopy: line, count: min(512, n), deallocator: .none)
            guard prefix.range(of: marker) != nil else { continue }
            let header = String(decoding: prefix, as: UTF8.self)
            guard tokenHeader.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)) != nil else { continue }
            let data = Data(bytes: line, count: n)
            guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let stamp = event["timestamp"] as? String,
                  let date = fractional.date(from: stamp) ?? seconds.date(from: stamp),
                  let payload = event["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count" else { continue }
            if let forkStart, date < forkStart { continue }
            if date > now {
                // Retry from this line after clock correction, even after a long sleep.
                item.cursor.offset = offset
                break
            }
            item.cursor.anchor = offset
            item.cursor.digest = Data(SHA256.hash(data: data))
            if date > (limits?.observedAt ?? .distantPast), let values = payload["rate_limits"] as? [String: Any],
               let snapshot = LimitSnapshot.fromLog(values, at: date) { limits = snapshot }
            if let info = payload["info"] as? [String: Any] {
                item.record(info, day: DragonClock.key(date), historical: date <= cutoff)
            }
        }
    }
}
#endif
