import Foundation
import Testing
@testable import DragLingoCore

/// Real app bundles, signatures and disk images, away from the installed app.
@Suite(.serialized)
struct UpdateInstallerTests {
    private let folder = URL.temporaryDirectory.appending(path: "DragLingoTests-\(UUID().uuidString)")
    private var app: URL { folder.appending(path: "Applications/DragLingo.app") }
    /// Stands in for the release certificate, which tests don't have.
    private let requirement = #"identifier "test.draglingo""#

    @discardableResult
    private func run(_ program: String, _ arguments: String...) async throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // Waiting here would hold up every other test on a Mac with few cores.
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    private func makeApp(at url: URL, version: String, identifier: String = "test.draglingo", system: String = "26.0") async throws {
        let contents = url.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: contents.appending(path: "MacOS/DragLingo").path)
        try Data("original".utf8).write(to: contents.appending(path: "Resources/note.txt"))
        let info: NSDictionary = ["CFBundleExecutable": "DragLingo", "CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL",
                                  "CFBundleShortVersionString": version, "LSMinimumSystemVersion": system]
        try info.write(to: contents.appending(path: "Info.plist"))
        #expect(try await run("/usr/bin/codesign", "--force", "--sign", "-", "--identifier", identifier, url.path) == 0)
    }

    /// Installs over version 1.0 and returns the version that is there afterwards.
    private func install(_ version: String = "2.0", prepare: (URL) async throws -> Void) async throws -> (problem: UpdateInstaller.Problem?, installed: String?) {
        try await makeApp(at: app, version: "1.0")
        let source = folder.appending(path: "source"), image = folder.appending(path: "new.dmg")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try await prepare(source.appending(path: "DragLingo.app"))
        #expect(try await run("/usr/bin/hdiutil", "create", "-quiet", "-fs", "HFS+", "-srcfolder", source.path, image.path) == 0)
        return try await install(version, from: image)
    }

    private func install(_ version: String = "2.0", from image: URL) async throws -> (problem: UpdateInstaller.Problem?, installed: String?) {
        var problem: UpdateInstaller.Problem?
        do {
            try await UpdateInstaller(app: app, requirement: requirement) { _, _ in image }.install(#require(Version(version)))
        } catch { problem = error as? UpdateInstaller.Problem }
        #expect(!FileManager.default.fileExists(atPath: image.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path) == ["DragLingo.app"])
        // Whatever happened, a working app is left.
        #expect(try await run("/usr/bin/codesign", "--verify", "--strict", app.path) == 0)
        return (problem, NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String)
    }

    @Test func replacesTheApp() async throws {
        #expect(try await install { try await makeApp(at: $0, version: "2.0") } == (nil, "2.0"))
    }

    @Test func refusesAnotherSigner() async throws {
        #expect(try await install { try await makeApp(at: $0, version: "2.0", identifier: "test.fake") } == (.notGenuine, "1.0"))
    }

    @Test func refusesChangedFiles() async throws {
        let result = try await install {
            try await makeApp(at: $0, version: "2.0")
            try Data("changed".utf8).write(to: $0.appending(path: "Contents/Resources/note.txt"))
        }
        #expect(result == (.notGenuine, "1.0"))
    }

    @Test func refusesAnotherVersionThanAnnounced() async throws {
        #expect(try await install { try await makeApp(at: $0, version: "0.5") } == (.wrongVersion, "1.0"))
    }

    @Test func refusesWhatThisMacCannotRun() async throws {
        #expect(try await install { try await makeApp(at: $0, version: "2.0", system: "99.0") } == (.needsNewerSystem, "1.0"))
    }

    @Test func damagedOrMissingDownloadChangesNothing() async throws {
        try await makeApp(at: app, version: "1.0")
        let junk = folder.appending(path: "junk.dmg")
        try Data("not a disk image".utf8).write(to: junk)
        #expect(try await install(from: junk) == (.unreadable, "1.0"))
        await #expect(throws: UpdateInstaller.Problem.download) {
            try await UpdateInstaller(app: app, requirement: requirement) { _, _ in throw URLError(.notConnectedToInternet) }.install(#require(Version("2.0")))
        }
    }

    @Test func reportsEachStageInOrder() async throws {
        try await makeApp(at: app, version: "1.0")
        let source = folder.appending(path: "source"), image = folder.appending(path: "new.dmg")
        try await makeApp(at: source.appending(path: "DragLingo.app"), version: "2.0")
        #expect(try await run("/usr/bin/hdiutil", "create", "-quiet", "-fs", "HFS+", "-srcfolder", source.path, image.path) == 0)
        let (stages, report) = AsyncStream.makeStream(of: UpdateInstaller.Stage.self)
        try await UpdateInstaller(app: app, requirement: requirement) { _, progress in
            progress(0.5)
            return image
        }.install(#require(Version("2.0"))) { report.yield($0) }
        report.finish()
        var seen: [UpdateInstaller.Stage] = []
        for await stage in stages { seen.append(stage) }
        #expect(seen == [.downloading(0), .downloading(0.5), .checking, .replacing])
    }

    @Test func cancellingTheDownloadIsNotAProblem() async throws {
        try await makeApp(at: app, version: "1.0")
        let installer = UpdateInstaller(app: app, requirement: requirement) { _, _ in
            try await Task.sleep(for: .seconds(30))
            throw URLError(.timedOut)
        }
        let task = Task { try await installer.install(#require(Version("2.0"))) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func testBuildsAreNeverReplaced() {
        #expect(UpdateInstaller.forThisApp() == nil)
    }
}
