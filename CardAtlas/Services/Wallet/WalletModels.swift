import Foundation

// MARK: - Errors

enum WalletSkinError: LocalizedError, Sendable, Equatable {
    case accessDenied(String)
    case io(String)
    case invalidInput(String)
    case artworkLoadFailed(String)
    case simulatorUnavailable

    var errorDescription: String? {
        switch self {
        case .accessDenied(let message): return message
        case .io(let message): return message
        case .invalidInput(let message): return message
        case .artworkLoadFailed(let message): return message
        case .simulatorUnavailable:
            return String(localized: "wallet.error.simulator_unavailable")
        }
    }
}

// MARK: - Wallet Card

struct WalletCard: Identifiable, Hashable, Sendable {
    let hash: String
    let directory: String
    let name: String
    let detail: String

    var id: String { hash }
    var shortHash: String { String(hash.prefix(12)) }
}

// MARK: - Access Route & Status

enum WalletAccessRoute: Int, CaseIterable, Identifiable, Sendable {
    case auto = 0
    case preferHotdog = 1
    case worseQueryOnly = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .auto: String(localized: "wallet.route.auto")
        case .preferHotdog: String(localized: "wallet.route.prefer_hotdog")
        case .worseQueryOnly: String(localized: "wallet.route.worse_query_only")
        }
    }

    var detail: String {
        switch self {
        case .auto: String(localized: "wallet.route.auto.detail")
        case .preferHotdog: String(localized: "wallet.route.prefer_hotdog.detail")
        case .worseQueryOnly: String(localized: "wallet.route.worse_query_only.detail")
        }
    }
}

struct WalletAccessStatus: Sendable, Equatable {
    let directAccess: Bool
    let worseQueryAvailable: Bool
    let worseQuerySupportedOS: Bool
    let appGroup: String?
    let hotdogCarrierState: Int
    let hotdogStatus: String
    let route: WalletAccessRoute
    let isSimulated: Bool

    var hasHotdogSignatureMismatch: Bool {
        let lower = hotdogStatus.lowercased()
        return lower.contains("doesn't recognize this app's signature")
            || lower.contains("application-identifier")
            || lower.contains("bundle id")
    }

    var hasHotdogConnectionFailure: Bool {
        let lower = hotdogStatus.lowercased()
        return lower.hasPrefix("connection failed")
            || lower.hasPrefix("connection lost")
            || lower.contains("connection failed:")
            || lower.contains("connection lost:")
            || hasHotdogSignatureMismatch
    }

    var isHotdogReady: Bool {
        hotdogCarrierState == 2 && !hasHotdogConnectionFailure
    }

    var isReady: Bool {
        if isSimulated || directAccess { return true }
        switch route {
        case .worseQueryOnly:
            return worseQueryAvailable
        case .preferHotdog:
            return isHotdogReady || worseQueryAvailable
        case .auto:
            return worseQueryAvailable || isHotdogReady
        }
    }

    var carrierDescription: String {
        if isSimulated { return String(localized: "wallet.status.carrier_simulated") }
        if directAccess { return String(localized: "wallet.status.carrier_not_needed") }
        switch hotdogCarrierState {
        case 2: return String(localized: "wallet.status.carrier_ready")
        case 1: return String(localized: "wallet.status.carrier_unchecked")
        default: return String(localized: "wallet.status.carrier_needs_relay")
        }
    }

    var summary: String {
        if isSimulated { return String(localized: "wallet.status.summary_simulated") }
        if directAccess { return String(localized: "wallet.status.summary_direct") }
        if route != .preferHotdog && worseQueryAvailable {
            return String(localized: "wallet.status.summary_worse_query")
        }
        if route == .preferHotdog && isHotdogReady {
            return String(localized: "wallet.status.summary_hotdog")
        }
        if route != .worseQueryOnly && hasHotdogSignatureMismatch && !worseQueryAvailable {
            return String(localized: "wallet.status.summary_hotdog_signature")
        }
        if route != .worseQueryOnly && hasHotdogConnectionFailure && !worseQueryAvailable {
            return String(localized: "wallet.status.summary_hotdog_failed")
        }
        if worseQueryAvailable { return String(localized: "wallet.status.summary_worse_query") }
        if route != .worseQueryOnly && isHotdogReady { return String(localized: "wallet.status.summary_hotdog") }
        return String(localized: "wallet.status.summary_not_ready")
    }

    static let simulatorUnavailable = WalletAccessStatus(
        directAccess: false,
        worseQueryAvailable: false,
        worseQuerySupportedOS: false,
        appGroup: nil,
        hotdogCarrierState: 0,
        hotdogStatus: "Simulator",
        route: .auto,
        isSimulated: false
    )
}

// MARK: - Results & Metadata

struct WalletRestoreResult: Sendable, Equatable {
    let restoredFiles: [String]
    let removedFiles: [String]
    let clearedCaches: Int
}

struct WalletBackupSummary: Sendable, Equatable {
    let unitCount: Int
    let fileCount: Int
    let pathDescription: String
}

struct WalletApplyStep: Sendable, Equatable {
    let fraction: Double
    let message: String
}

struct WalletBatchResult: Sendable {
    let succeeded: [WalletCard]
    let failures: [(cardName: String, message: String)]
}

struct WalletPreparedAssets: Sendable {
    let pngData: Data
    let pdfData: Data
}

struct WalletCardStateManifest: Codable, Sendable, Equatable {
    let hash: String
    let createdAt: String
    let originalExisted: [String: Bool]
}

struct WalletAppliedRecord: Codable, Sendable, Equatable {
    let walletHash: String
    let catalogCardID: String?
    let catalogCardTitle: String
    let assetID: String?
    let clean: Bool
    let appliedAt: Date
}

// MARK: - Pass Filter & Constants

enum WalletConstants {
    static let cardsRoot = "/private/var/mobile/Library/Passes/Cards"
    static let cardAssetNames = [
        "cardBackgroundCombined@3x.png",
        "cardBackgroundCombined@2x.png",
        "cardBackgroundCombined.pdf",
    ]
    static let cardCacheFiles = ["FrontFace", "PlaceHolder", "Preview"]
    static var backupPathDescription: String {
        String(localized: "wallet.backups.path")
    }

    /// Only payment and transit card faces are skinnable. Boarding passes,
    /// event tickets, coupons, generic passes and keys are filtered out.
    static func isCardFace(passJSON json: [String: Any]?, hasCardFaceAsset hasAsset: @autoclosure () -> Bool) -> Bool {
        guard let json else {
            return hasAsset()
        }
        let hardNonCardStyles = ["boardingPass", "eventTicket", "coupon"]
        if hardNonCardStyles.contains(where: { json[$0] != nil }) {
            return false
        }
        let passType = (json["passTypeIdentifier"] as? String)?.lowercased() ?? ""
        if passType.contains("key") || passType.contains("boarding") ||
            passType.contains("eventticket") || passType.contains("coupon") {
            return false
        }
        let paymentMarker = json["paymentInformation"] != nil ||
            json["primaryPaymentApplication"] != nil ||
            json["transitType"] != nil ||
            passType.contains("payment") ||
            passType.contains("transit") ||
            passType.contains("suica")
        if paymentMarker { return true }
        return hasAsset()
    }

    static func parseMetadata(from json: [String: Any]?) -> (name: String?, description: String?, suffix: String?) {
        guard let json else { return (nil, nil, nil) }
        let organization = (json["organizationName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = (json["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var suffix: String?
        if let payment = json["paymentInformation"] as? [String: Any],
           let raw = payment["primaryAccountNumberSuffix"] as? String, !raw.isEmpty {
            suffix = "••\(raw)"
        }
        return (organization?.isEmpty == false ? organization : description, description, suffix)
    }

    static func candidateArtworkPaths(for card: WalletCard) -> [String] {
        var paths: [String] = []
        let leaves = [
            "cardBackgroundCombined@3x.png",
            "cardBackgroundCombined@2x.png",
            "cardBackground@3x.png",
            "cardBackground@2x.png",
            "personalizedCardBackgroundCombined@3x.png",
            "personalizedCardBackgroundCombined@2x.png",
            "cardBackgroundCombined.pdf",
        ]
        for leaf in leaves {
            paths.append("\(card.directory)/\(leaf)")
        }
        for ext in [".cache", ".pkcache"] {
            for leaf in ["FrontFace", "Preview", "PlaceHolder"] {
                paths.append("\(cardsRoot)/\(card.hash)\(ext)/\(leaf)")
            }
        }
        for leaf in ["thumbnail@2x.png", "strip@2x.png"] {
            paths.append("\(card.directory)/\(leaf)")
        }
        return paths
    }
}
