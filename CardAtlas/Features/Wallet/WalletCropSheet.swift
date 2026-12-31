import SwiftUI
import UIKit

/// Reusable thumbnail that asynchronously reads a Wallet pass's artwork preview.
struct WalletCardThumbnail: View {
    let card: WalletCard
    var maxPixelSize: CGFloat = 420
    var cornerRadius: CGFloat = 9
    var reloadToken: Int = 0

    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.surfaceMuted)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "creditcard.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.textTertiary.opacity(0.6))
            }
        }
        .aspectRatio(CardAspect.ratio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            CardSpecularRim(cornerRadius: cornerRadius, isDark: colorScheme == .dark, lineWidth: 0.6)
        }
        .task(id: "\(card.hash)-\(Int(maxPixelSize))-\(reloadToken)") {
            let loaded = await WalletSkinEngine.shared.artworkImage(
                for: card,
                forceReload: reloadToken > 0,
                maxPixelSize: maxPixelSize
            )
            if !Task.isCancelled {
                image = loaded
            }
        }
    }
}

/// Interactive 1536×969 pan/zoom cropper for photos or non-standard card images.
struct WalletCropSheet: View {
    let sourceImage: UIImage
    let onCancel: (() -> Void)?
    let onUse: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var fillWhiteBackground = false
    @State private var viewportSize: CGSize = CGSize(width: 340, height: 214.5)
    @State private var hitEdgeX = false
    @State private var hitEdgeY = false
    @State private var appeared = false
    @State private var useBounce = 0

    init(
        sourceImage: UIImage,
        onCancel: (() -> Void)? = nil,
        onUse: @escaping (UIImage) -> Void
    ) {
        self.sourceImage = sourceImage
        self.onCancel = onCancel
        self.onUse = onUse
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let width = max(220, geo.size.width - 40)
                let height = width / CardAspect.ratio
                let frameSize = CGSize(width: width, height: height)

                ZStack {
                    Theme.originalCanvas.ignoresSafeArea()

                    VStack(spacing: 22) {
                        Spacer(minLength: 0)

                        cropStage(frameSize: frameSize)
                            .scaleEffect(appeared || reduceMotion ? 1 : 0.94)
                            .opacity(appeared ? 1 : 0)
                            .onAppear {
                                viewportSize = frameSize
                                withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                                    appeared = true
                                }
                            }
                            .onChange(of: frameSize) { _, new in viewportSize = new }

                        VStack(spacing: 14) {
                            HStack(spacing: 8) {
                                Text("1536 × 969")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.75))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.10), in: Capsule())

                                if scale > 1.01 {
                                    Text(String(format: "%.1f×", scale))
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .contentTransition(.numericText())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(Theme.accentFill.opacity(0.78), in: Capsule())
                                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                                }
                            }
                            .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: scale > 1.01)

                            Text("wallet.crop.hint")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.68))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 28)

                            HStack(spacing: 14) {
                                Toggle(isOn: $fillWhiteBackground.animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion))) {
                                    Text("wallet.crop.opaque_bg")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.88))
                                }
                                .toggleStyle(.switch)
                                .tint(Theme.accentFill)
                                .fixedSize()
                                .onChange(of: fillWhiteBackground) { _, _ in
                                    Haptics.selection()
                                }

                                Button {
                                    Haptics.impact(.light, intensity: 0.6)
                                    resetTransform()
                                } label: {
                                    Label("wallet.crop.reset", systemImage: "arrow.counterclockwise")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 8)
                                        .background(Color.white.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(ChipPressButtonStyle())
                            }
                        }
                        .opacity(appeared ? 1 : 0)

                        Spacer(minLength: 0)
                    }
                }
            }
            .navigationTitle("wallet.crop.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(Theme.originalCanvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") {
                        Haptics.impact(.soft, intensity: 0.45)
                        onCancel?()
                        dismiss()
                    }
                    .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        useBounce += 1
                        let bg: UIColor? = fillWhiteBackground ? .white : nil
                        let rendered = WalletArtworkRenderer.renderCrop(
                            source: sourceImage,
                            viewportSize: viewportSize,
                            scale: scale,
                            offset: offset,
                            opaqueBackground: bg
                        ) ?? sourceImage
                        Haptics.impact(.medium, intensity: 0.72)
                        onUse(rendered)
                        dismiss()
                    } label: {
                        Text("wallet.crop.use")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, value: useBounce)
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
    }

    private func resetTransform() {
        hitEdgeX = false
        hitEdgeY = false
        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            scale = 1
            lastScale = 1
            offset = .zero
            lastOffset = .zero
        }
    }

    private func cropStage(frameSize: CGSize) -> some View {
        let baseFitted = baseFittedSize(for: sourceImage.size, inside: frameSize)
        return ZStack {
            if fillWhiteBackground {
                Color.white
            } else {
                Color.black.opacity(0.45)
            }

            Image(uiImage: sourceImage)
                .resizable()
                .frame(width: baseFitted.width, height: baseFitted.height)
                .scaleEffect(scale)
                .offset(offset)
        }
        .frame(width: frameSize.width, height: frameSize.height)
        .clipped()
        .overlay {
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(Color.white.opacity(0.88), lineWidth: 1.5)
        }
        .overlay {
            // Subtle guide approximating Wallet's rounded mask; actual written image keeps square corners.
            RoundedRectangle(cornerRadius: CardAspect.detailCorner(for: frameSize.width), style: .continuous)
                .strokeBorder(Color.white.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .shadow(color: .black.opacity(0.45), radius: 22, x: 0, y: 12)
        .contentShape(Rectangle())
        .gesture(dragGesture(frameSize: frameSize, baseFitted: baseFitted))
        .simultaneousGesture(magnifyGesture(frameSize: frameSize, baseFitted: baseFitted))
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                Haptics.impact(.light, intensity: 0.65)
                resetTransform()
            }
        )
    }

    private func baseFittedSize(for imageSize: CGSize, inside frameSize: CGSize) -> CGSize {
        let w = max(1, imageSize.width)
        let h = max(1, imageSize.height)
        let factor = max(frameSize.width / w, frameSize.height / h)
        return CGSize(width: w * factor, height: h * factor)
    }

    private func clampDetails(_ proposed: CGSize, scale: CGFloat, frameSize: CGSize, baseFitted: CGSize) -> (CGSize, Bool, Bool) {
        let maxX = max(0, (baseFitted.width * scale - frameSize.width) / 2)
        let maxY = max(0, (baseFitted.height * scale - frameSize.height) / 2)
        let clampedX = min(max(proposed.width, -maxX), maxX)
        let clampedY = min(max(proposed.height, -maxY), maxY)
        return (
            CGSize(width: clampedX, height: clampedY),
            maxX > 0.5 && abs(proposed.width - clampedX) > 0.5,
            maxY > 0.5 && abs(proposed.height - clampedY) > 0.5
        )
    }

    private func dragGesture(frameSize: CGSize, baseFitted: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let proposed = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
                let (clamped, edgeX, edgeY) = clampDetails(proposed, scale: scale, frameSize: frameSize, baseFitted: baseFitted)
                if (edgeX && !hitEdgeX) || (edgeY && !hitEdgeY) {
                    Haptics.impact(.soft, intensity: 0.35)
                }
                hitEdgeX = edgeX
                hitEdgeY = edgeY
                offset = clamped
            }
            .onEnded { _ in
                hitEdgeX = false
                hitEdgeY = false
                lastOffset = offset
            }
    }

    private func magnifyGesture(frameSize: CGSize, baseFitted: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let nextScale = min(max(lastScale * value.magnification, 1), 4)
                if nextScale <= 1.005 && scale > 1.02 {
                    Haptics.selection()
                }
                scale = nextScale
                let (clamped, _, _) = clampDetails(lastOffset, scale: nextScale, frameSize: frameSize, baseFitted: baseFitted)
                offset = clamped
            }
            .onEnded { _ in
                lastScale = scale
                lastOffset = offset
            }
    }
}
