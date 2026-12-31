import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("defaultEffect") private var defaultEffect = CardEffect.gloss.rawValue
    @AppStorage("tiltEnabled") private var tiltEnabled = true
    @AppStorage(MotionTiltConfig.Keys.horizontalAngle) private var tiltHorizontalAngle = MotionTiltConfig.default.horizontalAngle
    @AppStorage(MotionTiltConfig.Keys.verticalAngle) private var tiltVerticalAngle = MotionTiltConfig.default.verticalAngle
    @AppStorage(MotionTiltConfig.Keys.timeConstantMs) private var tiltTimeConstantMs = MotionTiltConfig.default.timeConstantMs
    @AppStorage(MotionTiltConfig.Keys.maxTiltY) private var tiltMaxAngleY = MotionTiltConfig.default.maxTiltY
    @AppStorage(MotionTiltConfig.Keys.maxTiltX) private var tiltMaxAngleX = MotionTiltConfig.default.maxTiltX
    @AppStorage(Haptics.storageKey) private var hapticStrengthRaw = Haptics.defaultStrength.rawValue
    @AppStorage("hasSeenEffectHint") private var hasSeenEffectHint = false

    @State private var cacheStats = ImageDiskCache.Stats(fileCount: 0, bytes: 0)
    @State private var walletStatus: WalletAccessStatus?
    @State private var clearing = false
    @State private var showClearUserData = false
    @State private var showOnboarding = false
    @State private var showWhatsNew = false
    @State private var didSyncHapticStrength = false

    private var previewCard: Card? {
        guard let featured = app.catalogStore.catalog?.featuredCards, !featured.isEmpty else {
            return nil
        }
        // Prefer a darker featured artwork so Gloss / Holo / Metal specular bands read vividly.
        return featured.first { AmbientTint.isDarkCard($0.dominantColorHex) } ?? featured.first
    }

    private var isUpdatingCatalog: Bool {
        app.catalogStore.updateStatus == .checking || app.catalogStore.updateStatus == .downloading
    }

    var body: some View {
        SettingsPageScrollContainer {
            appearanceSection
            walletSection
            browsingSection
            storageSection
            dataSection
            localLibrarySection
            aboutSection
        }
        .navigationTitle("settings.nav_title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            if !didSyncHapticStrength {
                didSyncHapticStrength = true
                if UserDefaults.standard.string(forKey: Haptics.storageKey) == nil {
                    let migrated = Haptics.strength
                    hapticStrengthRaw = migrated.rawValue
                    Haptics.syncLegacyFlag(for: migrated)
                }
            }
            cacheStats = await ImagePipeline.shared.cacheStats()
            walletStatus = await WalletSkinEngine.shared.accessStatus()
        }
        .confirmationDialog("settings.clear_dialog.title", isPresented: $showClearUserData, titleVisibility: .visible) {
            Button("settings.data.clear_all", role: .destructive) {
                app.userData.clearAllUserData()
                Haptics.notify(.warning)
                app.showToast(String(localized: "toast.local_data_cleared"), symbol: "trash", isDestructive: true)
            }
        } message: {
            Text("settings.clear_dialog.message")
        }
        .sheet(isPresented: $showWhatsNew) {
            WhatsNewSheet(catalogCount: app.catalogStore.catalog?.count ?? 13_194)
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView(dataDate: app.catalogStore.catalog?.dataDate ?? "") {
                showOnboarding = false
            }
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        SettingsSection(title: "settings.section.appearance") {
            AppearanceThemePicker(selection: $appearance)
        }
    }

    // MARK: - Apple Wallet Skinning

    private var walletSection: some View {
        let ready = walletStatus?.isReady == true
        return SettingsSection(
            title: "settings.section.wallet",
            footer: "settings.wallet.footer"
        ) {
            Button {
                Haptics.selection()
                app.router.push(.walletCards)
            } label: {
                SettingsRowContent(
                    icon: "wallet.pass.fill",
                    iconTint: Theme.accent,
                    title: String(localized: "wallet.cards.nav_title"),
                    subtitle: String(localized: "settings.wallet.cards_subtitle")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
            .accessibilityIdentifier("settingsWalletCardsEntry")

            SettingsDivider()

            Button {
                Haptics.selection()
                app.router.push(.walletAccess)
            } label: {
                SettingsRowContent(
                    icon: ready ? "checkmark.shield.fill" : "exclamationmark.shield.fill",
                    iconTint: ready ? .green : .orange,
                    title: String(localized: "wallet.access.nav_title"),
                    subtitle: walletStatus?.summary ?? String(localized: "wallet.status.checking")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
            .accessibilityIdentifier("settingsWalletAccessEntry")
        }
    }

    // MARK: - Browsing

    private var browsingSection: some View {
        SettingsSection(title: "settings.section.browsing") {
            OpticalEffectPreviewStage(selectedEffectRaw: $defaultEffect, sampleCard: previewCard)

            SettingsDivider(leadingInset: 14)

            Toggle(isOn: $tiltEnabled.animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion))) {
                HStack(spacing: 12) {
                    SettingsIconWell(systemImage: "gyroscope", tint: .indigo)
                    Text("settings.browsing.tilt")
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accentFill)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 50)

            if tiltEnabled {
                SettingsDivider()

                Button {
                    app.router.push(.gyroscopeSettings)
                } label: {
                    let isDefault = MotionTiltConfig(
                        horizontalAngle: tiltHorizontalAngle,
                        verticalAngle: tiltVerticalAngle,
                        timeConstantMs: tiltTimeConstantMs,
                        maxTiltY: tiltMaxAngleY,
                        maxTiltX: tiltMaxAngleX
                    ).isDefault
                    SettingsRowContent(
                        icon: "slider.horizontal.3",
                        iconTint: .indigo,
                        title: String(localized: "settings.browsing.gyro_tuning")
                    ) {
                        HStack(spacing: 6) {
                            Text(isDefault ? "settings.gyro.state.default" : "settings.gyro.state.custom")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(isDefault ? Theme.textTertiary : Theme.accent)
                            SettingsChevron()
                        }
                    }
                }
                .buttonStyle(SettingsRowButtonStyle())
                .accessibilityIdentifier("settingsGyroTuningEntry")
            }

            SettingsDivider()

            homeScrollAxisRow

            SettingsDivider()

            hapticStrengthRow

            SettingsDivider()

            Button {
                hasSeenEffectHint = false
                Haptics.notify(.success)
                app.showToast(String(localized: "toast.effect_hint_reset"), symbol: "sparkles")
            } label: {
                SettingsRowContent(
                    icon: "sparkles",
                    iconTint: .purple,
                    title: String(localized: "settings.browsing.reset_effect_hint")
                ) {
                    SettingsChevron(systemImage: "arrow.counterclockwise")
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
        }
    }

    @ViewBuilder
    private var homeScrollAxisRow: some View {
        let binding = Binding<HomeScrollAxis>(
            get: { app.homeScrollAxis },
            set: { newValue in
                guard newValue != app.homeScrollAxis else { return }
                app.setHomeScrollAxis(newValue)
                Haptics.selection()
            }
        )
        let picker = SettingsSegmentedControl(
            options: HomeScrollAxis.allCases,
            selection: binding,
            label: { $0.shortLabel },
            accessibilityTitle: String(localized: "settings.browsing.home_axis"),
            compact: true
        )

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    SettingsIconWell(systemImage: app.homeScrollAxis.symbol, tint: .teal)
                    Text("settings.browsing.home_axis")
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                }
                picker
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        } else {
            HStack(spacing: 12) {
                SettingsIconWell(systemImage: app.homeScrollAxis.symbol, tint: .teal)
                Text("settings.browsing.home_axis")
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 8)
                picker
                    .frame(width: 132)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 50)
        }
    }

    private var hapticStrengthRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SettingsIconWell(systemImage: "iphone.radiowaves.left.and.right", tint: .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("settings.browsing.haptics")
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                    Text("settings.browsing.haptics_hint")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
            }

            SettingsSegmentedControl(
                options: HapticStrength.allCases,
                selection: hapticStrengthBinding,
                label: { $0.label },
                accessibilityTitle: String(localized: "settings.browsing.haptics_a11y"),
                compact: true
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var hapticStrengthBinding: Binding<HapticStrength> {
        Binding(
            get: { HapticStrength(rawValue: hapticStrengthRaw) ?? Haptics.defaultStrength },
            set: { newValue in
                guard newValue.rawValue != hapticStrengthRaw else { return }
                hapticStrengthRaw = newValue.rawValue
                Haptics.syncLegacyFlag(for: newValue)
                Haptics.preview(level: newValue)
            }
        )
    }

    // MARK: - Storage

    private var storageSection: some View {
        let limitBytes = ImagePipeline.shared.disk.limitBytes
        let limitText = ByteCountFormatter.string(fromByteCount: limitBytes, countStyle: .binary)
        let ratio = limitBytes > 0 ? Double(cacheStats.bytes) / Double(limitBytes) : 0
        let barFraction: Double = cacheStats.bytes > 0 ? min(max(ratio, 0.025), 1.0) : 0
        let barColor: Color = ratio > 0.85 ? Theme.danger : Theme.accentFill

        return SettingsSection(
            title: "settings.section.storage",
            footer: "settings.storage.note"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    SettingsIconWell(systemImage: "photo.stack", tint: .blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings.storage.image_cache")
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                        Text(
                            verbatim: String(
                                format: String(localized: "settings.storage.file_count_format"),
                                locale: .current,
                                cacheStats.fileCount
                            )
                        )
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .contentTransition(.numericText())
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(verbatim: Formatters.bytes(cacheStats.bytes))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.textPrimary)
                            .contentTransition(.numericText())
                        Text(
                            verbatim: String(
                                format: String(localized: "settings.storage.limit_format"),
                                locale: .current,
                                limitText
                            )
                        )
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                    }
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Theme.surfaceMuted)
                        Capsule()
                            .fill(barColor)
                            .frame(width: geo.size.width * barFraction)
                    }
                }
                .frame(height: 6)
                .padding(.leading, 42)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            SettingsDivider()

            Button {
                Task { @MainActor in
                    clearing = true
                    await ImagePipeline.shared.clearDiskCache()
                    await ImagePipeline.shared.clearMemoryCache()
                    let stats = await ImagePipeline.shared.cacheStats()
                    withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                        cacheStats = stats
                    }
                    clearing = false
                    Haptics.notify(.success)
                    app.showToast(String(localized: "toast.cache_cleared"), symbol: "checkmark.circle.fill")
                }
            } label: {
                SettingsRowContent(
                    icon: "trash",
                    iconTint: cacheStats.bytes > 0 ? Theme.accent : Theme.textTertiary,
                    title: String(localized: clearing ? "settings.storage.clearing" : "settings.storage.clear_cache"),
                    titleColor: clearing ? Theme.textTertiary : Theme.accent,
                    isLoading: clearing
                )
            }
            .buttonStyle(SettingsRowButtonStyle())
            .disabled(clearing)
        }
    }

    // MARK: - Catalog Data

    private var dataSection: some View {
        let srcLabel = String(
            localized: app.catalogStore.source == .remote
                ? "settings.data.source_remote"
                : "settings.data.source_bundled"
        )
        let catalogSummary = String(
            format: String(localized: "settings.data.catalog_summary_format"),
            locale: .current,
            app.catalogStore.catalog?.count ?? 0,
            srcLabel,
            app.catalogStore.catalog?.dataDate ?? "-"
        )

        return SettingsSection(title: "settings.section.data") {
            SettingsRowContent(
                icon: "square.stack.3d.up",
                iconTint: Theme.accent,
                title: String(localized: "settings.data.catalog"),
                subtitle: catalogSummary
            ) {
                Text(verbatim: srcLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(app.catalogStore.source == .remote ? Theme.accent : Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        app.catalogStore.source == .remote ? Theme.accentSoft : Theme.surfaceMuted,
                        in: Capsule()
                    )
            }

            SettingsDivider()

            Button {
                Task { @MainActor in
                    let status = await app.catalogStore.checkForUpdates(manual: true)
                    switch status {
                    case .updated(let count):
                        app.catalogDidLoad()
                        Haptics.notify(.success)
                        app.showToast(
                            String(
                                format: String(localized: "toast.catalog_updated_format"),
                                locale: .current,
                                Formatters.compact(count)
                            ),
                            symbol: "checkmark.circle.fill"
                        )
                    case .upToDate:
                        Haptics.selection()
                        app.showToast(String(localized: "toast.catalog_up_to_date"), symbol: "checkmark.circle")
                    case .failed(let msg):
                        Haptics.notify(.error)
                        app.showToast(msg, symbol: "exclamationmark.triangle", isDestructive: true)
                    default:
                        break
                    }
                }
            } label: {
                SettingsRowContent(
                    icon: "arrow.triangle.2.circlepath",
                    iconTint: .teal,
                    title: catalogUpdateButtonTitle,
                    titleColor: isUpdatingCatalog ? Theme.textTertiary : Theme.accent,
                    isLoading: isUpdatingCatalog
                ) {
                    if let checked = app.catalogStore.lastCheckedAt {
                        Text(Formatters.date(checked))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
            .disabled(isUpdatingCatalog)

            if app.catalogStore.source == .remote {
                SettingsDivider()

                Button {
                    Task { @MainActor in
                        await app.catalogStore.resetToBundled()
                        app.catalogDidLoad()
                        Haptics.notify(.success)
                        app.showToast(String(localized: "toast.catalog_restored"), symbol: "arrow.counterclockwise")
                    }
                } label: {
                    SettingsRowContent(
                        icon: "arrow.uturn.backward",
                        iconTint: .secondary,
                        title: String(localized: "settings.data.restore_bundled")
                    )
                }
                .buttonStyle(SettingsRowButtonStyle())
            }
        }
    }

    // MARK: - Local Library & Reset

    private var localLibrarySection: some View {
        SettingsSection(title: "settings.data.section_local") {
            HStack(spacing: 0) {
                localStatCell(
                    label: String(localized: "favorites.segment.favorites"),
                    count: app.userData.favorites.count
                )
                statVerticalDivider
                localStatCell(
                    label: String(localized: "favorites.segment.albums"),
                    count: app.userData.albums.count
                )
                statVerticalDivider
                localStatCell(
                    label: String(localized: "favorites.segment.history"),
                    count: app.userData.history.count
                )
            }
            .padding(.vertical, 12)

            SettingsDivider(leadingInset: 14)

            Button {
                app.userData.clearHistory()
                Haptics.impact(.light, intensity: 0.7)
                app.showToast(String(localized: "toast.history_cleared"), symbol: "trash")
            } label: {
                SettingsRowContent(
                    icon: "clock.arrow.circlepath",
                    iconTint: .secondary,
                    title: String(localized: "settings.data.clear_history")
                )
            }
            .buttonStyle(SettingsRowButtonStyle())

            SettingsDivider()

            Button(role: .destructive) {
                showClearUserData = true
            } label: {
                SettingsRowContent(
                    icon: "trash.fill",
                    iconTint: Theme.danger,
                    title: String(localized: "settings.data.clear_all"),
                    titleColor: Theme.danger
                )
            }
            .buttonStyle(SettingsRowButtonStyle())
        }
    }

    private func localStatCell(label: String, count: Int) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: "\(count)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.numericText())
            Text(verbatim: label)
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var statVerticalDivider: some View {
        Rectangle()
            .fill(Theme.separator.opacity(0.85))
            .frame(width: 0.5, height: 26)
            .accessibilityHidden(true)
    }

    // MARK: - About

    private var aboutSection: some View {
        SettingsSection(title: "settings.section.about") {
            Button {
                app.router.push(.about)
            } label: {
                HStack(spacing: 12) {
                    Image("CardAtlasLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                        .clipShape(.rect(cornerRadius: 40 * 0.2237, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 40 * 0.2237, style: .continuous)
                                .strokeBorder(.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.5)
                        }
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings.about.entry")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("settings.about.entry_subtitle")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Text(verbatim: "v\(AppVersion.short)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.accentSoft, in: Capsule())

                    SettingsChevron()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(.rect)
            }
            .buttonStyle(SettingsRowButtonStyle())
            .accessibilityIdentifier("settingsAboutEntry")

            SettingsDivider(leadingInset: 66)

            Button {
                Haptics.impact(.light, intensity: 0.6)
                showWhatsNew = true
            } label: {
                SettingsRowContent(
                    icon: "sparkles",
                    iconTint: .indigo,
                    title: String(localized: "about.whats_new.title")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
            .accessibilityIdentifier("settingsWhatsNewEntry")

            SettingsDivider()

            Button {
                Haptics.selection()
                showOnboarding = true
            } label: {
                SettingsRowContent(
                    icon: "hand.wave.fill",
                    iconTint: .teal,
                    title: String(localized: "settings.about.replay_onboarding")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
        }
    }

    private var catalogUpdateButtonTitle: String {
        switch app.catalogStore.updateStatus {
        case .checking: String(localized: "settings.data.checking")
        case .downloading: String(localized: "settings.data.downloading")
        default: String(localized: "settings.data.check_updates")
        }
    }
}
