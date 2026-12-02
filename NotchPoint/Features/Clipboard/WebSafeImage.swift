//
//  WebSafeImage.swift
//  NotchPoint
//

import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Görseli her yerde açılabilen bir biçimde tutar.
///
/// PNG, JPEG, GIF ve WebP olduğu gibi kalır. JPEG'i PNG'ye çevirmek fotoğraflarda
/// boyutu 5–10 katına çıkarır; bu yüzden çevrilmez. Diğer biçimler (HEIC, TIFF, BMP…)
/// tek seferde çevrilir (ImageIO; görselin sıkıştırılmamış TIFF kopyası açılmaz):
/// şeffaflığı olmayanlar (fotoğraflar) JPEG'e, şeffaf olanlar (logo, ikon) PNG'ye.
/// Ölçüm: 2,5 MB'lık HEIC fotoğraf PNG olunca 29 MB oluyordu.
nonisolated struct WebSafeImage: Sendable {
    let data: Data
    let mimeType: String
    let fileExtension: String

    init?(_ raw: Data) {
        guard let source = CGImageSourceCreateWithData(raw as CFData, nil),
              let typeIdentifier = CGImageSourceGetType(source) as String?,
              let type = UTType(typeIdentifier)
        else {
            // ImageIO'nun açamadığı biçimler (ör. SVG) için son çare: AppKit ile PNG'ye çevir.
            guard let png = Self.pngViaAppKit(raw) else { return nil }
            self.init(data: png, mimeType: "image/png", fileExtension: "png")
            return
        }

        switch type {
        case .png: self.init(data: raw, mimeType: "image/png", fileExtension: "png")
        case .jpeg: self.init(data: raw, mimeType: "image/jpeg", fileExtension: "jpg")
        case .gif: self.init(data: raw, mimeType: "image/gif", fileExtension: "gif")
        case .webP: self.init(data: raw, mimeType: "image/webp", fileExtension: "webp")
        default:
            guard CGImageSourceGetCount(source) > 0,
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { return nil }

            if Self.hasTransparency(image) {
                guard let png = Self.encode(image, as: .png) else { return nil }
                self.init(data: png, mimeType: "image/png", fileExtension: "png")
            } else {
                guard let jpeg = Self.encode(image, as: .jpeg, quality: 0.85) else { return nil }
                self.init(data: jpeg, mimeType: "image/jpeg", fileExtension: "jpg")
            }
        }
    }

    private init(data: Data, mimeType: String, fileExtension: String) {
        self.data = data
        self.mimeType = mimeType
        self.fileExtension = fileExtension
    }

    /// HTML'e gömmek için `data:` adresi.
    var dataURI: String {
        "data:\(mimeType);base64,\(data.base64EncodedString())"
    }

    private static func hasTransparency(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    private static func encode(_ image: CGImage, as type: UTType, quality: Double? = nil) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            return nil
        }
        let options = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, options)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    private static func pngViaAppKit(_ raw: Data) -> Data? {
        guard let tiff = NSImage(data: raw)?.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }
}
