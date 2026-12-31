import SwiftUI
import UIKit

// MARK: - About Screen

struct AboutView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var loveCount = 0
    @State private var showingWhatsNew = false
    @State private var showingOnboarding = false
    @State private var copiedDiagnostics = false

    private var catalogCount: Int {
        app.catalogStore.catalog?.count ?? 13_194
    }

    private var dataDate: String {
        app.catalogStore.catalog?.dataDate ?? "-"
    }

    private var diagnosticsString: String {
        let device = UIDevice.current
        return "CardAtlas \(AppVersion.display) · \(catalogCount) cards (\(dataDate)) · \(device.systemName) \(device.systemVersion) (\(device.model))"
    }

    var body: some View {
        SettingsPageScrollContainer(spacing: 22, bottomPadding: 34) {
            AboutHeroCard(
                diagnosticsString: diagnosticsString,
                catalogCount: catalogCount,
                dataDate: dataDate
            )

            overviewSection
            releaseSection
            capabilitiesSection
            connectSection
            sourcesSection
            creditsSection
            legalSection
            footerView
        }
        .navigationTitle("about.nav_title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showingWhatsNew) {
            WhatsNewSheet(catalogCount: catalogCount)
        }
        .fullScreenCover(isPresented: $showingOnboarding) {
            OnboardingView(dataDate: app.catalogStore.catalog?.dataDate ?? "") {
                showingOnboarding = false
            }
        }
    }

    // MARK: - Overview

    private var overviewSection: some View {
        SettingsSection(title: "about.section.overview", contentPadding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("about.overview.primary")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)

                Text("about.overview.secondary")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Release

    private var releaseSection: some View {
        SettingsSection(title: "about.section.release") {
            Button {
                Haptics.impact(.light, intensity: 0.6)
                showingWhatsNew = true
            } label: {
                SettingsRowContent(
                    icon: "sparkles",
                    iconTint: .indigo,
                    title: String(localized: "about.whats_new.title")
                ) {
                    HStack(spacing: 8) {
                        Text(verbatim: "v\(AppVersion.short)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.accentSoft, in: Capsule())
                        SettingsChevron()
                    }
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
            .accessibilityIdentifier("aboutWhatsNewEntry")

            SettingsDivider()

            Button {
                Haptics.selection()
                showingOnboarding = true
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

            SettingsDivider()

            Button {
                UIPasteboard.general.string = diagnosticsString
                Haptics.impact(.light, intensity: 0.7)
                withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                    copiedDiagnostics = true
                }
            } label: {
                SettingsRowContent(
                    icon: copiedDiagnostics ? "checkmark.circle.fill" : "cpu.fill",
                    iconTint: copiedDiagnostics ? .green : .blue,
                    title: String(localized: "about.copy_system_info"),
                    subtitle: String(localized: "about.release.diagnostics_hint")
                ) {
                    if copiedDiagnostics {
                        Text("about.copied")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    } else {
                        SettingsChevron(systemImage: "doc.on.doc")
                    }
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
            .task(id: copiedDiagnostics) {
                guard copiedDiagnostics else { return }
                try? await Task.sleep(for: .seconds(1.6))
                guard !Task.isCancelled else { return }
                withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                    copiedDiagnostics = false
                }
            }
        }
    }

    // MARK: - Core Capabilities (2x2 Editorial Grid)

    private var capabilitiesSection: some View {
        let columns = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible(), spacing: 10)]
            : [
                GridItem(.flexible(), spacing: 10, alignment: .center),
                GridItem(.flexible(), spacing: 10, alignment: .center),
            ]

        return VStack(alignment: .leading, spacing: 8) {
            Text("about.section.capabilities")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 6)
                .accessibilityAddTraits(.isHeader)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(CardAtlasCapability.all) { capability in
                    NavigationLink {
                        AboutCapabilityDetailView(capability: capability)
                    } label: {
                        AboutCapabilityTile(capability: capability)
                    }
                    .buttonStyle(CardPressButtonStyle(pressedScale: 0.965))
                }
            }
        }
    }

    // MARK: - Connect

    private var connectSection: some View {
        SettingsSection(title: "about.section.connect") {
            AboutLinkRow(
                title: String(localized: "about.connect.twitter"),
                subtitle: "@st7evechou",
                icon: .asset("symbol.twitter.icon"),
                url: URL(string: "https://twitter.com/st7evechou")!
            )
            SettingsDivider(leadingInset: 58)
            AboutLinkRow(
                title: String(localized: "about.connect.telegram"),
                subtitle: "@st7eve",
                icon: .asset("Telegramicon"),
                url: URL(string: "https://t.me/st7eve")!
            )
            SettingsDivider(leadingInset: 58)
            AboutLinkRow(
                title: String(localized: "about.connect.feedback"),
                subtitle: "zxfccmm@gmail.com",
                icon: .asset("Mail"),
                url: URL(string: "mailto:zxfccmm@gmail.com?subject=Feedback%20for%20CardAtlas")!
            )
        }
    }

    // MARK: - Data Sources

    private var sourcesSection: some View {
        SettingsSection(title: "about.section.source") {
            AboutLinkRow(
                title: CardSource.cardart.displayName,
                subtitle: "cardart.cc/explore",
                icon: .symbol("safari.fill", tint: .indigo),
                url: URL(string: "https://cardart.cc/explore")!
            )
            SettingsDivider(leadingInset: 58)
            AboutLinkRow(
                title: CardSource.cardentify.displayName,
                subtitle: "cards.no2.ac",
                icon: .symbol("creditcard.and.123", tint: .teal),
                url: URL(string: "https://cards.no2.ac/")!
            )
        }
    }

    // MARK: - Credits & References

    private var creditsSection: some View {
        SettingsSection(title: "about.section.credits") {
            VStack(alignment: .leading, spacing: 8) {
                Text("about.gpl.notice")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .tint(Theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            SettingsDivider(leadingInset: 14)

            AboutLinkRow(
                title: "AirCard for iOS",
                subtitle: "missuo · github.com/missuo/aircard-ios",
                icon: .symbol("wallet.pass.fill", tint: Theme.accent),
                url: URL(string: "https://github.com/missuo/aircard-ios")!
            )
            SettingsDivider(leadingInset: 58)
            AboutLinkRow(
                title: "hotd0g",
                subtitle: "Simon Münch (lostfnm) · iOS 15.0 – 27.3 (RC)",
                icon: .symbol("lock.open.fill", tint: .orange),
                url: URL(string: "https://github.com/lostfnm/hotd0g")!
            )
            SettingsDivider(leadingInset: 58)
            AboutLinkRow(
                title: "worse_query",
                subtitle: "Taj C (forcequit) · App Group token technique",
                icon: .symbol("cpu.fill", tint: .blue),
                url: URL(string: "https://github.com/forcequitOS/worse_query")!
            )
            SettingsDivider(leadingInset: 58)
            AboutLinkRow(
                title: "WQ Files",
                subtitle: "kolbicz · Embedded sandbox-access layer",
                icon: .symbol("shippingbox.fill", tint: .teal),
                url: URL(string: "https://github.com/kolbicz/WQFiles")!
            )
            SettingsDivider(leadingInset: 58)
            AboutLinkRow(
                title: "SimLink",
                subtitle: "missuo · Integration & build pipeline reference",
                icon: .symbol("hammer.fill", tint: .indigo),
                url: URL(string: "https://github.com/missuo/SimLink")!
            )
        }
    }

    // MARK: - Legal

    private var legalSection: some View {
        SettingsSection(
            title: "about.section.legal",
            footer: "about.legal.footer"
        ) {
            NavigationLink {
                AboutPrivacyView()
            } label: {
                SettingsRowContent(
                    icon: "hand.raised.fill",
                    iconTint: .blue,
                    title: String(localized: "about.privacy.title")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())

            SettingsDivider()

            NavigationLink {
                AboutCopyrightView(dataDate: dataDate)
            } label: {
                SettingsRowContent(
                    icon: "doc.text.fill",
                    iconTint: .orange,
                    title: String(localized: "about.copyright.title")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
        }
    }

    // MARK: - Footer

    private var footerView: some View {
        VStack(spacing: 6) {
            Button {
                loveCount += 1
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.red)
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : loveCount)
                    Text("about.footer.made_with_love")
                        .foregroundStyle(Theme.textSecondary)
                }
                .font(.footnote)
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: loveCount)

            Text(verbatim: "© 2026 CardAtlas")
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }
}

// MARK: - Brand Hero Card

private struct AboutHeroCard: View {
    let diagnosticsString: String
    let catalogCount: Int
    let dataDate: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric private var logoSize: CGFloat = 84

    @State private var iconTapCount = 0
    @State private var iconWiggling = false
    @State private var copyTrigger = 0
    @State private var copiedVersion = false

    private var versionString: String {
        String(
            format: String(localized: "about.version_format"),
            locale: .current,
            AppVersion.formattedWithBuildType
        )
    }

    var body: some View {
        let clampedLogo = min(logoSize, 108)
        let cornerRadius = clampedLogo * 0.2237

        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Button {
                    iconTapCount += 1
                    guard !reduceMotion else { return }
                    withAnimation(.spring(duration: 0.22, bounce: 0.5)) {
                        iconWiggling = true
                    }
                } label: {
                    Image("CardAtlasLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: clampedLogo, height: clampedLogo)
                        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(.white.opacity(colorScheme == .dark ? 0.18 : 0.45), lineWidth: 0.8)
                        }
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.18), radius: 14, y: 6)
                        .rotationEffect(.degrees(iconWiggling && !reduceMotion ? 7 : 0))
                        .scaleEffect(iconWiggling && !reduceMotion ? 1.04 : 1.0)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                .sensoryFeedback(.impact(flexibility: .soft), trigger: iconTapCount)
                .task(id: iconTapCount) {
                    guard iconTapCount > 0, !reduceMotion else { return }
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(duration: 0.45, bounce: 0.55)) {
                        iconWiggling = false
                    }
                }

                VStack(spacing: 4) {
                    Text("app.name")
                        .font(.title2.bold())
                        .foregroundStyle(Theme.textPrimary)

                    Text("about.subtitle")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                Button {
                    copyVersion()
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: versionString)
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(copiedVersion ? Color.green : Theme.textSecondary)

                        Image(systemName: copiedVersion ? "checkmark.circle.fill" : "doc.on.doc")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(copiedVersion ? Color.green : Theme.textTertiary)
                            .contentTransition(.symbolEffect(.replace))

                        if copiedVersion {
                            Text("about.copied")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        colorScheme == .dark ? Theme.surfaceElevated : Theme.bgStage,
                        in: Capsule()
                    )
                    .overlay {
                        Capsule().strokeBorder(
                            copiedVersion ? Color.green.opacity(0.45) : Theme.cardRing,
                            lineWidth: 0.6
                        )
                    }
                }
                .buttonStyle(ChipPressButtonStyle())
                .contextMenu {
                    Button {
                        copyVersion()
                    } label: {
                        Label("about.copy_version", systemImage: "doc.on.doc")
                    }
                    Button {
                        UIPasteboard.general.string = diagnosticsString
                        copyTrigger += 1
                        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                            copiedVersion = true
                        }
                    } label: {
                        Label("about.copy_system_info", systemImage: "cpu")
                    }
                }
                .accessibilityLabel("\(versionString), \(String(localized: "about.copy_version"))")
                .sensoryFeedback(.success, trigger: copyTrigger)
            }
            .padding(.top, 24)
            .padding(.bottom, 20)
            .padding(.horizontal, 20)

            Rectangle()
                .fill(Theme.separator.opacity(0.85))
                .frame(height: 0.5)
                .accessibilityHidden(true)

            specStrip
                .padding(.vertical, 13)
                .padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Theme.surface
                RadialGradient(
                    colors: [
                        Theme.accent.opacity(colorScheme == .dark ? 0.22 : 0.10),
                        .clear,
                    ],
                    center: UnitPoint(x: 0.5, y: 0.08),
                    startRadius: 10,
                    endRadius: 240
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Theme.cardRingStrong : Theme.separator,
                    lineWidth: 0.6
                )
        }
        .shadow(color: Theme.panelShadow, radius: 14, x: 0, y: 5)
        .task(id: copyTrigger) {
            guard copyTrigger > 0 else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                copiedVersion = false
            }
        }
    }

    @ViewBuilder
    private var specStrip: some View {
        let items: [(value: String, label: String)] = [
            (Formatters.compact(catalogCount), String(localized: "about.stat.cards")),
            ("1536×969", String(localized: "about.stat.resolution")),
            ("2", String(localized: "about.stat.sources")),
            (dataDate, String(localized: "about.stat.updated")),
        ]

        if dynamicTypeSize.isAccessibilitySize {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(items, id: \.label) { item in
                    specCell(value: item.value, label: item.label)
                }
            }
            .padding(.horizontal, 8)
        } else {
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.label) { idx, item in
                    if idx > 0 {
                        Rectangle()
                            .fill(Theme.separator.opacity(0.85))
                            .frame(width: 0.5, height: 28)
                            .accessibilityHidden(true)
                    }
                    specCell(value: item.value, label: item.label)
                }
            }
        }
    }

    private func specCell(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(verbatim: label)
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }

    private func copyVersion() {
        UIPasteboard.general.string = "CardAtlas \(AppVersion.formattedWithBuildType)"
        copyTrigger += 1
        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
            copiedVersion = true
        }
    }
}

// MARK: - Capability Grid Tile

private struct AboutCapabilityTile: View {
    let capability: CardAtlasCapability
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                SettingsIconWell(systemImage: capability.systemImage, tint: capability.tint, size: 36)
                Spacer(minLength: 4)
                SettingsChevron()
                    .padding(.top, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: capability.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text(verbatim: capability.subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(3)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 138, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Theme.cardRing : Theme.separator, lineWidth: 0.6)
        }
        .shadow(color: Theme.panelShadow, radius: 10, x: 0, y: 3)
        .multilineTextAlignment(.leading)
    }
}

// MARK: - External Link Row

private struct AboutLinkRow: View {
    let title: String
    let subtitle: String?
    let icon: SocialAssetBadge.Icon
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                SocialAssetBadge(icon: icon, size: 32)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let subtitle {
                        Text(verbatim: subtitle)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 8)

                SettingsChevron(systemImage: "arrow.up.right")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityAddTraits(.isLink)
    }
}

// MARK: - Capabilities Model & Detail

private struct CardAtlasCapability: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let detail: String
    let highlights: [String]
    let systemImage: String
    let tint: Color

    static var all: [CardAtlasCapability] {
        [
            CardAtlasCapability(
                id: "catalog",
                title: String(localized: "about.cap.catalog.title"),
                subtitle: String(localized: "about.cap.catalog.subtitle"),
                detail: String(localized: "about.cap.catalog.detail"),
                highlights: [
                    String(localized: "about.cap.catalog.h1"),
                    String(localized: "about.cap.catalog.h2"),
                ],
                systemImage: "square.grid.2x2.fill",
                tint: .indigo
            ),
            CardAtlasCapability(
                id: "optics",
                title: String(localized: "about.cap.optics.title"),
                subtitle: String(localized: "about.cap.optics.subtitle"),
                detail: String(localized: "about.cap.optics.detail"),
                highlights: [
                    String(localized: "about.cap.optics.h1"),
                    String(localized: "about.cap.optics.h2"),
                ],
                systemImage: "sparkles",
                tint: .purple
            ),
            CardAtlasCapability(
                id: "wallet",
                title: String(localized: "about.cap.wallet.title"),
                subtitle: String(localized: "about.cap.wallet.subtitle"),
                detail: String(localized: "about.cap.wallet.detail"),
                highlights: [
                    String(localized: "about.cap.wallet.h1"),
                    String(localized: "about.cap.wallet.h2"),
                ],
                systemImage: "creditcard.fill",
                tint: .orange
            ),
            CardAtlasCapability(
                id: "collections",
                title: String(localized: "about.cap.collections.title"),
                subtitle: String(localized: "about.cap.collections.subtitle"),
                detail: String(localized: "about.cap.collections.detail"),
                highlights: [
                    String(localized: "about.cap.collections.h1"),
                    String(localized: "about.cap.collections.h2"),
                ],
                systemImage: "rectangle.stack.fill",
                tint: .teal
            ),
        ]
    }
}

private struct AboutCapabilityDetailView: View {
    let capability: CardAtlasCapability
    @ScaledMetric private var emblemSize: CGFloat = 58

    var body: some View {
        let clamped = min(emblemSize, 74)

        SettingsPageScrollContainer {
            VStack(spacing: 10) {
                SettingsIconWell(systemImage: capability.systemImage, tint: capability.tint, size: clamped)
                    .padding(.bottom, 2)

                Text(verbatim: capability.title)
                    .font(.title2.bold())
                    .foregroundStyle(Theme.textPrimary)

                Text(verbatim: capability.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
            .padding(.bottom, 4)

            SettingsSection(title: "about.section.overview", contentPadding: 16) {
                Text(verbatim: capability.detail)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsSection(title: "about.section.highlights") {
                ForEach(Array(capability.highlights.enumerated()), id: \.offset) { index, highlight in
                    if index > 0 {
                        SettingsDivider(leadingInset: 50)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.body)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(capability.tint)
                            .padding(.top, 1)
                        Text(verbatim: highlight)
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
            }
        }
        .navigationTitle(capability.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Privacy Policy View

private struct AboutPrivacyView: View {
    private struct CommitmentItem: Identifiable {
        let id: Int
        let icon: String
        let tint: Color
        let title: String
        let text: String
    }

    private var commitments: [CommitmentItem] {
        [
            .init(
                id: 1,
                icon: "internaldrive.fill",
                tint: .teal,
                title: String(localized: "about.privacy.item1.title"),
                text: String(localized: "about.privacy.item1.body")
            ),
            .init(
                id: 2,
                icon: "photo.on.rectangle",
                tint: .blue,
                title: String(localized: "about.privacy.item2.title"),
                text: String(localized: "about.privacy.item2.body")
            ),
            .init(
                id: 3,
                icon: "network",
                tint: .indigo,
                title: String(localized: "about.privacy.item3.title"),
                text: String(localized: "about.privacy.item3.body")
            ),
            .init(
                id: 4,
                icon: "hand.raised.fill",
                tint: .green,
                title: String(localized: "about.privacy.item4.title"),
                text: String(localized: "about.privacy.item4.body")
            ),
        ]
    }

    var body: some View {
        SettingsPageScrollContainer {
            VStack(spacing: 10) {
                SettingsIconWell(systemImage: "hand.raised.fill", tint: .blue, size: 58)

                Text("about.privacy.title")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.textPrimary)

                Text("about.privacy.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
            .padding(.bottom, 4)

            SettingsSection(title: nil) {
                ForEach(Array(commitments.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        SettingsDivider(leadingInset: 58)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        SettingsIconWell(systemImage: item.icon, tint: item.tint, size: 32)
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(verbatim: item.text)
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                }
            }
        }
        .navigationTitle("about.privacy.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Copyright Notice View

private struct AboutCopyrightView: View {
    let dataDate: String

    var body: some View {
        SettingsPageScrollContainer {
            SettingsSection(title: nil, contentPadding: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("about.copyright.body")
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        verbatim: String(
                            format: String(localized: "about.copyright.data_date_format"),
                            locale: .current,
                            dataDate
                        )
                    )
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.surfaceMuted, in: Capsule())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            SettingsSection(title: "about.section.source") {
                AboutLinkRow(
                    title: CardSource.cardart.displayName,
                    subtitle: "cardart.cc/explore",
                    icon: .symbol("safari.fill", tint: .indigo),
                    url: URL(string: "https://cardart.cc/explore")!
                )
                SettingsDivider(leadingInset: 58)
                AboutLinkRow(
                    title: CardSource.cardentify.displayName,
                    subtitle: "cards.no2.ac",
                    icon: .symbol("creditcard.and.123", tint: .teal),
                    url: URL(string: "https://cards.no2.ac/")!
                )
            }
        }
        .navigationTitle("about.copyright.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}
