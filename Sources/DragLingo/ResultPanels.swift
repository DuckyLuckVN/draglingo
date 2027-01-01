import AppKit
import Observation

/// Every open result: any number of pinned ones, and at most one that isn't.
@MainActor
@Observable
final class ResultPanels {
    private(set) var panels: [ResultPanel] = []

    /// Called each time a result has its translation.
    @ObservationIgnored var onTranslated: (() -> Void)?
    /// nil keeps pins only until the app quits.
    @ObservationIgnored private var store: PinStore?
    @ObservationIgnored private var saving: [UUID: Task<Void, Never>] = [:]

    init(store: PinStore? = nil) { self.store = store }

    /// Newest first.
    var pinned: [ResultPanel] { panels.filter(\.isPinned).reversed() }
    var hasPinned: Bool { panels.contains(where: \.isPinned) }

    @discardableResult
    func show(_ model: ResultModel) -> ResultPanel {
        closeUnpinned()
        let panel = add(ResultPanel(model: model))
        panel.show()
        return panel
    }

    /// Brings back the pins of the last time, without taking the keyboard.
    func restore(settings: AppSettings, prepare: (ResultModel) -> Void = { _ in }) {
        for (pin, picture) in store?.load() ?? [] {
            let model = ResultModel(pin, picture: picture, settings: settings)
            prepare(model)
            let panel = add(ResultPanel(model: model, id: pin.id, date: pin.date, moved: pin.moved))
            panel.showAgain()
        }
    }

    private func add(_ panel: ResultPanel) -> ResultPanel {
        panel.onClose = { [weak self, weak panel] in
            guard let self, let panel else { return }
            panels.removeAll { $0 === panel }
            forget(panel)
        }
        panel.onChange = { [weak self, weak panel] in
            if let panel { self?.changed(panel) }
        }
        panel.model.onTranslated = { [weak self] in self?.onTranslated?() }
        panels.append(panel)
        return panel
    }

    private func changed(_ panel: ResultPanel) {
        guard panel.isPinned else { return forget(panel) }
        saving[panel.id]?.cancel()
        // Dragging changes the place many times a second.
        saving[panel.id] = Task { [weak self, weak panel] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled, let panel { self?.save(panel) }
        }
    }

    private func save(_ panel: ResultPanel) {
        saving[panel.id] = nil
        if let store, let pin = panel.saved { store.save(pin, picture: panel.model.capture.image) }
    }

    private func forget(_ panel: ResultPanel) {
        saving.removeValue(forKey: panel.id)?.cancel()
        store?.remove(panel.id)
    }

    /// Before quitting: writes what is still waiting.
    func finishSaving() {
        for panel in panels where saving[panel.id] != nil {
            saving[panel.id]?.cancel()
            save(panel)
        }
        store?.finish()
    }

    /// macOS closes every window on quitting, which must not remove the pins.
    func quit() {
        finishSaving()
        store = nil
    }

    func closeUnpinned() { panels.filter { !$0.isPinned }.forEach { $0.close() } }
    func closePinned() { pinned.forEach { $0.close() } }
}
