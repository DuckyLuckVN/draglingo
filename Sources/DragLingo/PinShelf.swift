import DragLingoCore
import SwiftUI

/// The pinned results offered on the drag screen, and which one the pointer is over.
@MainActor
@Observable
final class PinShelf {
    static let width: CGFloat = 640

    let results: ResultPanels
    fileprivate(set) var hovered: ResultPanel?
    /// Both in the shelf's own space, top-left origin.
    fileprivate(set) var listFrame = CGRect.zero
    fileprivate(set) var rowFrames: [ObjectIdentifier: CGRect] = [:]
    @ObservationIgnored let open: (ResultPanel) -> Void

    init(results: ResultPanels, open: @escaping (ResultPanel) -> Void) {
        self.results = results
        self.open = open
    }

    func covers(_ point: CGPoint) -> Bool { results.hasPinned && listFrame.contains(point) }

    /// Tracked here because SwiftUI's own hover needs the app to be active.
    func point(at point: CGPoint?) {
        let target = point.flatMap { point in
            covers(point) ? results.pinned.first { rowFrames[ObjectIdentifier($0)]?.contains(point) == true } : nil
        }
        if hovered !== target { hovered = target }
    }
}

struct PinShelfView: View {
    private static let rowHeight: CGFloat = 40
    private static let space = "shelf"
    let shelf: PinShelf
    @State private var isRemovingAll = false

    var body: some View {
        GeometryReader { screen in
            ZStack(alignment: .topLeading) {
                if shelf.results.hasPinned {
                    list(maxHeight: screen.size.height * 0.6)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { shelf.listFrame = $0 }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
                if let panel = shelf.hovered, panel.isPinned, let row = shelf.rowFrames[ObjectIdentifier(panel)] {
                    preview(panel.model, beside: row, in: screen.size)
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .environment(\.colorScheme, .dark)
    }

    private func list(maxHeight: CGFloat) -> some View {
        let pinned = shelf.results.pinned
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Pinned (\(pinned.count))", systemImage: "pin.fill").font(.headline)
                Spacer()
                // Removed pins can't be brought back, so it takes a second click.
                Button(isRemovingAll ? "Remove all \(pinned.count)?" : "Remove All") {
                    if isRemovingAll { shelf.results.closePinned() }
                    isRemovingAll.toggle()
                }
                .buttonStyle(.plain).font(.callout).foregroundStyle(isRemovingAll ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            }
            .padding(.horizontal, 10).padding(.top, 4)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(pinned, id: \.self) { panel in
                        row(panel)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: {
                                shelf.rowFrames[ObjectIdentifier(panel)] = $0
                            }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(CGFloat(pinned.count) * (Self.rowHeight + 2) - 2, maxHeight))
        }
        .padding(8)
        .frame(width: 260)
        .darkSurface()
    }

    private func row(_ panel: ResultPanel) -> some View {
        HStack(spacing: 4) {
            Button { shelf.open(panel) } label: {
                HStack(spacing: 8) {
                    Image(systemName: panel.model.isMinimized ? "minus.square" : "macwindow")
                        .foregroundStyle(panel.model.isMinimized ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.brand))
                    Text(panel.model.title).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(panel.model.title), \(panel.model.isMinimized ? "minimized" : "open")")
            IconButton("Remove", symbol: "xmark") { panel.close() }
                .opacity(shelf.hovered === panel ? 1 : 0.4)
        }
        .padding(.leading, 10).padding(.trailing, 4)
        .frame(height: Self.rowHeight)
        .background(.white.opacity(shelf.hovered === panel ? 0.14 : 0), in: .rect(cornerRadius: 8))
    }

    private func preview(_ model: ResultModel, beside row: CGRect, in screen: CGSize) -> some View {
        let full = model.capture.frame.size
        let scale = min(320 / full.width, 240 / full.height, 1)
        let size = CGSize(width: full.width * scale, height: full.height * scale)
        let padding: CGFloat = 8
        return LensPicture(model: model, isPreview: true)
            .frame(width: full.width, height: full.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipShape(.rect(cornerRadius: 6))
            .padding(padding)
            .darkSurface()
            .offset(x: shelf.listFrame.minX - 10 - size.width - padding * 2,
                    y: max(0, min(row.midY - size.height / 2 - padding, screen.height - size.height - padding * 2)))
            .allowsHitTesting(false)
    }
}

extension View {
    /// The look of everything on the drag screen, readable over any page.
    func darkSurface() -> some View {
        background(Color(white: 0.1).opacity(0.94), in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.2)) }
    }
}
