import DragLingoCore
import SwiftUI

/// Shows that the bar can be dragged; the area behind it does the work.
struct DragGrip: View {
    var body: some View {
        Image(systemName: "circle.grid.2x2.fill").font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.trailing, 6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct LanguageBar: View {
    let model: ResultModel

    var body: some View {
        VStack(alignment: .leading, spacing: -5) {
            HStack(spacing: 4) {
                Text(model.direction.sourceName).foregroundStyle(.secondary)
                IconButton("Swap languages", symbol: "arrow.left.arrow.right") { model.swap() }
                    .disabled(model.phase != .translated)
                Text(model.direction.targetName)
            }
            .font(.callout.weight(.medium))
            if let translator = model.translator {
                Text(model.phase == .working ? "Translating with \(translator)…" : "by \(translator)")
                    .font(.caption).foregroundStyle(.secondary)
                    .allowsHitTesting(false)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

struct SideSwitch: View {
    @Bindable var model: ResultModel

    var body: some View {
        Picker("Show", selection: $model.showsOriginal) {
            Text("Original").tag(true)
            Text("Translated").tag(false)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .disabled(model.phase != .translated)
        .help("Switch between original and translated (Space)")
    }
}

struct IconButton: View {
    private let title: String
    private let symbol: String
    private let action: () -> Void
    @State private var isHovered = false

    init(_ title: String, symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: 30)
                .background(.primary.opacity(isHovered ? 0.1 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Explains why another translator was used.
struct NoticeButton: View {
    let notice: String
    /// Set when a new key would fix it.
    let setUp: (() -> Void)?
    @State private var isShown = false

    var body: some View {
        IconButton("About this translation", symbol: "exclamationmark.triangle.fill") { isShown.toggle() }
            .foregroundStyle(.orange)
            .popover(isPresented: $isShown) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(notice)
                    if let setUp { Button("Set Up Again…", action: setUp) }
                }
                .frame(width: 240, alignment: .leading)
                .padding(12)
            }
    }
}

struct CopyTextButton: View {
    let model: ResultModel

    var body: some View {
        IconButton("Copy text (⌘C)", symbol: model.copied == .text ? "checkmark" : "doc.on.doc") { model.copy() }
            .disabled(model.phase != .translated)
    }
}

struct CopyImageButton: View {
    let model: ResultModel

    var body: some View {
        IconButton("Copy image (⇧⌘C)", symbol: model.copied == .image ? "checkmark" : "photo") { model.copyImage() }
    }
}

struct PinButton: View {
    let model: ResultModel

    var body: some View {
        IconButton(model.isPinned ? "Unpin (P)" : "Keep on screen (P)", symbol: model.isPinned ? "pin.fill" : "pin") { model.togglePin() }
            .foregroundStyle(model.isPinned ? Color.brand : .primary)
    }
}

struct MinimizeButton: View {
    let model: ResultModel

    var body: some View {
        IconButton("Minimize to the pinned list (M)", symbol: "minus") { model.onMinimize?() }
    }
}

extension Color {
    static let brand = Color(red: 0.13, green: 0.80, blue: 0.77)
}

struct CloseButton: View {
    let model: ResultModel

    var body: some View {
        IconButton(model.isPinned ? "Remove this pin" : "Close", symbol: "xmark") { model.onClose?() }
    }
}
