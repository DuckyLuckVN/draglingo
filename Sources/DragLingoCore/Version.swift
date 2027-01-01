import Foundation

/// A release number such as 0.13.0.
public struct Version: Comparable, Sendable, CustomStringConvertible {
    private let parts: [Int]

    /// Accepts "0.13.0" and "v0.13.0"; nil for anything else.
    public init?(_ text: String) {
        let numbers = (text.hasPrefix("v") ? text.dropFirst() : text[...]).split(separator: ".", omittingEmptySubsequences: false)
        let parts = numbers.compactMap { $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard (1...4).contains(parts.count), parts.count == numbers.count else { return nil }
        self.parts = parts
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (a: Version, b: Version) -> Bool { a.padded.lexicographicallyPrecedes(b.padded) }
    public static func == (a: Version, b: Version) -> Bool { a.padded == b.padded }
    private var padded: [Int] { parts + Array(repeating: 0, count: 4 - parts.count) }

    public static let downloadPage = URL(string: "https://github.com/DuckyLuckVN/draglingo/releases/latest")!

    public struct Unavailable: LocalizedError {
        public var errorDescription: String? { "Could not check for a new version." }
    }

    /// The newest release on GitHub. Sends nothing about the user or this Mac.
    public static func latest() async throws -> Version { try await latest(send: Network.send) }

    static func latest(send: Send) async throws -> Version {
        struct Release: Decodable { let tag_name: String }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/DuckyLuckVN/draglingo/releases/latest")!, timeoutInterval: 15)
        // GitHub requires a name, and the default one would include system details.
        request.setValue("DragLingo", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await send(request), (response as? HTTPURLResponse)?.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data), let version = Version(release.tag_name)
        else { throw Unavailable() }
        return version
    }
}
