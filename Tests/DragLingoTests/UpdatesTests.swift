import DragLingoCore
import Foundation
import Testing
@testable import DragLingo

@MainActor
final class UpdatesTests {
    private let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
    private var newest: String? = "0.14.0"
    private var requests = 0
    private var announced: [String] = []

    private func makeUpdates(_ current: String = "0.13.0") -> Updates {
        let updates = Updates(defaults: defaults, current: Version(current)) { [self] in
            requests += 1
            guard let newest, let version = Version(newest) else { throw URLError(.notConnectedToInternet) }
            return version
        }
        updates.onFound = { [self] (version: Version) in announced.append(version.description) }
        return updates
    }

    @Test func tellsOnceAboutEachVersion() async {
        let updates = makeUpdates(), start = Date.now
        await updates.checkIfDue(now: start)
        await updates.checkIfDue(now: start + 3600)
        #expect(requests == 1)
        await updates.checkIfDue(now: start + Updates.interval)
        // Also after reopening the app, which still knows about the new version.
        let reopened = makeUpdates()
        #expect(reopened.available?.description == "0.14.0")
        await reopened.checkIfDue(now: start + Updates.interval * 2)
        #expect(requests == 3)
        #expect(announced == ["0.14.0"])
        newest = "0.15.0"
        await reopened.checkIfDue(now: start + Updates.interval * 3)
        #expect(announced == ["0.14.0", "0.15.0"])
    }

    @Test func staysQuietWhenUpToDate() async {
        for current in ["0.14.0", "0.20.0"] {
            let updates = makeUpdates(current)
            await updates.checkIfDue(now: .now + Updates.interval * 2)
            #expect(updates.available == nil)
        }
        #expect(announced.isEmpty)
    }

    @Test func offMeansNoRequestsButCheckNowWorks() async throws {
        makeUpdates().isOn = false
        let updates = makeUpdates()
        #expect(!updates.isOn)
        await updates.checkIfDue()
        #expect(requests == 0)
        try await updates.checkNow()
        #expect(updates.available?.description == "0.14.0")
        #expect(announced.isEmpty)
    }

    @Test func triesAgainSoonAfterAFailure() async {
        newest = nil
        let updates = makeUpdates()
        await updates.checkIfDue()
        newest = "0.14.0"
        await updates.checkIfDue()
        #expect(announced == ["0.14.0"])
    }

    @Test func wrongClockDoesNotStopChecks() async {
        let updates = makeUpdates()
        await updates.checkIfDue(now: .now + Updates.interval * 1000)
        await updates.checkIfDue()
        #expect(requests == 2)
    }
}
