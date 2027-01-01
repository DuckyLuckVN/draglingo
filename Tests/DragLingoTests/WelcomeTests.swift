import AppKit
import DragLingoCore
import SwiftUI
import Testing
@testable import DragLingo

@MainActor
struct WelcomeTests {
    private let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
    private func make(_ language: String = "en-US") -> Welcome { Welcome(defaults: defaults, systemLanguage: language) }

    @Test func opensForNewUsersAndGoesOnAfterReopening() {
        let welcome = make()
        #expect(welcome.shouldOpen(canRecordScreen: false))
        welcome.move(1)
        // macOS reopened the app, now with permission.
        let again = make()
        #expect(again.shouldOpen(canRecordScreen: true) && again.step == .permissions)
        again.finish()
        #expect(!make().shouldOpen(canRecordScreen: false))
    }

    @Test func staysAwayFromPeopleWhoAlreadyUseTheApp() {
        #expect(!make().shouldOpen(canRecordScreen: true))
        #expect(!make().shouldOpen(canRecordScreen: false))
    }

    @Test func closingEndsItAndOpeningAgainStartsOver() {
        _ = NSApplication.shared
        let welcome = make()
        welcome.step = .features
        let window = WelcomeWindow(welcome: welcome, settings: AppSettings(defaults: defaults, keys: { _ in .temporary() }))
        window.close()
        #expect(window.contentViewController == nil)
        #expect(!make().shouldOpen(canRecordScreen: false))
        welcome.begin()
        #expect(welcome.step == .how)
    }

    @Test func quittingKeepsTheGuideForNextTime() {
        _ = NSApplication.shared
        let welcome = make()
        welcome.step = .permissions
        let window = WelcomeWindow(welcome: welcome, settings: AppSettings(defaults: defaults, keys: { _ in .temporary() }))
        welcome.isQuitting = true
        window.close()
        #expect(make().shouldOpen(canRecordScreen: true) && make().step == .permissions)
    }

    @Test func speaksVietnameseOnAVietnameseMacAndRemembersTheChoice() {
        #expect(make().language == .english)
        let welcome = make("vi-VN")
        #expect(welcome.language == .vietnamese)
        welcome.language = .english
        #expect(make("vi-VN").language == .english)
    }

    @Test func onlyATranslationOnTheTryPageCounts() {
        let welcome = make()
        welcome.translated()
        #expect(!welcome.hasTranslated)
        welcome.step = .tryIt
        welcome.translated()
        #expect(welcome.hasTranslated)
    }

    @Test func demoLoopsAndHasStillsWithoutMotion() {
        #expect(Demo(seconds: 0).part == .press && Demo(seconds: Demo.length + 0.1).part == .press)
        #expect(Demo(seconds: 3).part == .drag && Demo(seconds: 6).translation == 1)
        #expect(Demo(seconds: 2.1, isStill: true).drag == 1 && Demo(seconds: 1, isStill: true).drag == 0)
    }

    /// The practice picture has to work, or a new user thinks the app is broken.
    @Test func practicePictureCanBeTranslated() async throws {
        let renderer = ImageRenderer(content: GameScene().frame(width: 540, height: 290))
        renderer.scale = 2
        let blocks = try await TextRecognizer.blocks(in: #require(renderer.cgImage))
        #expect(blocks.map(\.text).joined(separator: " ") == "The old bridge is broken. We must find another way.")
    }
}
