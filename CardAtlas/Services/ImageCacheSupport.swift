import Foundation
import UIKit

/// Identifies one downloaded image file (also the memory/disk cache key).
struct ImageKey: Hashable, Sendable {
    let source: CardSource
    let cardID: String
    let version: String
    let variant: ImageVariant
    let clean: Bool
    let assetID: String?
    let imagePath: String?
    let svgPngPath: String?

    init(
        cardID: String,
        version: String,
        variant: ImageVariant,
        clean: Bool = false,
        source: CardSource = .cardart,
        assetID: String? = nil,
        imagePath: String? = nil,
        svgPngPath: String? = nil
    ) {
        self.source = source
        self.cardID = cardID
        self.version = version
        self.variant = variant
        self.clean = clean
        self.assetID = assetID
        self.imagePath = imagePath
        self.svgPngPath = svgPngPath
    }

    init(card: Card, asset: CardImageAsset? = nil, variant: ImageVariant, clean: Bool = false) {
        self.init(
            cardID: card.id,
            version: card.imageVersion,
            variant: variant,
            clean: clean && card.hasClean,
            source: card.source,
            assetID: asset?.assetID ?? card.assetID,
            imagePath: asset?.imagePath ?? card.imagePath,
            svgPngPath: asset?.svgPngPath ?? card.svgPngPath
        )
    }

    var cacheKey: NSString {
        if source == .cardentify {
            return "ce|\(cardID)|\(assetID ?? imagePath ?? "0")|\(variant.rawValue)" as NSString
        }
        return "\(cardID)|\(version)|\(variant.rawValue)|\(clean ? "c" : "n")" as NSString
    }
}

/// Thread-safe in-memory image cache backed by NSCache (cost = decoded bytes).
final class MemoryImageCache: @unchecked Sendable {
    private let cache = NSCache<NSString, UIImage>()

    init(totalCostLimit: Int = 96 * 1024 * 1024, countLimit: Int = 300) {
        cache.totalCostLimit = totalCostLimit
        cache.countLimit = countLimit
    }

    func image(for key: ImageKey) -> UIImage? {
        cache.object(forKey: key.cacheKey)
    }

    func insert(_ image: UIImage, for key: ImageKey) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key.cacheKey, cost: cost)
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

/// Downsampling decoder using ImageIO (decodes WebP natively on iOS 14+).
enum ImageDecoder {
    nonisolated static func downsample(data: Data, maxPixel: Int) -> UIImage? {
        guard !data.isEmpty else { return nil }
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else { return nil }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
