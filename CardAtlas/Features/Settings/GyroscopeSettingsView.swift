import SwiftUI

struct GyroscopeSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("defaultEffect") private var defaultEffectRaw = CardEffect.gloss.rawValue
    @AppStorage(MotionTiltConfig.Keys.horizontalAngle) private var horizontalAngle = MotionTiltConfig.default.horizontalAngle
    @AppStorage(MotionTiltConfig.Keys.verticalAngle) private var verticalAngle = MotionTiltConfig.default.verticalAngle
    @AppStorage(MotionTiltConfig.Keys.timeConstantMs) private var timeConstantMs = MotionTiltConfig.default.timeConstantMs
    @AppStorage(MotionTiltConfig.Keys.maxTiltY) private var maxTiltY = MotionTiltConfig.default.maxTiltY
    @AppStorage(MotionTiltConfig.Keys.maxTiltX) private var maxTiltX = MotionTiltConfig.default.maxTiltX

    @State private var motion = MotionTilt()
    @State private var dragTilt: CGSize = .zero
    @State private var isDraggingCard = false
    @State private var sliderPreviewTilt: CGSize?

    private var config: MotionTiltConfig {
        MotionTiltConfig(
            horizontalAngle: horizontalAngle,
            verticalAngle: verticalAngle,
            timeConstantMs: timeConstantMs,
            maxTiltY: maxTiltY,
            maxTiltX: maxTiltX
        ).clamped
    }

    private var activeEffect: CardEffect {
        CardEffect(rawValue: defaultEffectRaw) ?? .gloss
    }

    private var previewCard: Card? {
        guard let featured = app.catalogStore.catalog?.featuredCards, !featured.isEmpty else {
            return nil
        }
        return featured.first { AmbientTint.isDarkCard($0.dominantColorHex) } ?? featured.first
    }

    private var effectiveTilt: CGSize {
        if isDraggingCard { return dragTilt }
        if let sliderPreviewTilt { return sliderPreviewTilt }
        return reduceMotion ? .zero : motion.tilt
    }

    private var isDarkCard: Bool {
        previewCard.map { AmbientTint.isDarkCard($0.dominantColorHex) } ?? true
    }

    var body: some View {
        SettingsPageScrollContainer {
            previewSection
            sensitivitySection
            responseSection
            resetSection
        }
        .navigationTitle("settings.gyro.nav_title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            updateMotionState()
        }
        .onDisappear {
            motion.stop()
        }
        .onChange(of: reduceMotion) { _, _ in
            updateMotionState()
        }
        .onChange(of: scenePhase) { _, _ in
            updateMotionState()
        }
        .onChange(of: config, initial: true) { _, newConfig in
            motion.config = newConfig
        }
    }

    private func updateMotionState() {
        if !reduceMotion && scenePhase == .active {
            motion.start()
        } else {
            motion.stop()
        }
    }

    // MARK: - Live Preview

    private var previewSection: some View {
        let tilt = effectiveTilt
        let strength = smoothstep(0.06, 1.0, hypot(tilt.width, tilt.height))
        let tint = AmbientTint.pastelColor(for: previewCard?.dominantColorHex, isDark: colorScheme == .dark)

        return SettingsSection(title: "settings.gyro.section.preview") {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.bgStage.opacity(colorScheme == .dark ? 0.72 : 0.85))
                        .overlay {
                            RadialGradient(
                                colors: [
                                    AmbientTint.color(for: previewCard?.dominantColorHex)
                                        .opacity(colorScheme == .dark ? 0.34 : 0.22),
                                    .clear,
                                ],
                                center: .center,
                                startRadius: 8,
                                endRadius: 180
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Theme.separator.opacity(colorScheme == .dark ? 0.6 : 0.8), lineWidth: 0.5)
                        }
                        .frame(height: 176)

                    previewCardView
                        .frame(width: 214)
                        .saturation(activeEffect == .metal ? 1 - 0.04 * strength : 1)
                        .contrast(activeEffect == .metal ? 1 + 0.03 * strength : 1)
                        .overlay {
                            CardEffectsOverlay(
                                effect: activeEffect,
                                tilt: tilt,
                                isDarkCard: isDarkCard,
                                cornerRadius: 13
                            )
                        }
                        .overlay {
                            CardSpecularRim(cornerRadius: 13, isDark: colorScheme == .dark, lineWidth: 0.75)
                        }
                        .compositingGroup()
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .shadow(
                            color: .black.opacity(colorScheme == .dark ? 0.44 : (isDarkCard ? 0.16 : 0.10)),
                            radius: 10, x: -tilt.width * 6, y: 5 - tilt.height * 3
                        )
                        .shadow(
                            color: tint.opacity(colorScheme == .dark ? 0.36 : 0.24),
                            radius: 22, x: -tilt.width * 10, y: 12 - tilt.height * 5
                        )
                        .rotation3DEffect(.degrees(Double(tilt.height) * config.maxTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.46)
                        .rotation3DEffect(.degrees(Double(-tilt.width) * config.maxTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.46)
                        .offset(x: tilt.width * 5, y: tilt.height * 4)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    isDraggingCard = true
                                    guard !reduceMotion else { return }
                                    dragTilt = CGSize(
                                        width: clampTilt(value.translation.width / 88),
                                        height: clampTilt(value.translation.height / 58)
                                    )
                                }
                                .onEnded { _ in
                                    withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                                        isDraggingCard = false
                                        dragTilt = .zero
                                    }
                                }
                        )
                        .accessibilityLabel(Text("settings.gyro.preview_a11y"))
                        .accessibilityHint(Text("settings.gyro.preview_hint"))
                }

                Text("settings.gyro.preview_hint")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private var previewCardView: some View {
        if let previewCard {
            RemoteCardImage(card: previewCard, variant: .w640, cornerRadius: 13, showsRing: false)
        } else {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#193954"), Color(hex: "#0D1B2A")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .aspectRatio(CardAspect.ratio, contentMode: .fit)
        }
    }

    // MARK: - Sliders

    private var sensitivitySection: some View {
        SettingsSection(
            title: "settings.gyro.section.sensitivity",
            footer: "settings.gyro.sensitivity.footer"
        ) {
            GyroSliderRow(
                title: String(localized: "settings.gyro.horizontal_angle"),
                valueText: formatDegrees(config.horizontalAngle),
                value: $horizontalAngle,
                range: MotionTiltConfig.horizontalAngleRange,
                step: 1,
                lowLabel: String(localized: "settings.gyro.label.sensitive"),
                highLabel: String(localized: "settings.gyro.label.steady")
            )

            SettingsDivider(leadingInset: 14)

            GyroSliderRow(
                title: String(localized: "settings.gyro.vertical_angle"),
                valueText: formatDegrees(config.verticalAngle),
                value: $verticalAngle,
                range: MotionTiltConfig.verticalAngleRange,
                step: 1,
                lowLabel: String(localized: "settings.gyro.label.sensitive"),
                highLabel: String(localized: "settings.gyro.label.steady")
            )
        }
    }

    private var responseSection: some View {
        SettingsSection(
            title: "settings.gyro.section.response",
            footer: "settings.gyro.response.footer"
        ) {
            GyroSliderRow(
                title: String(localized: "settings.gyro.damping"),
                valueText: "\(Int(round(config.timeConstantMs))) ms",
                value: $timeConstantMs,
                range: MotionTiltConfig.timeConstantMsRange,
                step: 5,
                lowLabel: String(localized: "settings.gyro.label.snappy"),
                highLabel: String(localized: "settings.gyro.label.smooth")
            )

            SettingsDivider(leadingInset: 14)

            GyroSliderRow(
                title: String(localized: "settings.gyro.max_tilt_y"),
                valueText: formatDegrees(config.maxTiltY),
                value: $maxTiltY,
                range: MotionTiltConfig.maxTiltRange,
                step: 0.5,
                lowLabel: String(localized: "settings.gyro.label.subtle"),
                highLabel: String(localized: "settings.gyro.label.strong"),
                onEditingChanged: { editing in
                    previewAxis(editing ? CGSize(width: 0.95, height: 0) : nil)
                }
            )

            SettingsDivider(leadingInset: 14)

            GyroSliderRow(
                title: String(localized: "settings.gyro.max_tilt_x"),
                valueText: formatDegrees(config.maxTiltX),
                value: $maxTiltX,
                range: MotionTiltConfig.maxTiltRange,
                step: 0.5,
                lowLabel: String(localized: "settings.gyro.label.subtle"),
                highLabel: String(localized: "settings.gyro.label.strong"),
                onEditingChanged: { editing in
                    previewAxis(editing ? CGSize(width: 0, height: 0.95) : nil)
                }
            )
        }
    }

    private var resetSection: some View {
        let isDefault = config.isDefault
        return SettingsSection(title: nil) {
            Button {
                let d = MotionTiltConfig.default
                withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                    horizontalAngle = d.horizontalAngle
                    verticalAngle = d.verticalAngle
                    timeConstantMs = d.timeConstantMs
                    maxTiltY = d.maxTiltY
                    maxTiltX = d.maxTiltX
                }
                Haptics.notify(.success)
                app.showToast(String(localized: "settings.gyro.reset_toast"), symbol: "arrow.counterclockwise")
            } label: {
                SettingsRowContent(
                    icon: "arrow.counterclockwise",
                    iconTint: isDefault ? Theme.textTertiary : Theme.accent,
                    title: String(localized: "settings.gyro.reset"),
                    titleColor: isDefault ? Theme.textTertiary : Theme.accent
                )
            }
            .buttonStyle(SettingsRowButtonStyle())
            .disabled(isDefault)
        }
    }

    private func previewAxis(_ target: CGSize?) {
        guard !reduceMotion else { return }
        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            sliderPreviewTilt = target
        }
    }

    private func formatDegrees(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 0.05 {
            return "\(Int(rounded.rounded()))°"
        }
        return String(format: "%.1f°", rounded)
    }
}

private struct GyroSliderRow: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let lowLabel: String
    let highLabel: String
    var onEditingChanged: ((Bool) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: title)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                Text(verbatim: valueText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
            }

            Slider(
                value: $value,
                in: range,
                step: step,
                onEditingChanged: { editing in
                    if editing { Haptics.selection() }
                    onEditingChanged?(editing)
                }
            )
            .tint(Theme.accentFill)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: valueText))

            HStack {
                Text(verbatim: lowLabel)
                Spacer()
                Text(verbatim: highLabel)
            }
            .font(.caption2)
            .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
