import SwiftUI
import UniformTypeIdentifiers

/// Access status, inline route segmented control, relay folder picker, backups,
/// diagnostics log, and open-source notices styled to match `SettingsView` & `AboutView`.
struct WalletAccessView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var status: WalletAccessStatus?
    @State private var backupSummary: WalletBackupSummary?
    @State private var selectedRoute: WalletAccessRoute = .auto
    @State private var showFolderPicker = false
    @State private var showResetConfirm = false
    @State private var copiedDiagnostics = false
    @State private var isRefreshing = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    private var isReady: Bool {
        status?.isReady == true
    }

    var body: some View {
        SettingsPageScrollContainer(bottomPadding: 112) {
            statusHeroCard
            routeSection
            storageAndLogsSection
            creditsSection
        }
        .navigationTitle("wallet.access.nav_title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await refresh() }
        .task { await refresh() }
        .confirmationDialog("wallet.access.reset_confirm_title", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("wallet.access.reset", role: .destructive) {
                Haptics.impact(.medium, intensity: 0.7)
                Task {
                    await WalletSkinEngine.shared.resetAccessState()
                    await refresh()
                    Haptics.notify(.success)
                    app.showToast(String(localized: "wallet.access.reset_done"), symbol: "checkmark.circle.fill")
                }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("wallet.access.reset_confirm_message")
        }
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleFolderPick(result)
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("common.ok", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    // MARK: - Status Hero Card (matches AboutHeroCard & SettingsView local stats)

    private var statusHeroCard: some View {
        let hasFailure = !isReady && status?.hasHotdogConnectionFailure == true
        let tint: Color = isReady ? .green : (hasFailure ? .red : .orange)
        let heroSubtitle: String = {
            if !isReady, let status {
                if status.hasHotdogSignatureMismatch {
                    return String(localized: "wallet.status.hotdog_signature_hint")
                }
                if status.hasHotdogConnectionFailure {
                    return String(localized: "wallet.status.hotdog_failed_hint")
                }
            }
            return status?.carrierDescription ?? ""
        }()

        return VStack(spacing: 0) {
            VStack(spacing: 10) {
                SettingsIconWell(
                    systemImage: isReady ? "checkmark.shield.fill" : (hasFailure ? "xmark.shield.fill" : "exclamationmark.shield.fill"),
                    tint: tint,
                    size: 56
                )
                .contentTransition(.symbolEffect(.replace))

                VStack(spacing: 4) {
                    Text(status?.summary ?? String(localized: "wallet.status.checking"))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)

                    Text(heroSubtitle)
                        .font(.footnote)
                        .foregroundStyle(hasFailure ? tint : Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Button {
                        Haptics.impact(.light, intensity: 0.6)
                        showFolderPicker = true
                    } label: {
                        Label("wallet.access.choose_relay_short", systemImage: "folder.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isReady ? Theme.textPrimary : Theme.onAccentFill)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(isReady ? Theme.surfaceMuted : Theme.accentFill, in: Capsule())
                    }
                    .buttonStyle(ChipPressButtonStyle())

                    Button {
                        Haptics.impact(.soft, intensity: 0.55)
                        Task { await refresh() }
                    } label: {
                        HStack(spacing: 5) {
                            if isRefreshing {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("common.retry")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(Theme.accentSoft, in: Capsule())
                    }
                    .buttonStyle(ChipPressButtonStyle())
                    .disabled(isRefreshing)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 18)
            .padding(.top, 20)
            .padding(.bottom, 16)

            SettingsDivider(leadingInset: 0)

            HStack(spacing: 0) {
                heroStatCell(label: "worse_query", value: shortWQState)
                statVerticalDivider
                heroStatCell(label: "hotd0g", value: shortHotdogState)
                statVerticalDivider
                heroStatCell(
                    label: String(localized: "wallet.access.backups_short"),
                    value: "\(backupSummary?.unitCount ?? 0)"
                )
            }
            .padding(.vertical, 12)
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
        .shadow(color: Theme.panelShadow, radius: 10, x: 0, y: 3)
    }

    private func heroStatCell(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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

    // MARK: - Route & Access Config

    private var routeSection: some View {
        SettingsSection(
            title: "wallet.access.section_access",
            footer: "wallet.access.section_access_footer"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    SettingsIconWell(systemImage: "arrow.triangle.branch", tint: .teal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("wallet.access.route")
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                        Text(selectedRoute.detail)
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer(minLength: 0)
                }

                SettingsSegmentedControl(
                    options: WalletAccessRoute.allCases,
                    selection: routeBinding,
                    label: { route in
                        switch route {
                        case .auto: String(localized: "wallet.route.auto_short")
                        case .preferHotdog: "hotd0g"
                        case .worseQueryOnly: "WQ"
                        }
                    },
                    accessibilityTitle: String(localized: "wallet.access.route"),
                    compact: true
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            SettingsDivider()

            SettingsRowContent(
                icon: "cpu",
                iconTint: .blue,
                title: "App Group",
                subtitle: status?.appGroup.map { "\(worseQueryText)\n\($0)" } ?? worseQueryText
            )

            SettingsDivider()

            SettingsRowContent(
                icon: status?.hasHotdogConnectionFailure == true ? "exclamationmark.triangle.fill" : "info.circle",
                iconTint: status?.hasHotdogConnectionFailure == true ? .red : .indigo,
                title: String(localized: "wallet.access.hotdog_status"),
                subtitle: status?.hotdogStatus ?? String(localized: "wallet.status.checking")
            )

            SettingsDivider()

            Button {
                Haptics.impact(.light, intensity: 0.6)
                showFolderPicker = true
            } label: {
                SettingsRowContent(
                    icon: "folder.badge.plus",
                    iconTint: Theme.accent,
                    title: String(localized: "wallet.access.choose_relay"),
                    subtitle: String(localized: "wallet.access.choose_relay_subtitle")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())

            SettingsDivider()

            Button {
                showResetConfirm = true
            } label: {
                SettingsRowContent(
                    icon: "arrow.counterclockwise",
                    iconTint: .orange,
                    title: String(localized: "wallet.access.reset"),
                    subtitle: String(localized: "wallet.access.reset_subtitle"),
                    titleColor: .orange
                )
            }
            .buttonStyle(SettingsRowButtonStyle())
        }
    }

    // MARK: - Backups & Diagnostics

    private var storageAndLogsSection: some View {
        SettingsSection(
            title: "wallet.access.section_diagnostics",
            footer: "wallet.access.section_diagnostics_footer"
        ) {
            SettingsRowContent(
                icon: "externaldrive.fill.badge.timemachine",
                iconTint: .purple,
                title: String(localized: "wallet.access.backups"),
                subtitle: backupSubtitle
            ) {
                Text(verbatim: "\(backupSummary?.fileCount ?? 0)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.surfaceMuted, in: Capsule())
            }

            SettingsDivider()

            NavigationLink {
                WalletAccessLogView()
            } label: {
                SettingsRowContent(
                    icon: "doc.text.magnifyingglass",
                    iconTint: .secondary,
                    title: String(localized: "wallet.access.log")
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())

            SettingsDivider()

            Button {
                Task { await copyDiagnostics() }
            } label: {
                SettingsRowContent(
                    icon: copiedDiagnostics ? "checkmark.circle.fill" : "doc.on.doc",
                    iconTint: copiedDiagnostics ? .green : Theme.accent,
                    title: String(localized: "wallet.access.copy_diagnostics")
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
        }
    }

    // MARK: - Open Source Credits

    private var creditsSection: some View {
        SettingsSection(title: "wallet.access.section_credits") {
            VStack(alignment: .leading, spacing: 6) {
                Text("about.gpl.notice")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2.5)
                    .tint(Theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            SettingsDivider(leadingInset: 14)

            Button {
                Haptics.selection()
                app.router.push(.about)
            } label: {
                SettingsRowContent(
                    icon: "heart.text.square.fill",
                    iconTint: .teal,
                    title: String(localized: "wallet.access.view_all_credits"),
                    subtitle: "AirCard · hotd0g · worse_query · WQ Files · SimLink"
                ) {
                    SettingsChevron()
                }
            }
            .buttonStyle(SettingsRowButtonStyle())
        }
    }

    // MARK: - Helpers

    private var routeBinding: Binding<WalletAccessRoute> {
        Binding(
            get: { selectedRoute },
            set: { newRoute in
                guard newRoute != selectedRoute else { return }
                Haptics.selection()
                selectedRoute = newRoute
                Task {
                    await WalletSkinEngine.shared.setAccessRoute(newRoute)
                    await refresh()
                }
            }
        )
    }

    private var shortWQState: String {
        guard let status else { return "…" }
        if status.isSimulated { return "Mock" }
        if status.directAccess { return "Direct" }
        return status.worseQueryAvailable ? String(localized: "wallet.status.available") : String(localized: "wallet.status.unavailable")
    }

    private var shortHotdogState: String {
        guard let status else { return "…" }
        if status.isSimulated { return "Mock" }
        if status.directAccess { return "Direct" }
        if status.hasHotdogSignatureMismatch {
            return String(localized: "wallet.status.signature_mismatch_short")
        }
        if status.hasHotdogConnectionFailure {
            return String(localized: "wallet.status.failed_short")
        }
        switch status.hotdogCarrierState {
        case 2: return String(localized: "wallet.status.carrier_ready")
        case 1: return String(localized: "wallet.status.carrier_unchecked")
        default: return String(localized: "wallet.status.carrier_needs_relay_short")
        }
    }

    private var worseQueryText: String {
        guard let status else { return String(localized: "wallet.status.checking") }
        if status.isSimulated { return "Mock (Simulator)" }
        if status.directAccess { return String(localized: "wallet.status.carrier_not_needed") }
        if status.worseQueryAvailable { return String(localized: "wallet.status.available") }
        if !status.worseQuerySupportedOS { return String(localized: "wallet.status.wq_unsupported_os") }
        if status.appGroup == nil { return String(localized: "wallet.status.wq_no_group") }
        return String(localized: "wallet.status.unavailable")
    }

    private var backupSubtitle: String {
        guard let summary = backupSummary else { return String(localized: "wallet.status.checking") }
        if summary.unitCount > 0 {
            return String(format: String(localized: "wallet.access.backups_format"), locale: .current, summary.unitCount, summary.fileCount, summary.pathDescription)
        }
        return "\(String(localized: "wallet.access.backups_empty"))\n\(summary.pathDescription)"
    }

    private func refresh() async {
        isRefreshing = true
        let engine = WalletSkinEngine.shared
        let fetched = await engine.accessStatus()
        let backups = await engine.backupSummary()
        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            status = fetched
            selectedRoute = fetched.route
            backupSummary = backups
        }
        isRefreshing = false
    }

    private func handleFolderPick(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        Task {
            let accepted = await WalletSkinEngine.shared.setCarrierFolder(url)
            if accepted {
                Haptics.notify(.success)
                await refresh()
                alertTitle = String(localized: "wallet.access.relay_saved")
                alertMessage = String(localized: "wallet.access.relay_saved_message")
            } else {
                Haptics.notify(.warning)
                alertTitle = String(localized: "wallet.access.relay_invalid")
                alertMessage = String(localized: "wallet.access.relay_invalid_message")
            }
            showAlert = true
        }
    }

    private func copyDiagnostics() async {
        let log = await WalletSkinEngine.shared.accessLog()
        var lines: [String] = [
            "CardAtlas Wallet Diagnostics",
            "Date: \(ISO8601DateFormatter().string(from: Date()))",
            "App: \(AppVersion.display)",
            "iOS: \(UIDevice.current.systemVersion)",
        ]
        if let status {
            lines.append("Access Mode: \(status.summary)")
            lines.append("worse_query available: \(status.worseQueryAvailable)")
            lines.append("worse_query supported OS: \(status.worseQuerySupportedOS)")
            lines.append("App Group: \(status.appGroup ?? "none")")
            lines.append("hotd0g carrier: \(status.carrierDescription)")
            lines.append("hotd0g status: \(status.hotdogStatus)")
            lines.append("Access Route: \(status.route.rawValue)")
        }
        if let summary = backupSummary {
            lines.append("Card backups: \(summary.unitCount) set(s), \(summary.fileCount) file(s)")
        }
        lines.append("")
        lines.append("— Access log (tail) —")
        lines.append(String(log.suffix(6000)))
        UIPasteboard.general.string = lines.joined(separator: "\n")
        Haptics.notify(.success)
        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
            copiedDiagnostics = true
        }
        app.showToast(String(localized: "wallet.access.diagnostics_copied"), symbol: "doc.on.doc")
        try? await Task.sleep(for: .seconds(1.6))
        guard !Task.isCancelled else { return }
        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
            copiedDiagnostics = false
        }
    }
}

private struct WalletAccessLogView: View {
    @Environment(AppModel.self) private var app
    @State private var logText = ""

    var body: some View {
        ScrollView {
            Text(logText.isEmpty ? String(localized: "wallet.access.log_empty") : logText)
                .font(.caption.monospaced())
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(16)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                .padding(Theme.pageMargin)
        }
        .softTopNavigationEdge()
        .background(Theme.bgBase.ignoresSafeArea())
        .navigationTitle("wallet.access.log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = logText
                    Haptics.notify(.success)
                    app.showToast(String(localized: "wallet.access.diagnostics_copied"), symbol: "doc.on.doc")
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(logText.isEmpty)
            }
        }
        .task {
            logText = await WalletSkinEngine.shared.accessLog()
        }
    }
}
