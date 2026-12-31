import Observation

/// Every open result: any number of pinned ones, and at most one that isn't.
@MainActor
@Observable
final class ResultPanels {
    private(set) var panels: [ResultPanel] = []

    /// Newest first.
    var pinned: [ResultPanel] { panels.filter(\.isPinned).reversed() }
    var hasPinned: Bool { panels.contains(where: \.isPinned) }

    @discardableResult
    func show(_ model: ResultModel) -> ResultPanel {
        closeUnpinned()
        let panel = ResultPanel(model: model)
        panel.onClose = { [weak self, weak panel] in self?.panels.removeAll { $0 === panel } }
        panels.append(panel)
        panel.show()
        return panel
    }

    func closeUnpinned() { panels.filter { !$0.isPinned }.forEach { $0.close() } }
    func closePinned() { pinned.forEach { $0.close() } }
}
