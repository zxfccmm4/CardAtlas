import Photos
import SwiftUI
import UIKit

enum SavePNGResult: Equatable {
    case saved
    case denied
    case failed(String)
}

/// Identifiable payload for presenting ActivityView in a sheet.
struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

@MainActor
enum CardActions {
    /// Downloads the original image (card.png for CardArt, original raster or SVG-rendered PNG for Cardentify) and saves it to Photos.
    static func saveOriginalPNG(card: Card, asset: CardImageAsset? = nil) async -> SavePNGResult {
        guard let url = ImageURLBuilder.originalImageURL(for: card, asset: asset) else {
            return .failed(String(localized: "error.image.invalid_url"))
        }
        var data: Data?
        for attempt in 0..<2 {
            do {
                let (d, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                    data = d
                    break
                }
            } catch {
                if attempt == 0 { try? await Task.sleep(nanoseconds: 500_000_000) }
            }
        }
        guard let data, let image = UIImage(data: data) else {
            return .failed(String(localized: "error.image.download_failed"))
        }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return .denied
        }
        do {
            try await Self.performPhotoChange(image)
            return .saved
        } catch {
            return .failed(String(localized: "error.image.save_failed"))
        }
    }

    /// Photos invokes the change block on its own queue, so this helper must stay nonisolated
    /// (a @MainActor closure would trap on the Photos queue under Swift 6 isolation checks).
    nonisolated private static func performPhotoChange(_ image: UIImage) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    /// Loads the best available image for sharing (w1024, falling back to w640/w480).
    static func shareImage(for card: Card, asset: CardImageAsset? = nil) async -> UIImage? {
        for variant in [ImageVariant.w1024, .w640, .w480] {
            if let img = await ImagePipeline.shared.image(for: ImageKey(card: card, asset: asset, variant: variant)) {
                return img
            }
        }
        return nil
    }

    static func shareText(for card: Card, catalog: Catalog) -> String {
        let title = catalog.displayTitle(for: card)
        let author = catalog.author(for: card)?.handle ?? ""
        let url = ImageURLBuilder.sourcePageURL(for: card).absoluteString
        if !author.isEmpty {
            return "\(title) · @\(author) · \(url)"
        }
        if card.source == .cardentify {
            return "\(title) · Cardentify · \(url)"
        }
        return "\(title) · \(url)"
    }

    static func copyTitle(_ card: Card, catalog: Catalog) {
        UIPasteboard.general.string = catalog.displayTitle(for: card)
    }
}

/// UIActivityViewController wrapper so we can share an image + text together.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
