import CryptoKit
import Foundation

/// Runs a script the user chose. The format is described in Resources/Hooks/HOOK.md.
struct ScriptTranslator: Sendable {
    let script: URL
    /// Of the contents the user approved; anything else is not run.
    let fingerprint: String?
    var timeout: TimeInterval = 60

    static func fingerprint(of script: URL) -> String? {
        (try? Data(contentsOf: script)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
    }

    func translate(_ texts: [String], _ direction: Direction, context: [String]) async throws -> [String?] {
        guard let current = Self.fingerprint(of: script) else { throw problem("Your script could not be found.") }
        guard current == fingerprint else { throw ServiceError(.changed, .script) }
        let toVietnamese = direction == .englishToVietnamese
        let input = try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "from": toVietnamese ? "en" : "vi",
            "to": toVietnamese ? "vi" : "en",
            "translate": texts,
            "screen": context,
            "ai_prompt": Prompt.instructions(direction),
        ] as [String: Any])

        let run = ScriptRun(script, input: input, timeout: timeout)
        let result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Blocks until the script ends, so it needs its own thread.
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result { try run.start() }) }
            }
        } onCancel: {
            run.stop()
        }
        try Task.checkCancellation()
        return try Self.translations(from: result, count: texts.count)
    }

    static func translations(from result: ScriptRun.Output, count: Int) throws -> [String?] {
        struct Failure: Decodable { let error: String }
        let text = String(decoding: result.output, as: UTF8.self)
        if let failure = try? JSONDecoder().decode(Failure.self, from: result.output) { throw problem("Your script says: \(short(failure.error))") }
        guard result.status == 0 else {
            // Some programs print their errors to standard output.
            let lines = [String(decoding: result.errors, as: UTF8.self), text].compactMap { $0.split(whereSeparator: \.isNewline).last }
            throw problem("Your script stopped with error \(result.status)" + (lines.first.map { ": \(short(String($0)))" } ?? "."))
        }
        guard let translations = ChatTranslator.list(in: text) else {
            throw problem(#"Your script must print {"translations": ["…"]}"# + (text.isEmpty ? ", but it printed nothing." : ", but it printed: \(short(text))"))
        }
        guard translations.count == count else {
            throw problem("Your script returned \(translations.count) translation\(translations.count == 1 ? "" : "s") for \(count) text\(count == 1 ? "" : "s").")
        }
        return translations.map { $0.isEmpty ? nil : $0 }
    }

    private static func short(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > 160 ? text.prefix(160) + "…" : text
    }

    fileprivate static func problem(_ message: String) -> ServiceError { ServiceError(.message(message), .script) }
    private func problem(_ message: String) -> ServiceError { Self.problem(message) }
}

/// One run of a script. Everything it started is stopped with it.
final class ScriptRun: @unchecked Sendable {
    struct Output {
        let status: Int32
        let output: Data
        let errors: Data
    }

    private static let limit = 1_000_000
    private let process = Process()
    private let input: Data
    private let timeout: TimeInterval
    private let lock = NSLock()
    private var isStopped = false
    private var output = Data()
    private var errors = Data()

    init(_ script: URL, input: Data, timeout: TimeInterval) {
        self.input = input
        self.timeout = timeout
        process.executableURL = script
        process.currentDirectoryURL = script.deletingLastPathComponent()
        // Apps opened from Finder only get the system folders.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["LANG"] = environment["LANG"] ?? "en_US.UTF-8"
        process.environment = environment
    }

    func start() throws -> Output {
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        let ended = DispatchSemaphore(value: 0), closed = DispatchGroup()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        process.terminationHandler = { _ in ended.signal() }
        // A script that ignores its input must not take the app down with it.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        lock.lock()
        do {
            if isStopped { throw CancellationError() }
            try process.run()
            lock.unlock()
        } catch {
            lock.unlock()
            if error is CancellationError { throw error }
            throw ScriptTranslator.problem("Your script could not be started. Its first line must say what runs it, such as #!/bin/zsh")
        }
        read(stdout, into: \.output, closed)
        read(stderr, into: \.errors, closed)
        DispatchQueue.global(qos: .userInitiated).async { [input] in
            try? stdin.fileHandleForWriting.write(contentsOf: input)
            try? stdin.fileHandleForWriting.close()
        }

        guard ended.wait(timeout: .now() + timeout) == .success else {
            stop()
            throw ServiceError(.slow, .script)
        }
        // Something left running in the background may keep the output open.
        _ = closed.wait(timeout: .now() + 1)
        return lock.withLock { Output(status: process.terminationStatus, output: output, errors: errors) }
    }

    func stop() {
        lock.withLock {
            isStopped = true
            guard process.isRunning else { return }
            let id = process.processIdentifier
            // Its own group holds the programs it started.
            if getpgid(id) == id { kill(-id, SIGKILL) } else { kill(id, SIGKILL) }
        }
    }

    private func read(_ pipe: Pipe, into data: ReferenceWritableKeyPath<ScriptRun, Data>, _ closed: DispatchGroup) {
        closed.enter()
        pipe.fileHandleForReading.readabilityHandler = { [self] handle in
            let new = handle.availableData
            guard !new.isEmpty else {
                handle.readabilityHandler = nil
                closed.leave()
                return
            }
            let isTooMuch = lock.withLock {
                self[keyPath: data].append(new)
                return self[keyPath: data].count > Self.limit
            }
            if isTooMuch { stop() }
        }
    }
}
