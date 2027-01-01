import Foundation
import Testing
@testable import DragLingoCore

/// Real app bundles, signatures and disk images, away from the installed app.
struct UpdateInstallerTests {
    private let folder = URL.temporaryDirectory.appending(path: "DragLingoTests-\(UUID().uuidString)")
    private var app: URL { folder.appending(path: "Applications/DragLingo.app") }
    /// Stands in for the release certificate, which tests don't have.
    private let requirement = #"identifier "test.draglingo""#

    @discardableResult
    private func run(_ program: String, _ arguments: String...) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func makeApp(at url: URL, version: String, identifier: String = "test.draglingo", system: String = "26.0") throws {
        let contents = url.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: contents.appending(path: "MacOS/DragLingo").path)
        try Data("original".utf8).write(to: contents.appending(path: "Resources/note.txt"))
        let info: NSDictionary = ["CFBundleExecutable": "DragLingo", "CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL",
                                  "CFBundleShortVersionString": version, "LSMinimumSystemVersion": system]
        try info.write(to: contents.appending(path: "Info.plist"))
        #expect(try run("/usr/bin/codesign", "--force", "--sign", "-", "--identifier", identifier, url.path) == 0)
    }

    /// Installs over version 1.0 and returns the version that is there afterwards.
    private func install(_ version: String = "2.0", prepare: (URL) throws -> Void) async throws -> (problem: UpdateInstaller.Problem?, installed: String?) {
        try makeApp(at: app, version: "1.0")
        let source = folder.appending(path: "source"), image = folder.appending(path: "new.dmg")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try prepare(source.appending(path: "DragLingo.app"))
        #expect(try run("/usr/bin/hdiutil", "create", "-quiet", "-fs", "HFS+", "-srcfolder", source.path, image.path) == 0)
        return try await install(version, from: image)
    }

    private func install(_ version: String = "2.0", from image: URL) async throws -> (problem: UpdateInstaller.Problem?, installed: String?) {
        var problem: UpdateInstaller.Problem?
        do {
            try await UpdateInstaller(app: app, requirement: requirement) { _ in image }.install(#require(Version(version)))
        } catch { problem = error as? UpdateInstaller.Problem }
        #expect(!FileManager.default.fileExists(atPath: image.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path) == ["DragLingo.app"])
        // Whatever happened, a working app is left.
        #expect(try run("/usr/bin/codesign", "--verify", "--strict", app.path) == 0)
        return (problem, NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String)
    }

    @Test func replacesTheApp() async throws {
        #expect(try await install { try makeApp(at: $0, version: "2.0") } == (nil, "2.0"))
    }

    @Test func refusesAnotherSigner() async throws {
        #expect(try await install { try makeApp(at: $0, version: "2.0", identifier: "test.fake") } == (.notGenuine, "1.0"))
    }

    @Test func refusesChangedFiles() async throws {
        let result = try await install {
            try makeApp(at: $0, version: "2.0")
            try Data("changed".utf8).write(to: $0.appending(path: "Contents/Resources/note.txt"))
        }
        #expect(result == (.notGenuine, "1.0"))
    }

    @Test func refusesAnotherVersionThanAnnounced() async throws {
        #expect(try await install { try makeApp(at: $0, version: "0.5") } == (.wrongVersion, "1.0"))
    }

    @Test func refusesWhatThisMacCannotRun() async throws {
        #expect(try await install { try makeApp(at: $0, version: "2.0", system: "99.0") } == (.needsNewerSystem, "1.0"))
    }

    @Test func damagedOrMissingDownloadChangesNothing() async throws {
        try makeApp(at: app, version: "1.0")
        let junk = folder.appending(path: "junk.dmg")
        try Data("not a disk image".utf8).write(to: junk)
        #expect(try await install(from: junk) == (.unreadable, "1.0"))
        await #expect(throws: UpdateInstaller.Problem.download) {
            try await UpdateInstaller(app: app, requirement: requirement) { _ in throw URLError(.notConnectedToInternet) }.install(#require(Version("2.0")))
        }
    }

    @Test func testBuildsAreNeverReplaced() {
        #expect(UpdateInstaller.forThisApp() == nil)
    }
}
