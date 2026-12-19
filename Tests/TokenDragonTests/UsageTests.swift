import Foundation
import SQLite3
import Testing
@testable import TokenDragon

private final class UsageFixture {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let start = ISO8601DateFormatter().date(from: "2026-01-01T15:59:59Z")!
    var next: Date { start.addingTimeInterval(10) }
    var file: URL { root.appendingPathComponent("sessions/private-id.jsonl") }
    var cache: URL { root.appendingPathComponent("local.sqlite") }

    init() throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        try sql("""
        CREATE TABLE threads (id TEXT PRIMARY KEY, rollout_path TEXT, tokens_used INTEGER,
        source TEXT, originator TEXT, thread_source TEXT, attached_thread_parent_id TEXT);
        CREATE TABLE thread_spawn_edges (child_thread_id TEXT);
        INSERT INTO threads VALUES ('private-id','\(file.path)',1200,'vscode','Codex Desktop','user',NULL),
            ('cli','',200,'cli','codex-tui',NULL,NULL),
            ('sub','',123,'vscode','Codex Desktop','user','private-id'),
            ('spawn','',123,'cli','codex-tui','user',NULL),
            ('other','',123,'vscode','extension','user',NULL);
        INSERT INTO thread_spawn_edges VALUES ('spawn');
        """)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func sql(_ text: String) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open(root.appendingPathComponent("state_5.sqlite").path, &db) == SQLITE_OK,
              sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    }

    func store() throws -> UsageStore { try UsageStore(root: root, database: cache) }

    let header = #"{"timestamp":"2026-01-01T15:58:00Z","type":"session_meta","payload":{"id":"private-id","instructions":"never-store-me"}}"# + "\n"

    func event(_ total: Int, _ last: Int, after: Bool = false) -> String {
        let stamp = after ? "2026-01-01T16:00:01.042Z" : "2026-01-01T15:59:00Z"
        return #"{"timestamp":"\#(stamp)","ordinal":3,"type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"total_tokens":\#(last),"input_tokens":\#(last-4),"cached_input_tokens":2,"output_tokens":4}}}}"# + "\n"
    }

    func replace(_ lines: String) throws {
        try (header + lines).write(to: file, atomically: true, encoding: .utf8)
    }

    func append(_ text: String) throws {
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        try output.seekToEnd()
        try output.write(contentsOf: Data(text.utf8))
    }
}

@Test func usageReplayPartialLineAndRestart() throws {
    let f = try UsageFixture()
    try f.replace(f.event(1100, 100) + f.event(1100, 100) + f.event(1200, 100))
    let store = try f.store()
    let initial = try store.scan(now: f.start)
    #expect(initial.total == 1400)
    #expect(initial.historical == 1400)
    #expect(initial.estimated == 1200)
    #expect(initial.experience == 700)
    #expect(initial.days.first?.desktop == TokenBreakdown(total: 200, input: 192, output: 8, cached: 4))
    try f.sql("UPDATE threads SET tokens_used=1600 WHERE id='private-id'")
    try f.append(String(f.event(1600, 80, after: true).dropLast()))
    #expect(try store.scan(now: f.next) == initial)
    try f.append("\n" + f.event(1550, 150, after: true))
    let changed = try store.scan(now: f.next)
    #expect(changed.experience == 780)
    #expect(changed.days.map(\.day) == ["2026-01-01", "2026-01-02"])
    #expect(changed.days.last?.combined.total == 80)
    #expect(try f.store().scan(now: f.next) == changed)
    try f.replace(f.event(1100, 100) + f.event(1200, 100) + f.event(1600, 80, after: true))
    #expect(try store.scan(now: f.next) == changed)
    try FileManager.default.removeItem(at: f.file)
    #expect(try store.scan(now: f.next) == changed)
    let contents = try Data(contentsOf: f.cache)
    for secret in ["private-id", "never-store-me", f.root.path] {
        #expect(contents.range(of: Data(secret.utf8)) == nil)
    }
}

@Test func usageHistoricalBackfillAndIndependentLimits() throws {
    let f = try UsageFixture()
    let store = try f.store()
    let initial = try store.scan(now: f.start)
    #expect(initial.estimated == 1400 && initial.days.isEmpty)
    try f.replace(f.event(1200, 500))
    try f.append(#"{"timestamp":"2026-01-01T16:00:00Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"primary":{"window_minutes":10080,"used_percent":42}}}}"# + "\n")
    let backfill = try store.scan(now: f.next)
    #expect(backfill.estimated == 900)
    #expect(backfill.experience == initial.experience)
    #expect(backfill.latestLimits?.weekly?.remaining == 58)
    try f.replace(f.event(1200, 1200))
    let complete = try store.scan(now: f.next)
    #expect(complete.estimated == 200)
    #expect(complete.days.first?.desktop.total == 1200)
    #expect(complete.latestLimits == backfill.latestLimits)
    try store.clear()
    try f.sql("DELETE FROM threads")
    #expect(try store.scan(now: f.next) == UsageReport())
}

@Test func usageNewForkAndCancellation() throws {
    let f = try UsageFixture()
    try f.sql("DELETE FROM threads")
    let store = try f.store()
    #expect(try store.scan(now: f.start) == UsageReport())
    try f.sql("INSERT INTO threads VALUES ('private-id','\(f.file.path)',8600,'cli','codex-tui',NULL,NULL)")
    try f.replace(f.event(8600, 50, after: true))
    #expect(throws: CancellationError.self) { try store.scan(now: f.next, shouldStop: { true }) }
    let live = try f.store().scan(now: f.next)
    #expect(live.cli == 50 && live.desktop == 0 && live.historical == 0 && live.experience == 50)
}

@Test func usageIgnoresEscapedFiles() throws {
    let f = try UsageFixture()
    let external = f.root.appendingPathComponent("outside.jsonl")
    try (f.header + f.event(1200, 100)).write(to: external, atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: f.file, withDestinationURL: external)
    let store = try f.store()
    #expect(try store.scan(now: f.start).days.isEmpty)
    try FileManager.default.removeItem(at: f.file)
    try (f.header.replacingOccurrences(of: "private-id", with: "wrong") + f.event(1200, 100))
        .write(to: f.file, atomically: true, encoding: .utf8)
    #expect(try store.scan(now: f.start).days.isEmpty)
}

@Test func usageForkExcludesReplayedParentAndArchiveIsStable() throws {
    let f = try UsageFixture()
    let header = #"{"timestamp":"2026-01-01T15:59:30Z","type":"session_meta","payload":{"id":"private-id","forked_from_id":"old-thread"}}"# + "\n"
    try (header + f.event(1100, 1100) + f.event(1200, 100, after: true))
        .write(to: f.file, atomically: true, encoding: .utf8)
    let store = try f.store()
    let report = try store.scan(now: f.next)
    #expect(report.desktop == 100 && report.historical == 300 && report.estimated == 200)
    let archived = f.root.appendingPathComponent("archived_sessions/moved.jsonl")
    try FileManager.default.createDirectory(at: archived.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: f.file, to: archived)
    try f.sql("UPDATE threads SET rollout_path='\(archived.path)' WHERE id='private-id'")
    #expect(try store.scan(now: f.next) == report)
}

@Test func usageRecoversAfterClockCorrection() throws {
    let f = try UsageFixture()
    let store = try f.store()
    try f.replace(f.event(1200, 100))
    let initial = try store.scan(now: f.start)
    try f.sql("UPDATE threads SET tokens_used=1275 WHERE id='private-id'")
    try f.append(f.event(1275, 75, after: true).replacingOccurrences(of: "16:00:01", with: "16:08:01"))
    #expect(try store.scan(now: f.next) == initial)
    let corrected = f.start.addingTimeInterval(600)
    let report = try f.store().scan(now: corrected)
    #expect(report.experience == initial.experience + 75)
    #expect(report.days.last?.desktop.total == 75)
    #expect(try f.store().scan(now: corrected) == report)
}

@Test @MainActor func pausedLaunchAndLocalOnlyReset() async throws {
    let f = try UsageFixture()
    try f.replace(f.event(1200, 100))
    let suite = "test.tokendragon." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    prefs.set(false, forKey: "live")
    let directory = f.root.appendingPathComponent("test-app")
    let cache = directory.appendingPathComponent("usage.sqlite")
    let before = try UsageStore(root: f.root, database: cache).scan(now: f.start)
    #expect(before.total == 1400)
    prefs.set(true, forKey: "paused")
    prefs.set(f.start, forKey: "lastImport")
    try f.sql("UPDATE threads SET tokens_used=9000")
    let paused = AppModel(defaults: prefs, directory: directory)
    paused.start()
    for _ in 0..<100 where paused.updated == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(paused.paused && paused.report.total == 1400)
    #expect(paused.report.experience == 700)
    #expect(!paused.checking)
    #expect(paused.report.estimated == before.estimated)
    #expect(paused.report.days == before.days)
    #expect(paused.report.sources.count == 6)
    #expect(try DragonCore(directory: directory).perform("cached") == paused.report)
    paused.clear()
    for _ in 0..<100 where paused.clearing { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(paused.report.total == 0 && paused.paused)
    #expect(paused.updated == nil)
    #expect(FileManager.default.fileExists(atPath: f.file.path))
    paused.shutdown()
}

@Test func portableSaveCrossesSwiftBridge() throws {
    #expect(DragonCore.selfTest())
    let f = try UsageFixture()
    try f.replace(f.event(1100, 100) + f.event(1200, 100))
    let a = DragonCore(directory: f.root.appendingPathComponent("source"))
    let b = DragonCore(directory: f.root.appendingPathComponent("target"))
    let v1 = try UsageStore(root: f.root, database: a.directory.appendingPathComponent("usage.sqlite"))
    let old = try v1.scan(now: f.start)
    let path = f.root.appendingPathComponent("小龙.tdsave")
    let exported = try a.perform("export", file: path)
    #expect(exported.total == old.total)
    #expect(exported.days == old.days)
    #expect(exported.experience == old.experience)
    let first = try b.perform("import", file: path)
    #expect(first.backup)
    #expect(first.experience == old.experience)
    #expect(try b.perform("import", file: path) == first)
    #expect(throws: DragonCore.Failure.self) { try a.perform("export", file: path) }
    try Data("broken".utf8).write(to: path)
    #expect(throws: DragonCore.Failure.self) { try b.perform("import", file: path) }
    #expect(try b.perform("cached") == first)
    #expect(try b.perform("restore").total == 0)
    #expect(try a.perform("cached").total == old.total)
}
