import SwiftUI
import UIKit

/// Full-screen pixel inspection canvas: 1536×969 original image, pinch 1×–4×,
/// clamped panning, tap-centered double-tap toggle (fit ↔ 100%), interactive swipe-down dismiss.
struct OriginalSizeView: View {
    let card: Card
    let catalog: Catalog
    let asset: CardImageAsset?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var clean: Bool
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var dismissDragY: CGFloat = 0
    @State private var showOverlay = true

    init(card: Card, catalog: Catalog, startClean: Bool, asset: CardImageAsset? = nil) {
        self.card = card
        self.catalog = catalog
        self.asset = asset
        self._clean = State(initialValue: startClean)
    }

    private var key: ImageKey {
        ImageKey(card: card, asset: asset, variant: .w1536, clean: clean && card.hasClean)
    }

    private var naturalWidth: CGFloat {
        CGFloat(asset?.width ?? card.pixelWidth ?? 1536)
    }

    private var dimensionSubtitle: String {
        if let w = asset?.width ?? card.pixelWidth, let h = asset?.height ?? card.pixelHeight, w > 0, h > 0 {
            return "\(w) × \(h)"
        }
        return String(localized: "original.subtitle")
    }

    private var dismissProgress: CGFloat {
        min(max(dismissDragY / 220, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let fitWidth = max(120, geo.size.width - 32)
            let fitHeight = fitWidth / CardAspect.ratio
            let actualScale = max(1, (naturalWidth / displayScale) / fitWidth)

            ZStack {
                Theme.originalCanvas
                    .opacity(1 - dismissProgress * 0.72)
                    .ignoresSafeArea()

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: fitWidth, height: fitHeight)
                        .scaleEffect(scale * (1 - dismissProgress * 0.14))
                        .offset(x: offset.width, y: offset.height + dismissDragY)
                        .shadow(color: .black.opacity(0.55), radius: 24, x: 0, y: 12)
                        .gesture(panGesture(fitWidth: fitWidth, fitHeight: fitHeight, container: geo.size))
                        .simultaneousGesture(magnifyGesture(fitWidth: fitWidth, fitHeight: fitHeight, container: geo.size))
                        .simultaneousGesture(
                            SpatialTapGesture(count: 2).onEnded { value in
                                toggleDoubleTapZoom(at: value.location, fitWidth: fitWidth, fitHeight: fitHeight, actualScale: actualScale, container: geo.size)
                            }
                        )
                        .onTapGesture {
                            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                                showOverlay.toggle()
                            }
                        }
                        .accessibilityLabel(String(format: String(localized: "original.a11y_label_format"), locale: .current, catalog.displayTitle(for: card)))
                } else if failed {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.7))
                        Text("original.error")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.8))
                        Button("common.retry") { attempt += 1 }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    LoadingView(
                        title: String(localized: "original.loading.title"),
                        subtitle: dimensionSubtitle,
                        style: .darkStage
                    )
                }

                if showOverlay {
                    overlay
                        .opacity(1 - dismissProgress * 1.4)
                        .transition(.opacity)
                }
            }
        }
        .background(Theme.originalCanvas.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .task(id: "\(clean)-\(attempt)") {
            if let cached = ImagePipeline.shared.cachedImage(for: key) {
                withAnimation(AppMotion.resolve(AppMotion.imageFade, reduceMotion: reduceMotion)) {
                    image = cached
                    failed = false
                }
                return
            }
            if image == nil { failed = false }
            let loaded = await ImagePipeline.shared.image(for: key)
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.resolve(AppMotion.imageFade, reduceMotion: reduceMotion)) {
                if let loaded { image = loaded }
                failed = loaded == nil && image == nil
            }
        }
    }

    // MARK: Overlays

    private var overlay: some View {
        VStack {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .appDarkGlassSurface(in: Circle())
                }
                .buttonStyle(IconPressButtonStyle())
                .accessibilityLabel("common.close")

                VStack(alignment: .leading, spacing: 1) {
                    Text("stage.original_size")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(verbatim: dimensionSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.62))
                }
                Spacer()
                if card.hasClean {
                    HStack(spacing: 0) {
                        overlayToggle(String(localized: "stage.artwork.branded"), selected: !clean) { clean = false }
                        overlayToggle(String(localized: "stage.artwork.clean"), selected: clean) { clean = true }
                    }
                    .padding(2)
                    .appDarkGlassSurface(in: Capsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            HStack {
                Text("\(Int(round(scale * 100)))%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .appDarkGlassSurface(in: Capsule())
                    .contentTransition(.numericText())
                Spacer()
                Text("original.hint")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private func overlayToggle(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                action()
            }
        } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(selected ? Theme.originalCanvas : .white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(selected ? Color.white : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Zoom / Clamped Pan Gestures

    private func clampedOffset(_ proposed: CGSize, scale: CGFloat, fitWidth: CGFloat, fitHeight: CGFloat, container: CGSize) -> CGSize {
        let maxX = max(0, (fitWidth * scale - container.width) / 2 + (scale > 1.01 ? 16 : 0))
        let maxY = max(0, (fitHeight * scale - container.height) / 2 + (scale > 1.01 ? 16 : 0))
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func toggleDoubleTapZoom(at location: CGPoint, fitWidth: CGFloat, fitHeight: CGFloat, actualScale: CGFloat, container: CGSize) {
        Haptics.selection()
        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            if scale > 1.05 {
                scale = 1
                lastScale = 1
                offset = .zero
                lastOffset = .zero
            } else {
                let targetScale = max(actualScale, 2.0)
                let dx = (fitWidth / 2 - location.x) * (targetScale - 1)
                let dy = (fitHeight / 2 - location.y) * (targetScale - 1)
                scale = targetScale
                lastScale = targetScale
                let clamped = clampedOffset(CGSize(width: dx, height: dy), scale: targetScale, fitWidth: fitWidth, fitHeight: fitHeight, container: container)
                offset = clamped
                lastOffset = clamped
            }
        }
    }

    private func magnifyGesture(fitWidth: CGFloat, fitHeight: CGFloat, container: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(lastScale * value.magnification, 1), 4)
            }
            .onEnded { _ in
                lastScale = scale
                withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                    if scale <= 1.02 {
                        scale = 1
                        lastScale = 1
                        offset = .zero
                        lastOffset = .zero
                    } else {
                        let clamped = clampedOffset(offset, scale: scale, fitWidth: fitWidth, fitHeight: fitHeight, container: container)
                        offset = clamped
                        lastOffset = clamped
                    }
                }
            }
    }

    private func panGesture(fitWidth: CGFloat, fitHeight: CGFloat, container: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if scale > 1.01 {
                    offset = CGSize(
                        width: lastOffset.width + value.translation.width,
                        height: lastOffset.height + value.translation.height
                    )
                } else {
                    dismissDragY = max(0, value.translation.height)
                }
            }
            .onEnded { value in
                if scale > 1.01 {
                    let clamped = clampedOffset(offset, scale: scale, fitWidth: fitWidth, fitHeight: fitHeight, container: container)
                    withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                        offset = clamped
                        lastOffset = clamped
                    }
                } else if value.translation.height > 90 || value.predictedEndTranslation.height > 220 {
                    dismiss()
                } else {
                    withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                        dismissDragY = 0
                    }
                }
            }
    }
}
