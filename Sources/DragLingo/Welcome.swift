import DragLingoCore
import SwiftUI

/// The guide for new users: which step it is on, and whether it still has to be shown.
@MainActor
@Observable
final class Welcome {
    enum Step: Int, CaseIterable {
        case how, permissions, tryIt, features
    }

    enum Language: String {
        case english, vietnamese
    }

    /// Saved, because macOS reopens the app after allowing Screen Recording.
    var step: Step { didSet { defaults.set(step.rawValue, forKey: "welcomeStep") } }
    var language: Language { didSet { defaults.set(language.rawValue, forKey: "welcomeLanguage") } }
    private(set) var hasTranslated = false
    /// macOS closes every window on quitting, which must not end the guide.
    @ObservationIgnored var isQuitting = false
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, systemLanguage: String? = Locale.preferredLanguages.first) {
        self.defaults = defaults
        step = Step(rawValue: defaults.integer(forKey: "welcomeStep")) ?? .how
        language = defaults.string(forKey: "welcomeLanguage").flatMap(Language.init)
            ?? (systemLanguage?.hasPrefix("vi") == true ? .vietnamese : .english)
    }

    /// Someone who already allowed Screen Recording has used the app before, unless the guide is why.
    func shouldOpen(canRecordScreen: Bool) -> Bool {
        if defaults.bool(forKey: "welcomeDone") { return false }
        if defaults.object(forKey: "welcomeStep") != nil { return true }
        if canRecordScreen { finish() }
        return !canRecordScreen
    }

    func begin() {
        hasTranslated = false
        step = .how
    }

    func finish() {
        defaults.set(true, forKey: "welcomeDone")
        defaults.removeObject(forKey: "welcomeStep")
    }

    func translated() { if step == .tryIt { hasTranslated = true } }

    func move(_ by: Int) { if let next = Step(rawValue: step.rawValue + by) { step = next } }

    func text(_ english: String, _ vietnamese: String) -> String { language == .english ? english : vietnamese }
}

final class WelcomeWindow: DialogWindow {
    private let welcome: Welcome

    init(welcome: Welcome, settings: AppSettings) {
        self.welcome = welcome
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "DragLingo"
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(rootView: WelcomeView(welcome: welcome, settings: settings) { [weak self] in self?.close() })
        center()
    }

    override func close() {
        if !welcome.isQuitting { welcome.finish() }
        super.close()
        // A hidden page would go on animating and checking permissions.
        contentViewController = nil
    }
}

struct WelcomeView: View {
    @Bindable var welcome: Welcome
    let settings: AppSettings
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                switch welcome.step {
                case .how: HowItWorks(welcome: welcome, shortcut: settings.shortcut.label)
                case .permissions: GetReady(welcome: welcome)
                case .tryIt: TryIt(welcome: welcome, shortcut: settings.shortcut.label)
                case .features: Features(welcome: welcome)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 32).padding(.top, 24)
            footer
        }
        .frame(width: 620, height: 490)
    }

    private var footer: some View {
        HStack {
            Picker("Language", selection: $welcome.language) {
                Text("English").tag(Welcome.Language.english)
                Text("Tiếng Việt").tag(Welcome.Language.vietnamese)
            }
            .labelsHidden().fixedSize()
            Spacer()
            if welcome.step != .features {
                Button(welcome.text("Skip", "Bỏ qua"), action: close).buttonStyle(.plain).foregroundStyle(.secondary).padding(.trailing, 8)
            }
            if welcome.step != .how { Button(welcome.text("Back", "Quay lại")) { welcome.move(-1) } }
            Button(welcome.step == .features ? welcome.text("Done", "Xong") : welcome.text("Next", "Tiếp")) {
                if welcome.step == .features { close() } else { welcome.move(1) }
            }
            .keyboardShortcut(.defaultAction)
        }
        .overlay {
            HStack(spacing: 7) {
                ForEach(Welcome.Step.allCases, id: \.self) { step in
                    Circle().fill(step == welcome.step ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(welcome.step.rawValue + 1) / \(Welcome.Step.allCases.count)")
        }
        .controlSize(.large)
        .padding(.horizontal, 24).padding(.vertical, 18)
    }
}

private struct PageTitle: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.title.weight(.bold))
            Text(detail).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 18)
    }
}

// MARK: - How it works

private struct HowItWorks: View {
    let welcome: Welcome
    let shortcut: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    var body: some View {
        PageTitle(title: welcome.text("Drag over text. See it translated.", "Kéo qua chữ. Thấy ngay bản dịch."),
                  detail: welcome.text("Works in any app, on any page, even in games.", "Dùng được trong mọi ứng dụng, trang web, cả trong game."))
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : nil)) { timeline in
            let demo = Demo(seconds: timeline.date.timeIntervalSince(start), isStill: reduceMotion)
            VStack(spacing: 18) {
                DemoScene(demo: demo, shortcut: shortcut)
                HStack(alignment: .top, spacing: 12) {
                    caption(1, welcome.text("Press \(shortcut)", "Nhấn \(shortcut)"), isCurrent: demo.part == .press)
                    caption(2, welcome.text("Drag over text", "Kéo qua chữ"), isCurrent: demo.part == .drag)
                    caption(3, welcome.text("Read it", "Đọc bản dịch"), isCurrent: demo.part == .read)
                }
            }
        }
    }

    private func caption(_ number: Int, _ text: String, isCurrent: Bool) -> some View {
        HStack(spacing: 8) {
            Text("\(number)").font(.callout.weight(.bold)).foregroundStyle(isCurrent ? .black : .secondary)
                .frame(width: 24, height: 24)
                .background(isCurrent ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.quaternary), in: .circle)
            Text(text).font(.headline).foregroundStyle(isCurrent ? .primary : .secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Where the demo is at a moment of its loop.
struct Demo {
    enum Part { case press, drag, read }
    static let length = 7.5

    let part: Part
    /// How far the drag has come, 0...1.
    let drag: Double
    /// How visible the translation is, 0...1.
    let translation: Double

    init(seconds: Double, isStill: Bool = false) {
        let time = max(0, seconds).truncatingRemainder(dividingBy: Self.length)
        part = time < 1.8 ? .press : time < 4 ? .drag : .read
        // Without motion each part is one still picture.
        drag = isStill ? (part == .press ? 0 : 1) : Self.smooth((time - 2) / 1.6)
        translation = isStill ? (part == .read ? 1 : 0) : Self.smooth((time - 4) / 0.3)
    }

    private static func smooth(_ value: Double) -> Double {
        let value = min(max(value, 0), 1)
        return value * value * (3 - 2 * value)
    }
}

private struct DemoScene: View {
    private static let size = CGSize(width: 500, height: 270)
    private static let target = CGRect(x: 70, y: 52, width: 360, height: 150)
    let demo: Demo
    let shortcut: String

    var body: some View {
        let area = CGRect(origin: Self.target.origin, size: CGSize(width: Self.target.width * demo.drag, height: Self.target.height * demo.drag))
        ZStack(alignment: .topLeading) {
            sign(isTranslated: false)
            sign(isTranslated: true).mask(alignment: .topLeading) {
                Rectangle().frame(width: Self.target.width, height: Self.target.height).offset(x: Self.target.minX, y: Self.target.minY)
            }
            .opacity(demo.translation)
            // The same dimming, frame and corners as the real drag screen.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: Self.size))
                path.addRect(area)
            }
            .fill(.black.opacity(0.4), style: FillStyle(eoFill: true))
            .opacity(demo.part == .drag ? 1 : 0)
            if demo.part == .drag || demo.translation > 0 {
                Rectangle().strokeBorder(Color.brand, lineWidth: 2).frame(width: area.width, height: area.height).offset(x: area.minX, y: area.minY)
            }
            if demo.part == .press {
                Text(shortcut).font(.system(size: 34, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    .padding(.horizontal, 24).padding(.vertical, 14)
                    .darkSurface()
                    .frame(width: Self.size.width, height: Self.size.height)
            }
            if demo.part == .drag {
                Image(nsImage: NSCursor.crosshair.image).offset(x: area.maxX - 12, y: area.maxY - 12)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)) }
        .accessibilityHidden(true)
    }

    private func sign(isTranslated: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isTranslated ? "Giờ mở cửa" : "Opening hours").font(.system(size: 30, weight: .bold))
            Text(isTranslated ? "Thứ Hai đến thứ Sáu, 9 giờ đến 17 giờ" : "Monday to Friday, 9 am to 5 pm")
            Text(isTranslated ? "Trẻ em vào cửa miễn phí" : "Children enter for free")
        }
        .font(.system(size: 18))
        .foregroundStyle(Color(red: 0.16, green: 0.14, blue: 0.24))
        .padding(.leading, 90).padding(.top, 68)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color(red: 0.99, green: 0.93, blue: 0.80))
    }
}

// MARK: - Get ready

private struct GetReady: View {
    let welcome: Welcome
    @State private var canRecordScreen = CGPreflightScreenCaptureAccess()
    @State private var hasLanguages = false
    @State private var hasAsked = false

    var body: some View {
        PageTitle(title: welcome.text("Two things to set up", "Hai bước chuẩn bị"),
                  detail: welcome.text("You only do this once.", "Bạn chỉ cần làm một lần."))
        VStack(spacing: 14) {
            row("rectangle.dashed.badge.record", welcome.text("Screen Recording", "Ghi màn hình"),
                welcome.text("Lets DragLingo read the text you drag over. Pictures of your screen never leave this Mac.",
                             "Để DragLingo đọc phần chữ bạn chọn. Ảnh màn hình không bao giờ rời khỏi máy Mac này."), ok: canRecordScreen) {
                Button(welcome.text("Allow…", "Cho phép…")) {
                    // macOS asks only the first time; after that only System Settings helps.
                    if hasAsked || CGRequestScreenCaptureAccess() { SystemSettings.screenRecording.open() }
                    hasAsked = true
                }
            }
            if !canRecordScreen {
                HStack {
                    Text(welcome.text("Turned it on already? DragLingo must reopen to notice.", "Đã bật rồi? Cần mở lại DragLingo để nhận quyền."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(welcome.text("Reopen", "Mở lại")) {
                        try? UpdateInstaller.reopenAfterQuitting(Bundle.main.bundleURL)
                        NSApp.terminate(nil)
                    }
                }
                .padding(.horizontal, 16)
            }
            row("character.bubble", welcome.text("English and Vietnamese", "Tiếng Anh và tiếng Việt"),
                welcome.text("Free and works offline. Under Translation Languages, download both.",
                             "Miễn phí, dùng không cần mạng. Trong mục Ngôn ngữ dịch, hãy tải cả hai."), ok: hasLanguages) {
                Button(welcome.text("Install…", "Cài đặt…")) { SystemSettings.languages.open() }
            }
        }
        .task {
            while !Task.isCancelled {
                canRecordScreen = CGPreflightScreenCaptureAccess()
                hasLanguages = await AppleTranslator.isReady()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String, ok: Bool, @ViewBuilder fix: () -> some View) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(Color.brand).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if ok {
                Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green)
                    .accessibilityLabel(welcome.text("Ready", "Sẵn sàng"))
            } else {
                fix().controlSize(.large)
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }
}

// MARK: - Try it

private struct TryIt: View {
    let welcome: Welcome
    let shortcut: String

    var body: some View {
        PageTitle(title: welcome.text("Try it here", "Thử ngay tại đây"),
                  detail: welcome.text("Press \(shortcut), then drag over the words in the picture.", "Nhấn \(shortcut), rồi kéo qua dòng chữ trong hình."))
        GameScene().frame(width: 540, height: 290).clipShape(.rect(cornerRadius: 12))
        Group {
            if welcome.hasTranslated {
                Label(welcome.text("It works! Press Esc to close the translation.", "Thành công! Nhấn Esc để đóng bản dịch."), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Text(welcome.text("Nothing happens? Go back and check the two steps.", "Không thấy gì? Quay lại kiểm tra hai bước chuẩn bị."))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.headline.weight(.medium))
        .padding(.top, 16)
    }
}

/// A small night scene with a line of speech, to practice on.
struct GameScene: View {
    var body: some View {
        ZStack {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(red: 0.10, green: 0.09, blue: 0.28), Color(red: 0.44, green: 0.25, blue: 0.50), Color(red: 0.93, green: 0.55, blue: 0.42)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.8)))
                context.fill(Path(ellipseIn: CGRect(x: size.width * 0.76, y: size.height * 0.1, width: 46, height: 46)), with: .color(Color(red: 1, green: 0.95, blue: 0.8)))
                for index in 0..<26 {
                    let x = CGFloat((index * 73) % 100) / 100 * size.width, y = CGFloat((index * 37) % 45) / 100 * size.height
                    context.fill(Path(CGRect(x: x, y: y, width: 2, height: 2)), with: .color(.white.opacity(0.7)))
                }
                for (height, wave, color) in [(0.62, 24.0, Color(red: 0.25, green: 0.17, blue: 0.38)), (0.76, 14.0, Color(red: 0.12, green: 0.10, blue: 0.24))] {
                    var hill = Path()
                    hill.move(to: CGPoint(x: 0, y: size.height))
                    for x in stride(from: 0, through: size.width, by: 6) {
                        hill.addLine(to: CGPoint(x: x, y: size.height * height + sin(x / 62 + height * 9) * wave))
                    }
                    hill.addLine(to: CGPoint(x: size.width, y: size.height))
                    context.fill(hill, with: .color(color))
                }
            }
            VStack(spacing: 10) {
                Text("The old bridge is broken.")
                Text("We must find another way.")
            }
            .font(.system(size: 26, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 1, y: 2)
        }
    }
}

// MARK: - Features

private struct Features: View {
    let welcome: Welcome
    @State private var launchesAtLogin = LoginItem.isOn

    var body: some View {
        PageTitle(title: welcome.text("What else it can do", "Những việc khác có thể làm"),
                  detail: welcome.text("The buttons are next to every translation.", "Các nút nằm ngay cạnh mỗi bản dịch."))
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 12), count: 3), spacing: 12) {
            tile("pin.fill", "P", welcome.text("Pin it", "Ghim lại"), welcome.text("Stays until you remove it", "Giữ nguyên đến khi bạn xóa"))
            tile("minus.square", "M", welcome.text("Minimize", "Thu nhỏ"), welcome.text("Find it in the pinned list", "Tìm lại trong danh sách ghim"))
            tile("arrow.left.arrow.right", "Space", welcome.text("Compare", "So sánh"), welcome.text("Original or translation", "Bản gốc hoặc bản dịch"))
            tile("doc.on.doc", "⌘C", welcome.text("Copy text", "Sao chép chữ"), welcome.text("All of it, or what you select", "Tất cả hoặc phần bạn chọn"))
            tile("photo", "⇧⌘C", welcome.text("Copy picture", "Sao chép ảnh"), welcome.text("To paste in a chat", "Để dán vào tin nhắn"))
            tile("sparkles", nil, welcome.text("Your translator", "Chọn bộ dịch"), welcome.text("Gemini, OpenAI and more, in Settings", "Gemini, OpenAI… trong Settings"))
        }
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                menuBarIcon
                Text(welcome.text("Settings and this guide are behind this icon in the menu bar.", "Cài đặt và hướng dẫn này nằm ở biểu tượng này trên thanh menu."))
                Spacer()
            }
            Toggle(isOn: Binding(get: { launchesAtLogin }, set: { isOn in
                try? LoginItem.set(isOn)
                launchesAtLogin = LoginItem.isOn
            })) {
                Text(welcome.text("Open DragLingo when I log in", "Mở DragLingo khi đăng nhập")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
        }
        .padding(.top, 18)
    }

    private var menuBarIcon: some View {
        Group {
            if let icon = NSImage(named: "MenuBarIcon") { Image(nsImage: icon).renderingMode(.template) } else { Image(systemName: "translate") }
        }
        .frame(width: 34, height: 24)
        .background(.quaternary, in: .rect(cornerRadius: 6))
    }

    private func tile(_ symbol: String, _ key: String?, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Color.brand)
                Spacer()
                if let key {
                    Text(key).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.quaternary, in: .rect(cornerRadius: 5))
                }
            }
            .frame(height: 26)
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
