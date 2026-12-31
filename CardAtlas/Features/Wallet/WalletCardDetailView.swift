import SwiftUI
import PhotosUI

/// Single Wallet card management screen: preview, pick from CardAtlas catalog,
/// pick from Photos fallback, or restore original artwork.
struct WalletCardDetailView: View {
    let card: WalletCard
    var sourceID: String? = nil
    var namespace: Namespace.ID? = nil

    @Environment(AppModel.self) private var app
    @Namespace private var fallbackNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var canRestore = false
    @State private var appliedRecord: WalletAppliedRecord?
    @State private var reloadToken = 0
    @State private var previewScale: CGFloat = 1
    @State private var copiedHash = false

    @State private var showCatalogPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var pendingApplySource: WalletSkinSource?
    @State private var showRestoreConfirm = false
    @State private var isRestoring = false
    @State private var restoreAlertTitle = ""
    @State private var restoreAlertMessage = ""
    @State private var showRestoreAlert = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                WalletCardThumbnail(card: card, maxPixelSize: 1536, cornerRadius: 16, reloadToken: reloadToken)
                    .scaleEffect(reduceMotion ? 1 : previewScale)
                    .shadow(color: Theme.gridShadow, radius: 14, x: 0, y: 6)
                    .onAppear {
                        previewScale = 0.96
                        withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                            previewScale = 1.0
                        }
                    }

                infoCard

                if let record = appliedRecord {
                    appliedRecordCard(record)
                }

                actionsSection

                Text("wallet.detail.note")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.top, 14)
            .padding(.bottom, 36)
        }
        .softTopNavigationEdge()
        .background(Theme.bgBase.ignoresSafeArea())
        .navigationTitle(card.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .zoomTransitionDestination(sourceID: sourceID, in: namespace ?? fallbackNamespace)
        .task {
            await refreshState()
        }
        .sheet(isPresented: $showCatalogPicker) {
            WalletCatalogPickerSheet { pickedCard, title, clean in
                pendingApplySource = .catalog(
                    card: pickedCard,
                    title: title,
                    asset: pickedCard.primaryImageAsset,
                    clean: clean
                )
            }
        }
        .sheet(item: $pendingApplySource) { source in
            WalletApplySheet(source: source, preselectedHash: card.hash) {
                Task {
                    reloadToken += 1
                    await refreshState()
                }
            }
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    pendingApplySource = .photo(image: image, title: String(localized: "wallet.photo.picked_title"))
                }
                selectedPhotoItem = nil
            }
        }
        .confirmationDialog(
            "wallet.restore.confirm_title",
            isPresented: $showRestoreConfirm,
            titleVisibility: .visible
        ) {
            Button("wallet.restore.action", role: .destructive) {
                Task { await performRestore() }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("wallet.restore.confirm_message")
        }
        .alert(restoreAlertTitle, isPresented: $showRestoreAlert) {
            Button("common.ok", role: .cancel) {}
        } message: {
            Text(restoreAlertMessage)
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(card.name)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)

            Text(card.detail)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)

            Button {
                UIPasteboard.general.string = card.hash
                Haptics.impact(.light, intensity: 0.7)
                withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                    copiedHash = true
                }
                app.showToast(String(localized: "wallet.hash_copied"), symbol: "doc.on.doc")
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.6))
                    guard !Task.isCancelled else { return }
                    withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                        copiedHash = false
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(card.hash)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: copiedHash ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(copiedHash ? Color.green : Theme.textTertiary)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .buttonStyle(.plain)

            Text(canRestore ? String(localized: "wallet.backup.available") : String(localized: "wallet.backup.none"))
                .font(.caption)
                .foregroundStyle(canRestore ? .green : Theme.textTertiary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
    }

    private func appliedRecordCard(_ record: WalletAppliedRecord) -> some View {
        let appliedSrcID = "wallet-detail-applied-\(record.walletHash)-\(record.catalogCardID ?? "none")"
        let catalogCard = record.catalogCardID.flatMap { app.catalogStore.catalog?.card($0) }
        return Button {
            if let catalogID = record.catalogCardID {
                Haptics.selection()
                app.openCard(catalogID, sourceID: appliedSrcID)
            }
        } label: {
            HStack(spacing: 12) {
                if let catalogCard {
                    RemoteCardImage(card: catalogCard, variant: .w480, clean: record.clean && catalogCard.hasClean, cornerRadius: 6, showsRing: true)
                        .frame(width: 52)
                        .zoomTransitionSource(id: appliedSrcID, in: namespace ?? fallbackNamespace)
                } else {
                    SettingsIconWell(systemImage: "sparkles.rectangle.stack.fill", tint: Theme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("wallet.detail.last_applied")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    Text(record.catalogCardTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if record.catalogCardID != nil {
                    SettingsChevron()
                }
            }
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
        }
        .buttonStyle(CardPressButtonStyle(pressedScale: 0.985, pressedBrightness: -0.01))
        .disabled(record.catalogCardID == nil)
    }

    private var actionsSection: some View {
        VStack(spacing: 12) {
            Button {
                Haptics.impact(.light, intensity: 0.65)
                showCatalogPicker = true
            } label: {
                Label("wallet.detail.pick_catalog", systemImage: "square.grid.2x2.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.onAccentFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.cta, style: .continuous))
            }
            .buttonStyle(CardPressButtonStyle(pressedScale: 0.97))

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Label("wallet.detail.pick_photo", systemImage: "photo.on.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.cta, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.cta, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
            }
            .buttonStyle(CardPressButtonStyle(pressedScale: 0.97))

            Button {
                Haptics.impact(.medium, intensity: 0.65)
                showRestoreConfirm = true
            } label: {
                HStack(spacing: 8) {
                    if isRestoring {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    Text("wallet.restore.action")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(canRestore ? Color.orange : Theme.textTertiary)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.cta, style: .continuous))
            }
            .buttonStyle(CardPressButtonStyle(pressedScale: 0.97))
            .disabled(!canRestore || isRestoring)
        }
    }

    private func refreshState() async {
        let engine = WalletSkinEngine.shared
        canRestore = await engine.canRestoreOriginal(for: card)
        appliedRecord = await engine.appliedRecord(for: card.hash)
    }

    private func performRestore() async {
        isRestoring = true
        do {
            let result = try await WalletSkinEngine.shared.restoreOriginal(for: card)
            Haptics.notify(.success)
            reloadToken += 1
            previewScale = 0.94
            withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
                previewScale = 1.0
            }
            await refreshState()
            restoreAlertTitle = String(localized: "wallet.restore.success_title")
            restoreAlertMessage = String(
                format: String(localized: "wallet.restore.success_message_format"),
                locale: .current,
                result.restoredFiles.count,
                result.removedFiles.count,
                result.clearedCaches
            )
        } catch {
            Haptics.notify(.warning)
            restoreAlertTitle = String(localized: "wallet.restore.failed_title")
            restoreAlertMessage = error.localizedDescription
        }
        isRestoring = false
        showRestoreAlert = true
    }
}

/// Lightweight picker allowing a user inside a Wallet card screen to choose any card from CardAtlas.
private struct WalletCatalogPickerSheet: View {
    let onPick: (Card, String, Bool) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    enum Scope: String, CaseIterable, Identifiable {
        case favorites, all
        var id: String { rawValue }
    }

    @State private var scope: Scope = .favorites
    @State private var searchText = ""
    @State private var preferClean = false
    @State private var didInitScope = false

    var body: some View {
        NavigationStack {
            Group {
                if let catalog = app.catalogStore.catalog {
                    let filtered = filteredCards(catalog: catalog)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 12) {
                                Picker("", selection: $scope) {
                                    Text("favorites.segment.favorites").tag(Scope.favorites)
                                    Text("common.all").tag(Scope.all)
                                }
                                .pickerStyle(.segmented)

                                Toggle("stage.artwork.clean", isOn: $preferClean)
                                    .toggleStyle(.button)
                                    .controlSize(.small)
                            }
                            .padding(.horizontal, Theme.pageMargin)

                            if filtered.isEmpty {
                                EmptyStateView(
                                    systemImage: "magnifyingglass",
                                    title: String(localized: "wallet.picker.empty_title"),
                                    message: String(localized: "wallet.picker.empty_message")
                                ) {
                                    if scope == .favorites {
                                        Button("common.all") { scope = .all }
                                            .buttonStyle(.borderedProminent)
                                    }
                                }
                                .padding(.top, 40)
                            } else {
                                let columns = [
                                    GridItem(.flexible(), spacing: 12),
                                    GridItem(.flexible(), spacing: 12),
                                ]
                                LazyVGrid(columns: columns, spacing: 16) {
                                    ForEach(filtered) { item in
                                        let title = catalog.displayTitle(for: item)
                                        Button {
                                            Haptics.selection()
                                            onPick(item, title, preferClean && item.hasClean)
                                            dismiss()
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                RemoteCardImage(
                                                    card: item,
                                                    variant: .w480,
                                                    clean: preferClean && item.hasClean,
                                                    cornerRadius: Theme.Radius.cardSmall
                                                )
                                                .overlay {
                                                    CardSpecularRim(cornerRadius: Theme.Radius.cardSmall, isDark: colorScheme == .dark, lineWidth: 0.5)
                                                }

                                                Text(title)
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(Theme.textPrimary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .buttonStyle(CardPressButtonStyle())
                                    }
                                }
                                .padding(.horizontal, Theme.pageMargin)
                                .padding(.bottom, 24)
                            }
                        }
                        .padding(.top, 8)
                    }
                    .softTopNavigationEdge()
                    .background(Theme.bgBase.ignoresSafeArea())
                    .onAppear {
                        if !didInitScope {
                            didInitScope = true
                            scope = app.userData.favoriteIDs.isEmpty ? .all : .favorites
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .searchable(text: $searchText, prompt: "search.prompt")
            .navigationTitle("wallet.detail.pick_catalog")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
    }

    private func filteredCards(catalog: Catalog) -> [Card] {
        let base: [Card]
        if scope == .favorites {
            let favs = app.userData.favoriteIDs
            base = catalog.cards.filter { favs.contains($0.id) }
        } else {
            base = catalog.cards
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else {
            return Array(base.prefix(120))
        }
        var out: [Card] = []
        out.reserveCapacity(80)
        for card in base {
            let title = catalog.displayTitle(for: card).lowercased()
            let alt = (catalog.alternateTitle(for: card) ?? "").lowercased()
            let issuer = (catalog.issuerDisplayName(for: card) ?? "").lowercased()
            if title.contains(q) || alt.contains(q) || issuer.contains(q) {
                out.append(card)
                if out.count >= 120 { break }
            }
        }
        return out
    }
}
