import Foundation

enum ImageVariant: String, CaseIterable, Sendable {
    case w480, w640, w1024, w1536

    var pixelWidth: Int {
        switch self {
        case .w480: 480
        case .w640: 640
        case .w1024: 1024
        case .w1536: 1536
        }
    }

    var fileName: String { "\(rawValue).webp" }
}

enum ImageURLBuilder {
    /// Self-hosted mirror first (CardArt variants + Cardentify source), upstream hosts as fallback.
    static let mirrorHost = "https://card.2020713.xyz"
    static let fallbackHosts: [String] = ["https://cardart.cc", "https://i.cardart.cc"]
    static let hosts: [String] = [mirrorHost] + fallbackHosts
    static let sourceHost = "https://cardart.cc"
    static let cardentifySourceHost = "https://cards.no2.ac"
    static let cardentifyBasePath = "/sources/cardentify"

    static let catalogMetaURL = URL(string: "\(mirrorHost)/catalog-meta.json")!
    static let catalogURL = URL(string: "\(mirrorHost)/catalog.json")!

    static func urls(cardID: String, version: String, variant: ImageVariant, clean: Bool = false) -> [URL] {
        let file: String
        if clean {
            switch variant {
            case .w640: file = "clean-w640.webp"
            case .w1536: file = "clean.webp"
            default: return []
            }
        } else {
            file = variant.fileName
        }
        let path = "/img/cards/\(cardID)/\(version)/\(file)"
        return hosts.compactMap { URL(string: path, relativeTo: URL(string: $0)) }
    }

    static func urls(
        source: CardSource,
        cardID: String,
        version: String,
        assetID: String? = nil,
        imagePath: String? = nil,
        svgPngPath: String? = nil,
        variant: ImageVariant,
        clean: Bool = false
    ) -> [URL] {
        guard source == .cardentify else {
            return urls(cardID: cardID, version: version, variant: variant, clean: clean)
        }
        guard !clean else { return [] }
        let webpTier: String = (variant == .w480) ? "w640" : variant.rawValue
        var out: [URL] = []
        if let assetID, !assetID.isEmpty,
           let u = URL(string: "\(mirrorHost)\(cardentifyBasePath)/webp/\(webpTier)/\(assetID).webp") {
            out.append(u)
        }
        if let svgPngPath, !svgPngPath.isEmpty,
           let u = URL(string: "\(mirrorHost)\(cardentifyBasePath)/\(svgPngPath)") {
            out.append(u)
        } else if let imagePath, !imagePath.isEmpty,
                  !imagePath.lowercased().hasSuffix(".svg"),
                  let u = URL(string: "\(mirrorHost)\(cardentifyBasePath)/\(imagePath)") {
            out.append(u)
        }
        return out
    }

    static func urls(for card: Card, asset: CardImageAsset? = nil, variant: ImageVariant, clean: Bool = false) -> [URL] {
        urls(
            source: card.source,
            cardID: card.id,
            version: card.imageVersion,
            assetID: asset?.assetID ?? card.assetID,
            imagePath: asset?.imagePath ?? card.imagePath,
            svgPngPath: asset?.svgPngPath ?? card.svgPngPath,
            variant: variant,
            clean: clean
        )
    }

    static func url(cardID: String, version: String, variant: ImageVariant, clean: Bool = false) -> URL? {
        urls(cardID: cardID, version: version, variant: variant, clean: clean).first
    }

    static func originalPNGURL(cardID: String, version: String) -> URL? {
        fallbackHosts.compactMap { URL(string: "/img/cards/\(cardID)/\(version)/card.png", relativeTo: URL(string: $0)) }.first
    }

    static func originalImageURL(for card: Card, asset: CardImageAsset? = nil) -> URL? {
        guard card.source == .cardentify else {
            return originalPNGURL(cardID: card.id, version: card.imageVersion)
        }
        let svgPng = asset?.svgPngPath ?? card.svgPngPath
        if let svgPng, !svgPng.isEmpty {
            return URL(string: "\(mirrorHost)\(cardentifyBasePath)/\(svgPng)")
        }
        let path = asset?.imagePath ?? card.imagePath
        if let path, !path.isEmpty {
            return URL(string: "\(mirrorHost)\(cardentifyBasePath)/\(path)")
        }
        return nil
    }

    static func avatarURL(path: String?) -> URL? {
        guard let path, path.hasPrefix("/") else { return nil }
        return URL(string: path, relativeTo: URL(string: sourceHost))
    }

    static func sourcePageURL(cardID: String) -> URL {
        URL(string: "\(sourceHost)/c/\(cardID)")!
    }

    static func sourcePageURL(for card: Card) -> URL {
        switch card.source {
        case .cardart: sourcePageURL(cardID: card.id)
        case .cardentify: URL(string: "\(cardentifySourceHost)/")!
        }
    }
}
