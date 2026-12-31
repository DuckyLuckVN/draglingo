import EzTranslateCore
import SwiftUI

struct LanguageBar: View {
    let model: ResultModel

    var body: some View {
        HStack(spacing: 4) {
            Text(model.direction.sourceName).foregroundStyle(.secondary)
            IconButton("Swap languages", symbol: "arrow.left.arrow.right") { model.swap() }
                .disabled(model.phase != .translated)
            Text(model.direction.targetName)
        }
        .font(.callout.weight(.medium))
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

struct CloseButton: View {
    var body: some View {
        IconButton("Close", symbol: "xmark") { NSApp.keyWindow?.close() }
    }
}
