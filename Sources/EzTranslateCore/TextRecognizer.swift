import CoreGraphics
import Vision

public enum TextRecognizer {
    /// Returns the paragraphs found in the image; empty when there is no text.
    public static func blocks(in image: CGImage) async throws -> [TextBlock] {
        try await Task.detached(priority: .userInitiated) {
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
        }.value
    }
}
