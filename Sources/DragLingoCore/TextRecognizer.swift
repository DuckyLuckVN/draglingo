import CoreGraphics
import Vision

public enum TextRecognizer {
    /// Vision blocks its thread and needs Swift's shared threads to finish, so many
    /// reads at once on those threads would wait for each other forever.
    private static let queue = DispatchQueue(label: "io.github.duckyluckvn.draglingo.ocr", qos: .userInitiated)

    /// Returns the paragraphs found in the image; empty when there is no text.
    public static func blocks(in image: CGImage) async throws -> [TextBlock] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try read(image) }) }
        }
    }

    private static func read(_ image: CGImage) throws -> [TextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Vision's own code for Vietnamese is "vi-VT", not "vi-VN".
        request.recognitionLanguages = ["vi-VT", "en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])

        let lines = (request.results ?? []).compactMap { observation -> TextLine? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let box = VNImageRectForNormalizedRect(observation.boundingBox, image.width, image.height)
            return TextLine(text: text, box: box)
        }
        return TextLayout.blocks(from: lines)
    }
}
