import EzTranslateCore
import SwiftUI

/// The translation as readable text. Sizes itself to its content.
struct CardView: View {
    static let width: CGFloat = 614
    private static let maxTextHeight: CGFloat = 320

    let model: ResultModel
    let onResize: (CGSize) -> Void
    @State private var textHeight: CGFloat = 0

    var body: some View {
        Group {
            if case .failed(let title, let detail, let settings) = model.phase {
                failure(title, detail, settings)
            } else {
                result
            }
        }
        .frame(width: Self.width)
        .glassEffect(.regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.8)), in: .rect(cornerRadius: 18))
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                DragGrip()
                LanguageBar(model: model)
                Spacer()
                if let notice = model.notice { NoticeButton(notice: notice, setUpGemini: model.needsGeminiKey ? model.setUpGemini : nil) }
                SideSwitch(model: model).padding(.trailing, 4)
                CopyTextButton(model: model)
                CopyImageButton(model: model)
                PinButton(model: model)
                IconButton("Show in place", symbol: "text.viewfinder") { model.mode = .lens }
                MinimizeButton(model: model)
                CloseButton(model: model)
            }
            .padding(.trailing, -8)

            if model.phase == .working {
                Text("Translating this text for you now").font(.title3).redacted(reason: .placeholder)
                    .accessibilityLabel("Translating")
            } else {
                ScrollView {
                    SelectableText(text: model.visibleText, font: .preferredFont(forTextStyle: .title3), lineSpacing: 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(textHeight, Self.maxTextHeight))
            }
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
        .background { DragArea() }
    }

    private func failure(_ title: String, _ detail: String, _ settings: SystemSettings?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: settings == nil ? "text.magnifyingglass" : "arrow.down.circle")
                .font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let settings {
                    Button("Open Settings") { settings.open() }.padding(.top, 6)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                CopyImageButton(model: model)
                CloseButton(model: model)
            }
            .padding(.top, -5)
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 16)
    }
}
