import CoreGraphics
import Vision

public enum TextRecognizer {
    /// Vision blocks its thread and needs Swift's shared threads to finish, so many
    /// reads at once on those threads would wait for each other forever.
    private static let queue = DispatchQueue(label: "io.github.duckyluckvn.draglingo.ocr", qos: .userInitiated)

    /// Returns the paragraphs found in the image; empty when there is no text.
    public static func blocks(in image: CGImage) async throws -> [TextBlock] {
        let found = try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try read(image) }) }
        }
        guard found.contains(where: { !$0.readings.isEmpty }) else { return TextLayout.blocks(from: found.map(\.line)) }
        // The Mac's spell checker belongs to the main thread.
        return TextLayout.blocks(from: await MainActor.run {
            found.map { line, readings in
                guard !readings.isEmpty else { return line }
                let text = PictureText.best(of: readings, first: line.text, knownWords: PictureText.knownWords)
                return TextLine(text: text, box: line.box, isOverPicture: true)
            }
        })
    }

    /// Reading again takes time, so only for the largest lines.
    private static let mostRereads = 8

    /// The lines, with further readings of those over a picture.
    private static func read(_ image: CGImage) throws -> [(line: TextLine, readings: [String])] {
        let found = PictureText.joined(try lines(in: image).map { line in
            guard PictureText.isOverPicture(line.box, in: image) else { return line }
            return TextLine(text: line.text, box: PictureText.trimmed(line.box, in: image), isOverPicture: true)
        })
        let pictures = found.indices.filter { found[$0].isOverPicture }.sorted { found[$0].box.height > found[$1].box.height }
        let largest = Set(pictures.prefix(mostRereads))
        return try found.indices.map { index in
            (found[index], largest.contains(index)
                ? try PictureText.readings(of: found[index].box, in: image) { try lines(in: $0).map(\.text).joined(separator: " ") } : [])
        }
    }

    private static func lines(in image: CGImage) throws -> [TextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Vision's own code for Vietnamese is "vi-VT", not "vi-VN".
        request.recognitionLanguages = ["vi-VT", "en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])

        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return TextLine(text: text, box: VNImageRectForNormalizedRect(observation.boundingBox, image.width, image.height))
        }
    }
}
