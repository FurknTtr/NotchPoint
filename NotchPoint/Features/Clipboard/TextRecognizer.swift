//
//  TextRecognizer.swift
//  NotchPoint
//

import Foundation
import Vision

/// Görseldeki yazıyı çıkarır (Vision, "Canlı Metin" altyapısı).
/// Tamamen cihazda çalışır; internet gerekmez, görsel hiçbir yere gönderilmez.
nonisolated enum TextRecognizer {
    /// Yazı bulunamazsa `nil`.
    @concurrent
    static func recognizeText(in imageURL: URL) async -> String? {
        text(from: try? await request.perform(on: imageURL, orientation: nil))
    }

    @concurrent
    static func recognizeText(in imageData: Data) async -> String? {
        text(from: try? await request.perform(on: imageData, orientation: nil))
    }

    private static var request: RecognizeTextRequest {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        return request
    }

    private static func text(from observations: [RecognizedTextObservation]?) -> String? {
        guard let observations else { return nil }
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
