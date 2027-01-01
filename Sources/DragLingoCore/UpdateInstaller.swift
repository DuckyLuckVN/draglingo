import Foundation
import Security

/// Replaces this app with a newer release, but only with one signed by the same certificate.
public struct UpdateInstaller: Sendable {
    public enum Problem: LocalizedError, Equatable {
        case download, unreadable, notGenuine, wrongVersion, needsNewerSystem, notReplaced

        public var errorDescription: String? {
            switch self {
            case .download: "The new version could not be downloaded."
            case .unreadable: "The download is damaged."
            case .notGenuine: "The download is not a genuine DragLingo, so it was not installed."
            case .wrongVersion: "The download is not the expected version."
            case .needsNewerSystem: "The new version needs a newer macOS."
            case .notReplaced: "macOS did not allow DragLingo to be replaced."
            }
        }
    }

    public enum Stage: Equatable, Sendable {
        /// 0...1
        case downloading(Double)
        case checking, replacing, reopening
    }

    typealias Download = @Sendable (Version, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL

    let app: URL
    /// What the new app's signature must satisfy, in Apple's requirement language.
    let requirement: String
    /// Returns a downloaded disk image, which is deleted afterwards.
    let download: Download

    init(app: URL, requirement: String, download: @escaping Download = { try await Self.download($0, progress: $1) }) {
        self.app = app
        self.requirement = requirement
        self.download = download
    }

    /// nil when this copy can't be replaced: a test build, or one running from the disk image.
    public static func forThisApp() -> UpdateInstaller? {
        let app = Bundle.main.bundleURL
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"),
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path),
              FileManager.default.isWritableFile(atPath: app.path), let requirement = ownRequirement() else { return nil }
        return UpdateInstaller(app: app, requirement: requirement)
    }

    /// The identity macOS also uses to keep the Screen Recording permission.
    private static func ownRequirement() -> String? {
        var code: SecCode?, file: SecStaticCode?, requirement: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopyDesignatedRequirement(file, [], &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text = text as String?,
              // Without a certificate the identity is one exact build, which no update can match.
              text.contains("certificate") else { return nil }
        return text
    }

    /// Leaves the old app in place unless everything succeeds.
    public func install(_ version: Version, onStage: @escaping @Sendable (Stage) -> Void = { _ in }) async throws {
        onStage(.downloading(0))
        let image: URL
        do {
            image = try await download(version) { onStage(.downloading($0)) }
        } catch {
            try Task.checkCancellation()
            throw Problem.download
        }
        defer { try? FileManager.default.removeItem(at: image) }
        try Task.checkCancellation()
        onStage(.checking)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            // Waits for other programs, so it needs its own thread.
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result { try replace(with: image, version, onStage) }) }
        }
    }

    private func replace(with image: URL, _ version: Version, _ onStage: (Stage) -> Void) throws {
        let files = FileManager.default
        // On the same disk as the app, so the final step is all or nothing.
        guard let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        else { throw Problem.notReplaced }
        defer { try? files.removeItem(at: folder) }
        let volume = folder.appending(path: "volume"), new = folder.appending(path: "DragLingo.app")
        try? files.createDirectory(at: volume, withIntermediateDirectories: true)
        guard run("/usr/bin/hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", volume.path, image.path)
        else { throw Problem.unreadable }
        let isCopied = run("/usr/bin/ditto", volume.appending(path: "DragLingo.app").path, new.path)
        if !run("/usr/bin/hdiutil", "detach", "-quiet", volume.path) { _ = run("/usr/bin/hdiutil", "detach", "-quiet", "-force", volume.path) }
        guard isCopied else { throw Problem.unreadable }

        // Checks the copy that will be used, not the one on the disk image.
        guard isGenuine(new) else { throw Problem.notGenuine }
        let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
        guard (info?["CFBundleShortVersionString"] as? String).flatMap(Version.init) == version else { throw Problem.wrongVersion }
        if let needed = (info?["LSMinimumSystemVersion"] as? String).flatMap(Version.init) {
            let system = ProcessInfo.processInfo.operatingSystemVersion
            guard let current = Version("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"), current >= needed
            else { throw Problem.needsNewerSystem }
        }
        onStage(.replacing)
        do { _ = try files.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly) } catch { throw Problem.notReplaced }
    }

    func isGenuine(_ app: URL) -> Bool {
        var code: SecStaticCode?, rule: SecRequirement?
        let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecStaticCodeCheckValidity(code, strict, rule) == errSecSuccess
    }

    private func run(_ program: String, _ arguments: String...) -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Opens the app again once this one has quit.
    public static func reopenAfterQuitting(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open "$2""#, "sh",
                             String(ProcessInfo.processInfo.processIdentifier), app.path]
        try process.run()
    }

    static func download(_ version: Version, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let address = "https://github.com/DuckyLuckVN/draglingo/releases/download/v\(version)/DragLingo-\(version).dmg"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 600
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: address)!)
        request.setValue("DragLingo", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await session.download(for: request, delegate: DownloadProgress(progress))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem.download }
        // The temporary file may go away, and disk images are recognized by their name.
        let image = URL.temporaryDirectory.appending(path: "DragLingo-\(UUID().uuidString).dmg")
        try FileManager.default.moveItem(at: file, to: image)
        return image
    }
}

/// Follows a download, which the async call alone does not report.
private final class DownloadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let report: @Sendable (Double) -> Void
    /// Set once, before the download begins.
    private var observation: NSKeyValueObservation?

    init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [report] progress, _ in report(progress.fractionCompleted) }
    }
}
