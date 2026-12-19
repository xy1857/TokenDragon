#if DEBUG
// Version 1 reference reader, used only for regression and migration tests.
import Foundation
import SQLite3
import CryptoKit

private enum UsageError: LocalizedError {
    case index, storage
    var errorDescription: String? {
        switch self {
        case .index: return "暂时无法读取 Codex 会话索引，请确认 Codex 已运行。"
        case .storage: return "本机统计缓存暂不可用，请检查磁盘空间和访问权限。"
        }
    }
}

/// Statements are scoped to each call. Only the collector's own database is writable.
private final class UsageDB {
    private let handle: OpaquePointer
    private let failure: UsageError
    init(_ url: URL, readOnly: Bool) throws {
        failure = readOnly ? .index : .storage
        var db: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        // Foundation abbreviates /private/var to /var. Resolve the parent only so
        // SQLite can still reject symlinks at the actual database filename.
        guard let parent = realpath(url.deletingLastPathComponent().path, nil) else { throw failure }
        defer { free(parent) }
        let path = String(cString: parent) + "/" + url.lastPathComponent
        guard sqlite3_open_v2(path, &db, flags | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            throw failure
        }
        handle = db
        sqlite3_busy_timeout(handle, 1500)
        try execute("PRAGMA trusted_schema=OFF")
        try execute(readOnly ? "PRAGMA query_only=ON" : "PRAGMA secure_delete=ON")
    }

    deinit { sqlite3_close(handle) }

    func execute(_ sql: String, key: String? = nil, data: Data? = nil,
                 row: (OpaquePointer) throws -> Void = { _ in }) throws {
        var raw: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &raw, nil) == SQLITE_OK, let stmt = raw else { throw failure }
        defer { sqlite3_finalize(stmt) }
        if let key, let data {
            let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(stmt, 1, key, -1, copy) == SQLITE_OK,
                  data.withUnsafeBytes({ sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32($0.count), copy) }) == SQLITE_OK
            else { throw failure }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: try row(stmt)
            case SQLITE_DONE: return
            default: throw failure
            }
        }
    }

    static func string(_ stmt: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? ""
    }
}

private struct UsageRow {
    let id: String
    let path: String
    let cli: Bool
    let total: Int64
    let modified: TimeInterval
}

private struct ImportInfo: Codable {
    var cutoff: Date
    var limits: LimitSnapshot?
}

/// Calls are serialized by the app. The source snapshot is released before reading JSONL.
final class UsageStore {
    private let root: URL
    private let local: UsageDB
    private var info: ImportInfo?
    private var cache: [String: UsageLedger] = [:]
    private let scanner: UsageScanner

    init(root: URL, database: URL) throws {
        let root = root.resolvingSymlinksInPath()
        self.root = root
        scanner = UsageScanner(root: root)
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(),
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        local = try UsageDB(database, readOnly: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: database.path)
        try local.execute("CREATE TABLE IF NOT EXISTS ledger_v1 (k TEXT PRIMARY KEY, v BLOB NOT NULL)")
        let decoder = JSONDecoder()
        try local.execute("SELECT k,v FROM ledger_v1") { stmt in
            let key = UsageDB.string(stmt, 0)
            guard let raw = sqlite3_column_blob(stmt, 1) else { throw UsageError.storage }
            let data = Data(bytes: raw, count: Int(sqlite3_column_bytes(stmt, 1)))
            if key == "import" {
                self.info = try decoder.decode(ImportInfo.self, from: data)
            } else {
                self.cache[key] = try decoder.decode(UsageLedger.self, from: data)
            }
        }
    }

    func clear() throws {
        try local.execute("DELETE FROM ledger_v1")
        info = nil
        cache.removeAll()
    }

    private func sourceRows() throws -> [UsageRow] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path),
              let version = names.compactMap({ name -> Int? in
                  guard name.hasPrefix("state_"), name.hasSuffix(".sqlite") else { return nil }
                  return Int(name.dropFirst(6).dropLast(7))
              }).max() else { throw UsageError.index }
        let db = try UsageDB(root.appendingPathComponent("state_\(version).sqlite"), readOnly: true)
        var cols = Set<String>()
        try db.execute("PRAGMA table_info(threads)") { cols.insert(UsageDB.string($0, 1)) }
        var sql = """
        SELECT id,rollout_path,source,tokens_used,\(cols.contains("updated_at") ? "updated_at" : "NULL")
        FROM threads WHERE (source='cli' OR (source='vscode' AND originator='Codex Desktop'))
        """
        if cols.contains("thread_source") { sql += " AND (thread_source IS NULL OR thread_source='user')" }
        if cols.contains("attached_thread_parent_id") { sql += " AND attached_thread_parent_id IS NULL" }
        try db.execute("PRAGMA table_info(thread_spawn_edges)") { stmt in
            if UsageDB.string(stmt, 1) == "child_thread_id" {
                sql += " AND NOT EXISTS (SELECT 1 FROM thread_spawn_edges WHERE child_thread_id=threads.id)"
            }
        }
        var rows = [UsageRow]()
        try db.execute(sql) { stmt in
            let id = UsageDB.string(stmt, 0)
            let total = sqlite3_column_int64(stmt, 3)
            guard !id.isEmpty, (0...1_000_000_000_000_000).contains(total) else { return }
            rows.append(UsageRow(id: id, path: UsageDB.string(stmt, 1), cli: UsageDB.string(stmt, 2) == "cli",
                                 total: total, modified: sqlite3_column_double(stmt, 4)))
        }
        return rows
    }

    func scan(now: Date, shouldStop: () -> Bool = { false }) throws -> UsageReport {
        if shouldStop() { throw CancellationError() }
        let rows = try sourceRows()
        var next = info ?? ImportInfo(cutoff: now)
        var changes = [String: UsageLedger]()
        for row in rows {
            if shouldStop() { throw CancellationError() }
            let key = Data(SHA256.hash(data: Data(row.id.utf8))).base64EncodedString()
            let prior = cache[key]
            let older = row.modified > 0 && row.modified < floor(next.cutoff.timeIntervalSince1970)
            var item = prior ?? UsageLedger(cli: row.cli, baseline: info == nil || older ? row.total : 0)
            item.ceiling = max(item.ceiling, row.total)
            try scanner.update(path: row.path, id: row.id, item: &item, cutoff: next.cutoff,
                               now: now, limits: &next.limits, shouldStop: shouldStop)
            if prior != item { changes[key] = item }
        }
        if !changes.isEmpty || info == nil || next.limits != info?.limits {
            let encoder = JSONEncoder()
            let upsert = "INSERT OR REPLACE INTO ledger_v1(k,v) VALUES (?,?)"
            try local.execute("BEGIN IMMEDIATE")
            do {
                try local.execute(upsert, key: "import", data: encoder.encode(next))
                for (key, item) in changes {
                    if shouldStop() { throw CancellationError() }
                    try local.execute(upsert, key: key, data: encoder.encode(item))
                }
                try local.execute("COMMIT")
            } catch {
                try? local.execute("ROLLBACK")
                throw error
            }
            // Never advance an offset or the first-import timestamp outside a committed scan.
            info = next
            cache.merge(changes) { _, new in new }
        }
        return cachedReport()
    }

    /// Used on paused launches, without opening any Codex file.
    func cachedReport() -> UsageReport {
        var result = UsageReport(latestLimits: info?.limits)
        var days = [String: DailyUsage]()
        for ledger in cache.values {
            ledger.add(to: &result, days: &days)
        }
        result.days = days.values.sorted { $0.day < $1.day }
        return result
    }
}
#endif
