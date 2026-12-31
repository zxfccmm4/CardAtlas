import SwiftUI
import UIKit

/// Loads a card image through ImagePipeline, with a shimmering ambient placeholder while loading,
/// a subtle fade/scale arrival animation for async loads, and a tap-to-retry state on failure.
/// Fixed 1536:969 aspect ratio.
struct RemoteCardImage: View {
    let card: Card
    let variant: ImageVariant
    var asset: CardImageAsset? = nil
    var clean: Bool = false
    var cornerRadius: CGFloat = Theme.cardCornerSmall
    var showsRing: Bool = false
    var contentMode: ContentMode = .fill
    var keepPreviousWhileChanging: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0
    @State private var loadedFromAsync = false

    private var key: ImageKey { ImageKey(card: card, asset: asset, variant: variant, clean: clean) }

    var body: some View {
        let displayImage = image ?? ImagePipeline.shared.cachedImage(for: key)
        let imageTransition: AnyTransition = (reduceMotion || !loadedFromAsync)
            ? .opacity
            : .opacity.combined(with: .scale(scale: 1.035))

        ZStack {
            // Keep the ambient tint underneath so fade-ins never flash the backdrop behind the card.
            AmbientTint.placeholder(for: card.dominantColorHex, cornerRadius: cornerRadius)

            if let displayImage {
                Image(uiImage: displayImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(imageTransition)
            } else if failed {
                // Retry is a real Button shown only on failure so enclosing grid taps remain unobstructed.
                Button {
                    attempt += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(8)
                        .appGlassSurface(in: Circle())
                }
                .buttonStyle(IconPressButtonStyle())
                .accessibilityLabel("image.retry_a11y")
            } else {
                CardImageShimmer(
                    cornerRadius: cornerRadius,
                    isDark: colorScheme == .dark,
                    reduceMotion: reduceMotion
                )
                .transition(.opacity)
            }
        }
        .aspectRatio(CardAspect.ratio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            if showsRing {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.cardRing, lineWidth: 0.5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: "\(key.cacheKey)-\(attempt)") {
            if let cached = ImagePipeline.shared.cachedImage(for: key) {
                loadedFromAsync = false
                if image == nil || !keepPreviousWhileChanging {
                    image = cached
                } else {
                    withAnimation(AppMotion.resolve(AppMotion.imageFade, reduceMotion: reduceMotion)) {
                        image = cached
                    }
                }
                failed = false
                return
            }
            if !keepPreviousWhileChanging {
                image = nil
                loadedFromAsync = false
            }
            failed = false
            let loaded = await ImagePipeline.shared.image(for: key)
            guard !Task.isCancelled else { return }
            if let loaded {
                loadedFromAsync = true
                withAnimation(AppMotion.resolve(.easeOut(duration: 0.28), reduceMotion: reduceMotion)) {
                    image = loaded
                }
            } else {
                withAnimation(AppMotion.resolve(AppMotion.imageFade, reduceMotion: reduceMotion)) {
                    if !keepPreviousWhileChanging {
                        image = nil
                    }
                    failed = true
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Lightweight, phase-synchronized diagonal shimmer sweep for loading card placeholders.
/// Uses a single GPU-composited LinearGradient with no GeometryReader or mask pass.
private struct CardImageShimmer: View {
    let cornerRadius: CGFloat
    let isDark: Bool
    let reduceMotion: Bool

    var body: some View {
        if reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let rawCycle = t.truncatingRemainder(dividingBy: 1.4) / 1.4
                let cycle = rawCycle < 0 ? rawCycle + 1 : rawCycle
                let progress = smoothstep(0.0, 1.0, cycle)
                let center = -0.65 + progress * 2.30
                let peak: Double = isDark ? 0.22 : 0.58
                let soft: Double = peak * 0.30

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0), location: 0.0),
                                .init(color: .white.opacity(soft), location: 0.30),
                                .init(color: .white.opacity(peak), location: 0.50),
                                .init(color: .white.opacity(soft), location: 0.70),
                                .init(color: .white.opacity(0), location: 1.0),
                            ],
                            startPoint: UnitPoint(x: center - 0.55, y: 0.18),
                            endPoint: UnitPoint(x: center + 0.55, y: 0.82)
                        )
                    )
                    .blendMode(isDark ? .screen : .normal)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Small circular author avatar (loaded online with a letter fallback).
struct AvatarView: View {
    let path: String?
    let name: String
    var size: CGFloat = 28

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Circle().fill(Theme.surfaceMuted)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Text(String(name.prefix(1)).uppercased())
                    .font(.caption.weight(.semibold))
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Theme.separator, lineWidth: 0.5))
        .task(id: path) {
            guard image == nil, let url = ImageURLBuilder.avatarURL(path: path) else { return }
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let pixel = Int(size * 3)
            if let img = ImageDecoder.downsample(data: data, maxPixel: pixel) ?? UIImage(data: data) {
                withAnimation(AppMotion.imageFade) {
                    image = img
                }
            }
        }
        .accessibilityHidden(true)
    }
}
