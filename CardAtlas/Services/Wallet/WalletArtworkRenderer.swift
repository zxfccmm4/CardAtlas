import UIKit
import ImageIO

enum WalletArtworkRenderer {
    static let targetSize = CGSize(width: 1536, height: 969)
    static let targetAspect: CGFloat = 1536.0 / 969.0

    /// Returns true when the image aspect ratio differs notably from 1536:969,
    /// so the UI can encourage the user to adjust framing.
    static func needsCropHint(for image: UIImage) -> Bool {
        let w = max(1, image.size.width)
        let h = max(1, image.size.height)
        let ratio = w / h
        return abs(ratio - targetAspect) / targetAspect > 0.025
    }

    /// Renders `image` into a 1536×969 PNG (aspect-fill) and matching single-page PDF.
    static func prepareAssets(from image: UIImage, opaqueBackground: UIColor? = nil) throws -> WalletPreparedAssets {
        guard let png = pngData(from: image, opaqueBackground: opaqueBackground),
              let pdf = pdfData(from: png) else {
            throw WalletSkinError.invalidInput(String(localized: "wallet.error.render_failed"))
        }
        return WalletPreparedAssets(pngData: png, pdfData: pdf)
    }

    /// Aspect-fills any image into 1536×969 and returns PNG data.
    static func pngData(from image: UIImage, opaqueBackground: UIColor? = nil) -> Data? {
        let target = targetSize
        if opaqueBackground == nil,
           image.size == target,
           image.scale == 1,
           image.imageOrientation == .up,
           let direct = image.pngData() {
            return direct
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaqueBackground != nil
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { context in
            if let opaqueBackground {
                opaqueBackground.setFill()
                context.fill(CGRect(origin: .zero, size: target))
            }
            let imgW = max(1, image.size.width)
            let imgH = max(1, image.size.height)
            let scale = max(target.width / imgW, target.height / imgH)
            let drawW = imgW * scale
            let drawH = imgH * scale
            let rect = CGRect(
                x: (target.width - drawW) / 2.0,
                y: (target.height - drawH) / 2.0,
                width: drawW,
                height: drawH
            )
            image.draw(in: rect)
        }
        return rendered.pngData()
    }

    /// Wraps the rendered PNG into a single-page 1536×969 PDF matching `cardBackgroundCombined.pdf`.
    static func pdfData(from pngData: Data) -> Data? {
        guard let image = UIImage(data: pngData) else { return nil }
        let bounds = CGRect(origin: .zero, size: targetSize)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds, format: UIGraphicsPDFRendererFormat())
        return renderer.pdfData { context in
            context.beginPage()
            image.draw(in: bounds)
        }
    }

    /// Renders a user-adjusted pan/zoom crop from a viewport of `viewportSize` (aspect 1536:969)
    /// into an exact 1536×969 `UIImage`.
    static func renderCrop(
        source: UIImage,
        viewportSize: CGSize,
        scale: CGFloat,
        offset: CGSize,
        opaqueBackground: UIColor? = nil
    ) -> UIImage? {
        guard viewportSize.width > 1, viewportSize.height > 1 else { return nil }
        let normalized = normalizedUpImage(source)
        let imgW = max(1, normalized.size.width)
        let imgH = max(1, normalized.size.height)
        let baseScale = max(viewportSize.width / imgW, viewportSize.height / imgH)
        let fittedW = imgW * baseScale
        let fittedH = imgH * baseScale

        let outputScaleX = targetSize.width / viewportSize.width
        let outputScaleY = targetSize.height / viewportSize.height
        let drawW = fittedW * scale * outputScaleX
        let drawH = fittedH * scale * outputScaleY
        let centerX = targetSize.width / 2.0 + offset.width * outputScaleX
        let centerY = targetSize.height / 2.0 + offset.height * outputScaleY
        let drawRect = CGRect(
            x: centerX - drawW / 2.0,
            y: centerY - drawH / 2.0,
            width: drawW,
            height: drawH
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaqueBackground != nil
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { context in
            if let opaqueBackground {
                opaqueBackground.setFill()
                context.fill(CGRect(origin: .zero, size: targetSize))
            }
            normalized.draw(in: drawRect)
        }
    }

    private static func normalizedUpImage(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up && image.scale == 1 { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    /// Decodes PNG/JPEG/WebP or single-page PDF artwork data into a `UIImage`.
    static func decodeArtwork(data: Data, maxPixelSize: CGFloat = 0) -> UIImage? {
        if maxPixelSize > 0, let source = CGImageSourceCreateWithData(data as CFData, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return UIImage(cgImage: cgImage)
            }
        }
        if let image = UIImage(data: data) {
            return image
        }
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else {
            return nil
        }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return nil }
        var renderSize = box.size
        if maxPixelSize > 0 {
            let longest = max(renderSize.width, renderSize.height)
            if longest > maxPixelSize {
                let ratio = maxPixelSize / longest
                renderSize = CGSize(
                    width: max(1, (renderSize.width * ratio).rounded()),
                    height: max(1, (renderSize.height * ratio).rounded())
                )
            }
        }
        let targetRect = CGRect(origin: .zero, size: renderSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: renderSize, format: format).image { context in
            context.cgContext.translateBy(x: 0, y: renderSize.height)
            context.cgContext.scaleBy(x: 1, y: -1)
            let transform = page.getDrawingTransform(.mediaBox, rect: targetRect, rotate: 0, preserveAspectRatio: true)
            context.cgContext.concatenate(transform)
            context.cgContext.drawPDFPage(page)
        }
    }

    // MARK: - Remote card artwork fetching

    /// Fetches the best available image for a CardAtlas card, honoring `clean` and `asset`.
    static func fetchCardImage(card: Card, asset: CardImageAsset?, clean: Bool) async throws -> UIImage {
        let effectiveClean = clean && card.hasClean
        var candidateURLs: [URL] = []

        if effectiveClean {
            candidateURLs.append(contentsOf: ImageURLBuilder.urls(for: card, asset: asset, variant: .w1536, clean: true))
        } else if let original = ImageURLBuilder.originalImageURL(for: card, asset: asset),
                  !original.pathExtension.lowercased().elementsEqual("svg") {
            candidateURLs.append(original)
        }

        for url in candidateURLs {
            if let image = await downloadImage(from: url) {
                return image
            }
        }

        let fallbackVariants: [ImageVariant] = effectiveClean ? [.w1536, .w640] : [.w1536, .w1024, .w640]
        for variant in fallbackVariants {
            let key = ImageKey(card: card, asset: asset, variant: variant, clean: effectiveClean)
            if let image = await ImagePipeline.shared.image(for: key) {
                return image
            }
        }

        throw WalletSkinError.artworkLoadFailed(String(localized: "error.image.download_failed"))
    }

    private static func downloadImage(from url: URL) async -> UIImage? {
        for attempt in 0..<2 {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode == 200,
                   let image = UIImage(data: data) {
                    return image
                }
            } catch {
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                }
            }
        }
        return nil
    }
}
