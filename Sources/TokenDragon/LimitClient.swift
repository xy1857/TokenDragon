import Foundation
import Darwin

enum LimitClientError: Error, Equatable {
    case unavailable, cancelled, timedOut, rejected, invalidResponse, noWindows
}

/// A short-lived app-server process, used exclusively for quota reads. Call
/// fetch() on a serial background queue. cancel() can be called on the UI thread.
final class LimitClient {
    private let executable: URL?
    private let timeout: TimeInterval
    private let lock = NSLock()
    private var active: Process?
    private var cancelled = false

    init(executable: URL? = nil, timeout: TimeInterval = 15) {
        self.executable = executable
        self.timeout = timeout
    }

    private static func installedClient() -> URL? {
        let fm = FileManager.default
        let bundles = [
            "ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "Codex.app/Contents/Resources/codex",
            "Codex.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        ]
        let locations = ["/Applications", fm.homeDirectoryForCurrentUser.path + "/Applications"]
        let paths = locations.flatMap { folder in bundles.map { folder + "/" + $0 } }
            + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        // Never run a binary relative to the current project, shell or user PATH.
        guard let path = paths.first(where: { fm.isExecutableFile(atPath: $0) }) else { return nil }
        return URL(fileURLWithPath: path)
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if let active, active.isRunning { active.terminate() }
    }

    private func checkCancellation() throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw LimitClientError.cancelled }
    }

    func fetch() throws -> LimitSnapshot {
        let child = Process()
        lock.lock()
        if active != nil {
            lock.unlock()
            throw LimitClientError.unavailable
        }
        if cancelled {
            lock.unlock()
            throw LimitClientError.cancelled
        }
        active = child
        lock.unlock()
        defer {
            lock.lock()
            active = nil
            lock.unlock()
        }

        guard let url = executable ?? Self.installedClient() else { throw LimitClientError.unavailable }
        child.executableURL = url
        child.arguments = ["app-server", "--listen", "stdio://"]
        child.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let input = Pipe(), output = Pipe()
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting, reader = output.fileHandleForReading
        // Child exit during a short write must yield EPIPE instead of SIGPIPE.
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw LimitClientError.unavailable
        }
        try checkCancellation()
        do { try child.run() } catch { throw LimitClientError.unavailable }
        defer {
            try? writer.close() // EOF is app-server's normal shutdown signal.
            try? reader.close()
            Self.reap(child)
        }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var buffer = Data()

        func send(_ request: [String: Any]) throws {
            try checkCancellation()
            var bytes = try JSONSerialization.data(withJSONObject: request)
            bytes.append(0x0a)
            do { try writer.write(contentsOf: bytes) } catch { throw LimitClientError.unavailable }
        }

        func reply(id: Int) throws -> [String: Any] {
            while true {
                try checkCancellation()
                let left = deadline - ProcessInfo.processInfo.systemUptime
                guard left > 0 else { throw LimitClientError.timedOut }
                if let ending = buffer.firstIndex(of: 0x0a) {
                    let line = buffer[..<ending]
                    buffer.removeSubrange(...ending)
                    if line.isEmpty { continue }
                    guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
                    else { throw LimitClientError.invalidResponse }
                    // Skip unsolicited app-server notifications.
                    guard message["id"] as? Int == id, message["method"] == nil else { continue }
                    if message["error"] != nil { throw LimitClientError.rejected }
                    guard let result = message["result"] as? [String: Any] else {
                        throw LimitClientError.invalidResponse
                    }
                    return result
                }
                guard buffer.count <= 1_048_576 else { throw LimitClientError.invalidResponse }
                var pollFD = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
                let ready = poll(&pollFD, 1, Int32(min(100, ceil(left * 1000))))
                if ready == 0 || (ready < 0 && errno == EINTR) { continue }
                try checkCancellation()
                guard ready > 0 else { throw LimitClientError.unavailable }
                var block = [UInt8](repeating: 0, count: 8192)
                let count = Darwin.read(reader.fileDescriptor, &block, block.count)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw LimitClientError.unavailable }
                buffer.append(contentsOf: block.prefix(count))
            }
        }

        try send(["id": 1, "method": "initialize", "params": [
            "clientInfo": ["name": "token_dragon", "title": "TokenDragon", "version": "1.0.0"]
        ]])
        _ = try reply(id: 1)
        try send(["method": "initialized"])
        try send(["id": 2, "method": "account/rateLimits/read", "params": [String: Any]()])
        let result = try reply(id: 2)
        guard let snapshot = LimitSnapshot.fromClient(result, at: Date()) else {
            throw LimitClientError.noWindows
        }
        return snapshot
    }

    private static func reap(_ child: Process) {
        // Give the CLI a short grace period to release its own resources.
        for _ in 0..<20 where child.isRunning { usleep(10_000) }
        if child.isRunning {
            child.terminate()
            for _ in 0..<20 where child.isRunning { usleep(10_000) }
        }
        if child.isRunning { _ = Darwin.kill(child.processIdentifier, SIGKILL) }
        child.waitUntilExit()
    }
}
