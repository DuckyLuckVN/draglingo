import AppKit
import DragLingoCore
import ImageIO
import UniformTypeIdentifiers

/// Everything needed to show a pinned result again without reading or translating it a second time.
struct SavedPin: Codable {
    var id: UUID
    var date: Date
    var frame: CGRect
    var visibleFrame: CGRect
    var toolbarPosition: ToolbarPosition
    var result: ResultModel.Result
    var mode: ResultModel.Mode
    var showsOriginal: Bool
    var isMinimized: Bool
    /// How far the user has dragged it.
    var moved: CGVector
}

/// Pinned results as private files, kept until the user removes them.
final class PinStore: Sendable {
    static let standard = PinStore(folder: .applicationSupportDirectory.appending(path: "DragLingo/Pins"))

    private let folder: URL
    /// In order, so a removed pin is never written again by an earlier save.
    private let queue = DispatchQueue(label: "pins", qos: .utility)

    init(folder: URL) { self.folder = folder }

    func save(_ pin: SavedPin, picture: CGImage) {
        queue.async { [self] in
            let files = FileManager.default
            try? files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            // The picture never changes, and comes first: a pin without its picture is useless.
            let image = url(pin.id, "png")
            if !files.fileExists(atPath: image.path) { guard let data = Self.png(picture), write(data, to: image) else { return } }
            if let data = try? JSONEncoder().encode(pin) { write(data, to: url(pin.id, "json")) }
        }
    }

    func remove(_ id: UUID) {
        queue.async { [self] in
            for type in ["json", "png"] { try? FileManager.default.removeItem(at: url(id, type)) }
        }
    }

    /// Oldest first. Leaves files it can't read alone, since a newer version may have written them.
    func load() -> [(pin: SavedPin, picture: CGImage)] {
        queue.sync {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension == "json" }.compactMap { file in
                guard let data = try? Data(contentsOf: file), let pin = try? JSONDecoder().decode(SavedPin.self, from: data),
                      let source = CGImageSourceCreateWithURL(url(pin.id, "png") as CFURL, nil),
                      let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
                return (pin, picture)
            }.sorted { $0.0.date < $1.0.date }
        }
    }

    /// Waits until everything is on disk.
    func finish() { queue.sync {} }

    private func url(_ id: UUID, _ type: String) -> URL { folder.appending(path: "\(id.uuidString).\(type)") }

    /// Private from the first byte, and never half written.
    @discardableResult
    private func write(_ data: Data, to url: URL) -> Bool {
        let draft = folder.appending(path: ".draft")
        try? FileManager.default.removeItem(at: draft)
        return FileManager.default.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600])
            && rename(draft.path, url.path) == 0
    }

    private static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, nil)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}
