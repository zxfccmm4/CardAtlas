import Foundation

/// Card categories used by cardart.cc (taxonomy slug -> display).
enum CardType: String, Codable, Sendable, CaseIterable, Hashable {
    case payment
    case transit
    case art
    case emoney
    case id
    case carKey = "car-key"
    case unknown

    init(raw: String) {
        self = CardType(rawValue: raw) ?? .unknown
    }

    /// SF Symbol used for the type entry on the Discover screen.
    var symbolName: String {
        switch self {
        case .payment: "creditcard.fill"
        case .transit: "tram.fill"
        case .art: "paintpalette.fill"
        case .carKey: "car.fill"
        case .emoney: "banknote.fill"
        case .id: "person.text.rectangle.fill"
        case .unknown: "square.grid.2x2"
        }
    }

    /// Order shown in UI (matches the site's type chips).
    static let ordered: [CardType] = [.payment, .transit, .art, .carKey, .emoney, .id]
}

/// `og` in the compact catalog: 0 = real (官方卡面), 1 = original (原创设计).
enum CardOrigin: Int, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case real = 0
    case original = 1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .real: String(localized: "origin.real")
        case .original: String(localized: "origin.original")
        }
    }
}

/// Upstream catalog source for a card.
enum CardSource: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case cardart
    case cardentify

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cardart: "CardArt"
        case .cardentify: "Cardentify"
        }
    }

    var shortName: String {
        switch self {
        case .cardart: "CardArt"
        case .cardentify: "Cardentify"
        }
    }

    var symbolName: String {
        switch self {
        case .cardart: "sparkles.rectangle.stack.fill"
        case .cardentify: "creditcard.and.123"
        }
    }
}

/// One concrete image asset attached to a Cardentify card (supports multi-image cards).
struct CardImageAsset: Hashable, Sendable, Decodable, Identifiable {
    let assetID: String
    let imagePath: String
    let svgPngPath: String?
    let width: Int?
    let height: Int?
    let imageSource: String?
    let lowQuality: Bool

    var id: String { assetID }

    enum CodingKeys: String, CodingKey {
        case aid, im, sp, w, h, src, lq
    }

    init(assetID: String, imagePath: String, svgPngPath: String? = nil, width: Int? = nil, height: Int? = nil, imageSource: String? = nil, lowQuality: Bool = false) {
        self.assetID = assetID
        self.imagePath = imagePath
        self.svgPngPath = svgPngPath
        self.width = width
        self.height = height
        self.imageSource = imageSource
        self.lowQuality = lowQuality
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        assetID = try c.decode(String.self, forKey: .aid)
        imagePath = try c.decode(String.self, forKey: .im)
        svgPngPath = try c.decodeIfPresent(String.self, forKey: .sp)
        width = try c.decodeIfPresent(Int.self, forKey: .w)
        height = try c.decodeIfPresent(Int.self, forKey: .h)
        imageSource = try c.decodeIfPresent(String.self, forKey: .src)
        lowQuality = (try c.decodeIfPresent(Int.self, forKey: .lq) ?? 0) == 1
    }
}

/// One card in the bundled catalog. Decoded from the compact JSON produced by
/// tools/build_catalog.mjs (short keys, missing keys = null/zero defaults).
struct Card: Identifiable, Hashable, Sendable, Decodable {
    let id: String
    let source: CardSource
    let title: String
    let titleEn: String?
    let issuerSlug: String?
    let issuerName: String?
    let needsIssuerPrefix: Bool
    let type: CardType
    let regionCode: String?
    let origin: CardOrigin?
    let themeIndices: [Int]
    let networkIndex: Int?
    let authorIndex: Int
    let dominantColorHex: String?
    let likeCount: Int
    let downloadCount: Int
    let commentCount: Int
    let featured: Bool
    let hasClean: Bool
    let hasLayers: Bool
    let imageVersion: String
    let publishedAt: Date

    // Optional Cardentify-specific fields (omitted for CardArt cards).
    let assetID: String?
    let imagePath: String?
    let svgPngPath: String?
    let pixelWidth: Int?
    let pixelHeight: Int?
    let bins: [String]
    let cardSubtype: String?
    let cardLevel: String?
    let discontinued: Bool
    let imageSource: String?
    let lowQuality: Bool
    let managerName: String?
    let extraImages: [CardImageAsset]

    enum CodingKeys: String, CodingKey {
        case id, src, t, te, `is`, `in`, pre, ty, rg, og, th, nw, a, dc, lk, dl, cm, ft, cl, ly, iv, pub
        case aid, im, sp, w, h, bins, ct, lv, dis, isrc, lq, mg, ai
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        let rawSrc = try c.decodeIfPresent(String.self, forKey: .src) ?? CardSource.cardart.rawValue
        source = CardSource(rawValue: rawSrc) ?? .cardart
        title = try c.decodeIfPresent(String.self, forKey: .t) ?? ""
        titleEn = try c.decodeIfPresent(String.self, forKey: .te)
        issuerSlug = try c.decodeIfPresent(String.self, forKey: .is)
        issuerName = try c.decodeIfPresent(String.self, forKey: .in)
        needsIssuerPrefix = (try c.decodeIfPresent(Int.self, forKey: .pre) ?? 0) == 1
        type = CardType(raw: try c.decodeIfPresent(String.self, forKey: .ty) ?? "")
        regionCode = try c.decodeIfPresent(String.self, forKey: .rg)
        origin = try c.decodeIfPresent(Int.self, forKey: .og).flatMap(CardOrigin.init(rawValue:))
        themeIndices = try c.decodeIfPresent([Int].self, forKey: .th) ?? []
        networkIndex = try c.decodeIfPresent(Int.self, forKey: .nw)
        authorIndex = try c.decodeIfPresent(Int.self, forKey: .a) ?? -1
        dominantColorHex = try c.decodeIfPresent(String.self, forKey: .dc)
        likeCount = try c.decodeIfPresent(Int.self, forKey: .lk) ?? 0
        downloadCount = try c.decodeIfPresent(Int.self, forKey: .dl) ?? 0
        commentCount = try c.decodeIfPresent(Int.self, forKey: .cm) ?? 0
        featured = (try c.decodeIfPresent(Int.self, forKey: .ft) ?? 0) == 1
        hasClean = (try c.decodeIfPresent(Int.self, forKey: .cl) ?? 0) == 1
        hasLayers = (try c.decodeIfPresent(Int.self, forKey: .ly) ?? 0) == 1
        imageVersion = try c.decodeIfPresent(String.self, forKey: .iv) ?? "v1"
        let seconds = try c.decodeIfPresent(Int.self, forKey: .pub) ?? 0
        publishedAt = Date(timeIntervalSince1970: TimeInterval(seconds))

        assetID = try c.decodeIfPresent(String.self, forKey: .aid)
        imagePath = try c.decodeIfPresent(String.self, forKey: .im)
        svgPngPath = try c.decodeIfPresent(String.self, forKey: .sp)
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .w)
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .h)
        bins = try c.decodeIfPresent([String].self, forKey: .bins) ?? []
        cardSubtype = try c.decodeIfPresent(String.self, forKey: .ct)
        cardLevel = try c.decodeIfPresent(String.self, forKey: .lv)
        discontinued = (try c.decodeIfPresent(Int.self, forKey: .dis) ?? 0) == 1
        imageSource = try c.decodeIfPresent(String.self, forKey: .isrc)
        lowQuality = (try c.decodeIfPresent(Int.self, forKey: .lq) ?? 0) == 1
        managerName = try c.decodeIfPresent(String.self, forKey: .mg)
        extraImages = try c.decodeIfPresent([CardImageAsset].self, forKey: .ai) ?? []
    }

    var hasPublishDate: Bool { publishedAt.timeIntervalSince1970 > 0 }

    var dimensionsLabel: String {
        if let pixelWidth, let pixelHeight, pixelWidth > 0, pixelHeight > 0 {
            return "\(pixelWidth) × \(pixelHeight)"
        }
        return "1536 × 969"
    }

    var primaryImageAsset: CardImageAsset? {
        guard let assetID, let imagePath else { return nil }
        return CardImageAsset(
            assetID: assetID,
            imagePath: imagePath,
            svgPngPath: svgPngPath,
            width: pixelWidth,
            height: pixelHeight,
            imageSource: imageSource,
            lowQuality: lowQuality
        )
    }

    var allImageAssets: [CardImageAsset] {
        guard let primary = primaryImageAsset else { return extraImages }
        return [primary] + extraImages
    }

    var localizedSubtype: String? {
        guard let cardSubtype, !cardSubtype.isEmpty else { return nil }
        switch cardSubtype.lowercased() {
        case "debit": return String(localized: "card_subtype.debit")
        case "credit": return String(localized: "card_subtype.credit")
        case "prepaid": return String(localized: "card_subtype.prepaid")
        default: return cardSubtype
        }
    }
}
