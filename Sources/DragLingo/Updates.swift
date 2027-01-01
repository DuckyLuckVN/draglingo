import DragLingoCore
import SwiftUI

/// Looks for a new version once a day and tells the user once about each.
@MainActor
@Observable
final class Updates {
    enum Progress: Equatable {
        case none, installing(UpdateInstaller.Stage), failed(String)
    }

    typealias Install = (Version, _ onStage: @escaping @Sendable (UpdateInstaller.Stage) -> Void) async throws -> Void

    static let interval: TimeInterval = 24 * 60 * 60

    /// Off means GitHub is never asked, except by Check Now.
    var isOn: Bool { didSet { defaults.set(!isOn, forKey: "hidesUpdates") } }
    /// Installs new versions without asking, when nothing is open.
    var installsAutomatically: Bool { didSet { defaults.set(installsAutomatically, forKey: "installsUpdates") } }
    private(set) var progress = Progress.none
    var isInstalling: Bool { if case .installing = progress { true } else { false } }
    /// Only while downloading; after that it takes a moment and must not stop halfway.
    var canCancel: Bool { if case .installing(.downloading) = progress { true } else { false } }
    private(set) var latest: Version? { didSet { defaults.set(latest?.description, forKey: "latestVersion") } }
    let current: Version?

    /// The new version, if there is one.
    var available: Version? {
        guard let latest, let current, latest > current else { return nil }
        return latest
    }

    /// Whether this copy of the app can replace itself. Otherwise people download the new version.
    var canInstall: Bool { install != nil }

    /// Called once for each new version, and daily while it waits to be installed automatically.
    @ObservationIgnored var onFound: ((Version) -> Void)?
    /// Shows the message about the new version.
    @ObservationIgnored var show: (() -> Void)?
    @ObservationIgnored private let install: Install?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetch: () async throws -> Version
    @ObservationIgnored private var installing: Task<Void, Error>?
    @ObservationIgnored private var timer: Task<Void, Never>?

    init(defaults: UserDefaults = .standard,
         current: Version? = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(Version.init),
         fetch: @escaping () async throws -> Version = { try await Version.latest() },
         install: Install? = Updates.installAndReopen()) {
        self.defaults = defaults
        self.current = current
        self.fetch = fetch
        self.install = install
        installsAutomatically = defaults.bool(forKey: "installsUpdates")
        isOn = !defaults.bool(forKey: "hidesUpdates")
        latest = defaults.string(forKey: "latestVersion").flatMap(Version.init)
    }

    func start() {
        timer = Task { [weak self] in
            // Starting up and the first translation come first.
            try? await Task.sleep(for: .seconds(10))
            while !Task.isCancelled {
                await self?.checkIfDue()
                // Short steps, because a sleeping Mac stops the clock.
                try? await Task.sleep(for: .seconds(30 * 60))
            }
        }
    }

    func checkIfDue(now: Date = .now) async {
        let last = defaults.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        // A date in the future means the clock was changed.
        guard isOn, last > now || now.timeIntervalSince(last) >= Self.interval else { return }
        // Offline is not worth a message, and the next try is soon.
        guard let found = try? await fetch() else { return }
        defaults.set(now, forKey: "lastUpdateCheck")
        latest = found
        // It may have been turned off while waiting for the answer.
        guard isOn, let available, needsMessage(available) || (installsAutomatically && canInstall) else { return }
        onFound?(available)
    }

    func needsMessage(_ version: Version) -> Bool { defaults.string(forKey: "announcedVersion") != version.description }
    func messageWasShown(_ version: Version) { defaults.set(version.description, forKey: "announcedVersion") }

    /// Lets the user try again.
    func forgetFailure() { if !isInstalling { progress = .none } }

    /// Downloads, checks and replaces the app, which then reopens. Returns only when that failed.
    func installNow() async {
        guard let available, let install, !isInstalling else { return }
        progress = .installing(.downloading(0))
        let task = Task {
            try await install(available) { stage in
                // In order, unlike separate tasks.
                DispatchQueue.main.async { MainActor.assumeIsolated { if self.isInstalling { self.progress = .installing(stage) } } }
            }
        }
        installing = task
        do {
            try await task.value
        } catch is CancellationError {
            progress = .none
        } catch {
            progress = .failed(error.localizedDescription)
        }
    }

    func cancel() { if canCancel { installing?.cancel() } }

    /// Whether this is the first start after an update the user should hear about. Asks only once.
    func wasJustUpdated() -> Bool {
        guard let current else { return false }
        let last = defaults.string(forKey: "lastVersion").flatMap(Version.init)
        defaults.set(current.description, forKey: "lastVersion")
        // Before 0.15.2 only the version named in the update message was saved.
        let isNew = last.map { $0 < current } ?? (defaults.string(forKey: "announcedVersion") == current.description)
        return isNew && !installsAutomatically
    }

    nonisolated static func installAndReopen() -> Install? {
        guard let installer = UpdateInstaller.forThisApp() else { return nil }
        return { version, onStage in
            try await installer.install(version, onStage: onStage)
            onStage(.reopening)
            // Long enough to read why the app is about to disappear.
            try? await Task.sleep(for: .seconds(1))
            await MainActor.run {
                try? UpdateInstaller.reopenAfterQuitting(Bundle.main.bundleURL)
                NSApp.terminate(nil)
            }
        }
    }

    func checkNow() async throws { latest = try await fetch() }

    /// The menu names a new version only when the user wants to hear about them.
    var menuTitle: String {
        if isOn, let available { return "New Version \(available.description)…" }
        return "Check for Updates…"
    }

    func openDownloadPage() { NSWorkspace.shared.open(Version.downloadPage) }
}

/// The message about a new version.
struct UpdateView: View {
    @Bindable var updates: Updates
    let version: Version
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("DragLingo \(version.description) is available").font(.headline)
                    if let current = updates.current {
                        Text("You have \(current.description).").foregroundStyle(.secondary)
                    }
                }
            }
            switch updates.progress {
            case .none: EmptyView()
            case .installing(let stage): UpdateSteps(stage: stage)
            case .failed(let problem):
                Text("\(problem) You can download it yourself instead.").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if !updates.isInstalling {
                Toggle("Don’t tell me about new versions", isOn: Binding(get: { !updates.isOn }, set: { updates.isOn = !$0 }))
            }
            HStack {
                Spacer()
                if updates.isInstalling {
                    Button("Cancel") { updates.cancel() }.keyboardShortcut(.cancelAction).disabled(!updates.canCancel)
                } else {
                    Button("Later", action: close).keyboardShortcut(.cancelAction)
                }
                if updates.canInstall, updates.progress == .none {
                    Button("Update") { Task { await updates.installNow() } }.keyboardShortcut(.defaultAction)
                } else if !updates.isInstalling {
                    Button("Download") {
                        updates.openDownloadPage()
                        close()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 360)
        .fixedSize()
    }
}

/// What the update is doing now, and what comes next.
private struct UpdateSteps: View {
    let stage: UpdateInstaller.Stage

    private var current: Int {
        switch stage {
        case .downloading: 0
        case .checking: 1
        case .replacing: 2
        case .reopening: 3
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if case .downloading(let part) = stage {
                step(0, "Downloading… \(Int(part * 100))%")
                ProgressView(value: min(max(part, 0), 1)).tint(.brand).padding(.leading, 26)
            } else {
                step(0, "Downloaded")
            }
            step(1, current > 1 ? "Checked that it is genuine" : "Check that it is genuine")
            step(2, current > 2 ? "Installed" : "Install")
            step(3, "Reopen DragLingo")
            Text("Your settings and pins stay.").font(.callout).foregroundStyle(.secondary).padding(.top, 2)
        }
        .animation(.easeOut(duration: 0.2), value: current)
    }

    private func step(_ index: Int, _ title: String) -> some View {
        HStack(spacing: 8) {
            Group {
                if index < current {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if index == current {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "circle").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 18, height: 18)
            Text(title).monospacedDigit().fontWeight(index == current ? .semibold : .regular)
                .foregroundStyle(index > current ? .secondary : .primary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Shown once after the app reopens as a new version.
struct UpdatedView: View {
    let version: Version
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white, .green)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text("DragLingo is now \(version.description)").font(.headline)
                    Text("Your settings and pins are still here.").foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button("What’s New") {
                    NSWorkspace.shared.open(Version.downloadPage)
                    close()
                }
                Button("OK", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .fixedSize()
    }
}

final class UpdateWindow: DialogWindow {
    init(updatedTo version: Version) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "Updated"
        isReleasedWhenClosed = false
        level = .floating
        contentViewController = NSHostingController(rootView: UpdatedView(version: version) { [weak self] in self?.close() })
        center()
    }

    init(updates: Updates, version: Version) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "New Version"
        isReleasedWhenClosed = false
        level = .floating
        contentViewController = NSHostingController(rootView: UpdateView(updates: updates, version: version) { [weak self] in self?.close() })
        center()
    }
}

struct UpdateSection: View {
    @Bindable var updates: Updates
    @State private var isChecking = false
    @State private var result: String?

    var body: some View {
        Section {
            Toggle(isOn: $updates.isOn) {
                Text("Tell me about new versions")
                Text("Asks GitHub once a day")
            }
            if updates.canInstall {
                Toggle(isOn: $updates.installsAutomatically) {
                    Text("Install them automatically")
                    Text("Reopens DragLingo when nothing is open")
                }
                .disabled(!updates.isOn)
            }
            LabeledContent {
                if updates.available != nil {
                    Button(updates.canInstall ? "Update…" : "Download…") { updates.show?() }
                } else {
                    Button("Check Now", action: check).disabled(isChecking)
                }
            } label: {
                Text("Version \(updates.current?.description ?? "unknown")")
                if let available = updates.available {
                    Text("\(available.description) is available")
                } else if let result {
                    Text(result)
                }
            }
        }
    }

    private func check() {
        isChecking = true
        Task {
            do {
                try await updates.checkNow()
                result = "You have the latest version."
            } catch {
                result = error.localizedDescription
            }
            isChecking = false
        }
    }
}
