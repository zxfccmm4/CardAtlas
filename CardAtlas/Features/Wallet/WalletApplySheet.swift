import SwiftUI
import UniformTypeIdentifiers

enum WalletSkinSource: Identifiable {
    case catalog(card: Card, title: String, asset: CardImageAsset?, clean: Bool)
    case photo(image: UIImage, title: String)

    var id: String {
        switch self {
        case .catalog(let card, _, let asset, let clean):
            return "catalog-\(card.id)-\(asset?.assetID ?? "default")-\(clean)"
        case .photo(_, let title):
            return "photo-\(title)"
        }
    }

    var displayTitle: String {
        switch self {
        case .catalog(_, let title, _, _): return title
        case .photo(_, let title): return title
        }
    }

    var catalogCardID: String? {
        if case .catalog(let card, _, _, _) = self { return card.id }
        return nil
    }

    var assetID: String? {
        if case .catalog(_, _, let asset, _) = self { return asset?.assetID }
        return nil
    }

    var isClean: Bool {
        if case .catalog(let card, _, _, let clean) = self { return clean && card.hasClean }
        return false
    }
}

/// Primary sheet for applying a CardAtlas card (or picked photo) to one or more Wallet cards.
struct WalletApplySheet: View {
    let source: WalletSkinSource
    var preselectedHash: String? = nil
    var onApplied: (() -> Void)? = nil

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var cropNamespace

    @State private var status: WalletAccessStatus?
    @State private var walletCards: [WalletCard] = []
    @State private var appliedRecords: [String: WalletAppliedRecord] = [:]
    @State private var selectedHashes: Set<String> = []
    @State private var scanError: String?
    @State private var isScanning = false

    @State private var sourceImage: UIImage?
    @State private var preparedAssets: WalletPreparedAssets?
    @State private var isPreparingImage = false
    @State private var imageError: String?
    @State private var previewScale: CGFloat = 1
    @State private var shimmerPhase: CGFloat = -1
    @State private var showCropSheet = false
    @State private var showFolderPicker = false
    @State private var showAccessSettings = false
    @State private var showConfirm = false

    @State private var isApplying = false
    @State private var applyProgress: Double = 0
    @State private var applyStatusText: String = ""
    @State private var showSuccessBurst = false
    @State private var resultAlertTitle = ""
    @State private var resultAlertMessage = ""
    @State private var showResultAlert = false
    @State private var didApplySuccessfully = false

    private var needsCropHint: Bool {
        guard let sourceImage else { return false }
        return WalletArtworkRenderer.needsCropHint(for: sourceImage)
    }

    private var canSubmit: Bool {
        preparedAssets != nil && !selectedHashes.isEmpty && !isApplying && !isPreparingImage
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    artworkPreviewSection
                    walletTargetsSection
                }
                .padding(.horizontal, Theme.pageMargin)
                .padding(.top, 12)
                .padding(.bottom, 110)
            }
            .softTopNavigationEdge()
            .background(Theme.bgBase.ignoresSafeArea())
            .overlay(alignment: .bottom) {
                bottomActionBar
            }
            .overlay {
                if showSuccessBurst {
                    successBurstOverlay
                        .transition(.scale(scale: 0.78).combined(with: .opacity))
                        .zIndex(20)
                }
            }
            .navigationTitle("wallet.apply.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") {
                        Haptics.impact(.soft, intensity: 0.45)
                        dismiss()
                    }
                    .disabled(isApplying)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.impact(.light, intensity: 0.55)
                        Task { await refreshWalletCards() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isScanning || isApplying)
                    .accessibilityLabel("common.retry")
                }
            }
            .task {
                await prepareInitialData()
            }
            .fullScreenCover(isPresented: $showCropSheet) {
                if let image = sourceImage {
                    WalletCropSheet(sourceImage: image) { cropped in
                        Task { await rebuildAssets(from: cropped) }
                    }
                    .zoomTransitionDestination(sourceID: "wallet-crop-\(source.id)", in: cropNamespace)
                }
            }
            .sheet(isPresented: $showAccessSettings) {
                NavigationStack {
                    WalletAccessView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("common.done") {
                                    showAccessSettings = false
                                    Task { await refreshWalletCards() }
                                }
                            }
                        }
                }
            }
            .fileImporter(
                isPresented: $showFolderPicker,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                handleFolderPick(result)
            }
            .confirmationDialog(
                confirmDialogTitle,
                isPresented: $showConfirm,
                titleVisibility: .visible
            ) {
                Button(confirmButtonTitle) {
                    Task { await performApply() }
                }
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("wallet.apply.confirm_message")
            }
            .alert(resultAlertTitle, isPresented: $showResultAlert) {
                Button("common.ok") {
                    if didApplySuccessfully {
                        onApplied?()
                        dismiss()
                    }
                }
            } message: {
                Text(resultAlertMessage)
            }
        }
        .interactiveDismissDisabled(isApplying)
    }

    // MARK: - Preview section

    private var artworkPreviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if let sourceImage {
                    Image(uiImage: sourceImage)
                        .resizable()
                        .scaledToFill()
                        .aspectRatio(CardAspect.ratio, contentMode: .fit)
                        .overlay {
                            if !reduceMotion && shimmerPhase > -0.9 && shimmerPhase < 1.9 {
                                GeometryReader { geo in
                                    LinearGradient(
                                        colors: [.clear, .white.opacity(0.32), .clear],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    .frame(width: geo.size.width * 0.55)
                                    .offset(x: shimmerPhase * geo.size.width)
                                }
                                .allowsHitTesting(false)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            CardSpecularRim(cornerRadius: 16, isDark: colorScheme == .dark, lineWidth: 0.75)
                        }
                        .scaleEffect(reduceMotion ? 1 : previewScale)
                        .shadow(color: Theme.gridShadow, radius: 14, x: 0, y: 6)
                        .zoomTransitionSource(id: "wallet-crop-\(source.id)", in: cropNamespace)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if let imageError {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2)
                            .foregroundStyle(Theme.danger)
                        Text(imageError)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                        Button("common.retry") {
                            Task { await loadSourceArtwork() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .aspectRatio(CardAspect.ratio, contentMode: .fit)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Theme.surfaceMuted)
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("wallet.apply.preparing_image")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .aspectRatio(CardAspect.ratio, contentMode: .fit)
                }
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(verbatim: "1536 × 969")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.textTertiary)
                        if source.isClean {
                            BadgeLabel(text: String(localized: "stage.artwork.clean"), tint: .outlined)
                        }
                        if preparedAssets != nil && !isPreparingImage {
                            Text("wallet.apply.ready_badge")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                        }
                    }
                }

                Spacer(minLength: 8)

                if sourceImage != nil {
                    Button {
                        Haptics.impact(.light, intensity: 0.6)
                        showCropSheet = true
                    } label: {
                        Label("wallet.crop.adjust", systemImage: "crop")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(needsCropHint ? Theme.onAccentFill : Theme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(needsCropHint ? Theme.accentFill : Theme.accentSoft, in: Capsule())
                    }
                    .buttonStyle(ChipPressButtonStyle())
                    .disabled(isApplying)
                }
            }
        }
    }

    // MARK: - Wallet cards section

    private var walletTargetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("wallet.apply.select_targets")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.leading, 4)

                Spacer()

                if walletCards.count > 1 {
                    Button(selectedHashes.count == walletCards.count ? "wallet.apply.deselect_all" : "wallet.apply.select_all") {
                        Haptics.selection()
                        withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                            if selectedHashes.count == walletCards.count {
                                selectedHashes.removeAll()
                            } else {
                                selectedHashes = Set(walletCards.map(\.hash))
                            }
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .disabled(isApplying)
                }
            }

            if isScanning && walletCards.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("wallet.scanning")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
            } else if let scanError {
                accessIssueCard(message: scanError)
            } else if walletCards.isEmpty {
                emptyCardsCard
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(walletCards.enumerated()), id: \.element.id) { index, card in
                        walletTargetRow(card)
                        if index < walletCards.count - 1 {
                            Divider().padding(.leading, 94)
                        }
                    }
                }
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))

                if let status, status.isSimulated {
                    Text("wallet.status.simulated_banner")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 4)
                } else {
                    Text("wallet.apply.filter_footer")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private func walletTargetRow(_ card: WalletCard) -> some View {
        let isSelected = selectedHashes.contains(card.hash)
        let applied = appliedRecords[card.hash]
        return Button {
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                if isSelected {
                    selectedHashes.remove(card.hash)
                    Haptics.impact(.soft, intensity: 0.42)
                } else {
                    selectedHashes.insert(card.hash)
                    Haptics.impact(.rigid, intensity: 0.55)
                }
            }
        } label: {
            HStack(spacing: 12) {
                WalletCardThumbnail(card: card, maxPixelSize: 320, cornerRadius: 7)
                    .frame(width: 70)

                VStack(alignment: .leading, spacing: 3) {
                    Text(card.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(card.detail)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if let applied {
                        Text(String(format: String(localized: "wallet.card.applied_format"), locale: .current, applied.catalogCardTitle))
                            .font(.caption2)
                            .foregroundStyle(Theme.accent)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.accent : Theme.textTertiary.opacity(0.6))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: isSelected)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isSelected ? Theme.accentSoft.opacity(0.38) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressButtonStyle(pressedScale: 0.985, pressedBrightness: -0.01))
        .disabled(isApplying)
    }

    private func accessIssueCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("wallet.access.needed_title")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
            }

            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)

            if let status {
                Text("\(status.summary) · \(status.carrierDescription)")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }

            HStack(spacing: 10) {
                Button {
                    showFolderPicker = true
                } label: {
                    Label("wallet.access.choose_relay", systemImage: "folder.badge.plus")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    showAccessSettings = true
                } label: {
                    Text("wallet.access.open_settings")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
    }

    private var emptyCardsCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "creditcard")
                .font(.title2)
                .foregroundStyle(Theme.textTertiary)
            Text("wallet.cards.empty_title")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("wallet.cards.empty_message")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button("common.retry") {
                Task { await refreshWalletCards() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
    }

    // MARK: - Bottom CTA

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            if isApplying {
                VStack(spacing: 6) {
                    ProgressView(value: applyProgress)
                        .tint(Theme.accentFill)
                    Text(applyStatusText)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 4)
            }

            Button {
                Haptics.impact(.medium, intensity: 0.72)
                showConfirm = true
            } label: {
                HStack(spacing: 8) {
                    if isApplying || isPreparingImage {
                        ProgressView()
                            .tint(Theme.onAccentFill)
                            .controlSize(.small)
                    } else {
                        Image(systemName: "wallet.pass.fill")
                    }
                    Text(primaryButtonTitle)
                        .font(.subheadline.weight(.semibold))
                        .contentTransition(.numericText())
                }
                .foregroundStyle(canSubmit ? Theme.onAccentFill : Theme.textTertiary)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    canSubmit ? Theme.accentFill : Theme.surfaceMuted,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.cta, style: .continuous)
                )
            }
            .buttonStyle(CardPressButtonStyle(pressedScale: 0.97))
            .animation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion), value: canSubmit)
            .animation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion), value: selectedHashes.count)
            .disabled(!canSubmit)
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background {
            LinearGradient(
                colors: [Theme.bgBase.opacity(0), Theme.bgBase.opacity(0.94), Theme.bgBase],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private var primaryButtonTitle: String {
        if isApplying { return String(localized: "wallet.apply.writing") }
        if isPreparingImage { return String(localized: "wallet.apply.preparing_image") }
        if selectedHashes.isEmpty { return String(localized: "wallet.apply.pick_card_cta") }
        return String(format: String(localized: "wallet.apply.write_count_format"), locale: .current, selectedHashes.count)
    }

    private var confirmDialogTitle: String {
        String(format: String(localized: "wallet.apply.confirm_title_format"), locale: .current, selectedHashes.count)
    }

    private var confirmButtonTitle: String {
        String(format: String(localized: "wallet.apply.write_count_format"), locale: .current, selectedHashes.count)
    }

    // MARK: - Actions

    private func prepareInitialData() async {
        async let cardsTask: Void = refreshWalletCards()
        async let imageTask: Void = loadSourceArtwork()
        _ = await (cardsTask, imageTask)
    }

    private func refreshWalletCards() async {
        isScanning = true
        scanError = nil
        let engine = WalletSkinEngine.shared
        let fetchedStatus = await engine.accessStatus()
        let records = await engine.allAppliedRecords()
        status = fetchedStatus
        appliedRecords = records
        do {
            let cards = try await engine.scanCards()
            walletCards = cards
            if let preselectedHash, cards.contains(where: { $0.hash == preselectedHash }) {
                selectedHashes = [preselectedHash]
            } else if selectedHashes.isEmpty, cards.count == 1, let first = cards.first {
                selectedHashes = [first.hash]
            } else {
                selectedHashes = selectedHashes.intersection(Set(cards.map(\.hash)))
            }
        } catch {
            walletCards = []
            scanError = error.localizedDescription
        }
        isScanning = false
    }

    private func loadSourceArtwork() async {
        isPreparingImage = true
        imageError = nil
        preparedAssets = nil
        do {
            let image: UIImage
            switch source {
            case .catalog(let card, _, let asset, let clean):
                image = try await WalletArtworkRenderer.fetchCardImage(card: card, asset: asset, clean: clean)
            case .photo(let picked, _):
                image = picked
            }
            sourceImage = image
            await rebuildAssets(from: image)
        } catch {
            imageError = error.localizedDescription
            isPreparingImage = false
        }
    }

    private var successBurstOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, value: showSuccessBurst)
            Text("wallet.apply.success_title")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .appGlassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.24), radius: 24, x: 0, y: 10)
        .allowsHitTesting(false)
    }

    private func triggerReadyFeedback() {
        previewScale = 0.96
        shimmerPhase = -0.85
        withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
            previewScale = 1.0
        }
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 0.72)) {
            shimmerPhase = 1.7
        }
    }

    private func rebuildAssets(from image: UIImage) async {
        isPreparingImage = true
        sourceImage = image
        do {
            let prepared = try await Task.detached(priority: .userInitiated) {
                try WalletArtworkRenderer.prepareAssets(from: image)
            }.value
            withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                preparedAssets = prepared
            }
            imageError = nil
            triggerReadyFeedback()
        } catch {
            preparedAssets = nil
            imageError = error.localizedDescription
        }
        isPreparingImage = false
    }

    private func handleFolderPick(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        Task {
            let accepted = await WalletSkinEngine.shared.setCarrierFolder(url)
            if accepted {
                Haptics.notify(.success)
                app.showToast(String(localized: "wallet.access.relay_saved"), symbol: "checkmark.circle.fill")
                await refreshWalletCards()
            } else {
                Haptics.notify(.warning)
                app.showToast(String(localized: "wallet.access.relay_invalid"), symbol: "exclamationmark.triangle", isDestructive: true)
            }
        }
    }

    private func performApply() async {
        guard let assets = preparedAssets else { return }
        let targets = walletCards.filter { selectedHashes.contains($0.hash) }
        guard !targets.isEmpty else { return }

        isApplying = true
        applyProgress = 0.05
        applyStatusText = String(localized: "wallet.apply.writing")

        let result = await WalletSkinEngine.shared.applySkinBatch(
            to: targets,
            pngData: assets.pngData,
            pdfData: assets.pdfData,
            catalogCardID: source.catalogCardID,
            catalogCardTitle: source.displayTitle,
            assetID: source.assetID,
            clean: source.isClean
        ) { index, total, card in
            Task { @MainActor in
                Haptics.impact(.soft, intensity: 0.45)
                withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                    applyProgress = Double(index) / Double(max(1, total))
                }
                applyStatusText = String(format: String(localized: "wallet.apply.progress_format"), locale: .current, card.name)
            }
        }

        withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
            applyProgress = 1.0
        }
        isApplying = false

        if result.failures.isEmpty {
            Haptics.notify(.success)
            didApplySuccessfully = true
            resultAlertTitle = String(localized: "wallet.apply.success_title")
            resultAlertMessage = String(
                format: String(localized: "wallet.apply.success_message_format"),
                locale: .current,
                result.succeeded.count
            )
            withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                showSuccessBurst = true
            }
            try? await Task.sleep(nanoseconds: 720_000_000)
            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                showSuccessBurst = false
            }
        } else {
            Haptics.notify(.warning)
            didApplySuccessfully = !result.succeeded.isEmpty
            resultAlertTitle = String(localized: "wallet.apply.partial_title")
            let failureText = result.failures.prefix(5).map { "\($0.cardName): \($0.message)" }.joined(separator: "\n")
            resultAlertMessage = String(
                format: String(localized: "wallet.apply.partial_message_format"),
                locale: .current,
                result.succeeded.count,
                targets.count,
                failureText
            )
        }
        showResultAlert = true
    }
}
