import Foundation
import Testing
@testable import TokenDragon

@Test func weeklyPrimaryIsNotFiveHours() throws {
    let time = Date(timeIntervalSince1970: 1_750_000_000)
    let object: [String: Any] = [
        "limit_id": "codex",
        "primary": ["window_minutes": 10_080, "used_percent": 24, "resets_at": 1_750_001_000],
        "secondary": NSNull()
    ]
    let snap = try #require(LimitSnapshot.fromLog(object, at: time))
    #expect(!snap.isLive && snap.observedAt == time)
    #expect(snap.weekly == LimitWindow(remaining: 76, resetsAt: time.addingTimeInterval(1000)))
    #expect(snap.fiveHour == nil)
    #expect(try JSONDecoder().decode(LimitSnapshot.self, from: JSONEncoder().encode(snap)) == snap)
}

@Test func preferCodexOverModelSpecificBucket() throws {
    let general: [String: Any] = [
        "primary": ["windowDurationMins": 300, "usedPercent": 0.1],
        "secondary": ["windowDurationMins": 10_080, "usedPercent": 105]
    ]
    let model: [String: Any] = ["limitId": "other-model", "primary": general["primary"]!]
    let snap = try #require(LimitSnapshot.fromClient([
        "rateLimitsByLimitId": ["codex": general], "rateLimits": model
    ], at: Date()))
    #expect(snap.isLive)
    #expect(snap.fiveHour == LimitWindow(remaining: 99, resetsAt: nil))
    #expect(snap.weekly == LimitWindow(remaining: 0, resetsAt: nil))
    #expect(LimitSnapshot.fromClient(["rateLimits": model], at: Date()) == nil)
    #expect(LimitSnapshot.fromLog(["primary": ["window_minutes": 300, "used_percent": false]], at: Date()) == nil)
    #expect(LimitSnapshot.fromLog(["primary": ["window_minutes": 60, "used_percent": 0]], at: Date()) == nil)
    #expect(LimitSnapshot.fromLog([:], at: Date()) == nil)
}

private func withFakeCLI(_ script: String, run: (URL) throws -> Void) throws {
    let fm = FileManager.default
    let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: directory, withIntermediateDirectories: false,
                           attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: directory) }
    let file = directory.appendingPathComponent("codex")
    try ("#!/bin/sh\nset -eu\n" + script + "\n").write(to: file, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    try run(file)
}

@Test func readLimitsThroughStdio() throws {
    try withFakeCLI(#"""
    test "$1" = "app-server"
    test "$3" = "stdio://"
    read -r first
    case "$first" in *initialize*) ;; *) exit 1;; esac
    echo '{"id":1,"result":{}}'
    read -r second
    case "$second" in *initialized*) ;; *) exit 2;; esac
    read -r third
    case "$third" in *rateLimits*read*) ;; *) exit 3;; esac
    echo '{"method":"account/updated"}'
    printf '%s' '{"id":2,"result":{"rateLimits":{"primary":'
    echo '{"windowDurationMins":300,"usedPercent":13}}}}'
    read -r eof || exit 0
    """#) { file in
        let snap = try LimitClient(executable: file).fetch()
        #expect(snap.fiveHour?.remaining == 87)
        #expect(snap.weekly == nil)
    }
}

@Test func clientFailureAndTimeout() throws {
    try withFakeCLI(#"""
    read -r first
    echo '{"id":1,"error":{"code":-1,"message":"not logged in"}}'
    """#) { file in
        #expect(throws: LimitClientError.rejected) { try LimitClient(executable: file).fetch() }
    }
    try withFakeCLI("exec /bin/sleep 20") { file in
        let client = LimitClient(executable: file, timeout: 0.15)
        let start = ProcessInfo.processInfo.systemUptime
        #expect(throws: LimitClientError.timedOut) { try client.fetch() }
        #expect(ProcessInfo.processInfo.systemUptime - start < 3)
    }
}

@Test func cancelActiveClient() throws {
    try withFakeCLI(#"""
    read -r first
    echo "$$" > "$0.pid"
    exec /bin/sleep 20
    """#) { file in
        let client = LimitClient(executable: file, timeout: 5)
        let pidFile = file.appendingPathExtension("pid")
        let queue = DispatchQueue(label: "TokenDragon.CancelTest")
        queue.async {
            for _ in 0..<200 {
                if FileManager.default.fileExists(atPath: pidFile.path) { break }
                Thread.sleep(forTimeInterval: 0.01)
            }
            client.cancel()
        }
        #expect(throws: LimitClientError.cancelled) { try client.fetch() }
        queue.sync {}
        let text = try String(contentsOf: pidFile, encoding: .utf8)
        let pid = try #require(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(kill(pid, 0) == -1)
    }
}

@Test func earlyCancellationNeverLaunchesAChild() {
    let client = LimitClient(executable: URL(fileURLWithPath: "/not-installed"))
    client.cancel()
    #expect(throws: LimitClientError.cancelled) { try client.fetch() }
}
