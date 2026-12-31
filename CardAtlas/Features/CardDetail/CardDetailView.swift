import SwiftUI
import UIKit

struct CardDetailView: View {
    let cardID: String
    let contextID: UUID?
    let sourceID: String?
    let namespace: Namespace.ID

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("defaultEffect") private var defaultEffectRaw = CardEffect.gloss.rawValue
    @Namespace private var stageNamespace
    @Namespace private var applySheetNamespace

    @State private var currentCardID: String
    @State private var navDirection: Int = 1 // 1 = forward, -1 = backward
    @State private var switchSequence: Int = 0
    @State private var mode: DetailMode = .show
    @State private var showClean = false
    @State private var selectedAsset: CardImageAsset?
    @State private var effectOverride: CardEffect?
    @State private var debugTilt: CGSize?
    @State private var showOriginal = false
    @State private var showImmersive = false
    @State private var showAddToAlbum = false
    @State private var walletApplySource: WalletSkinSource?
    @State private var writeWalletBounce = 0
    @State private var sharePayload: SharePayload?
    @State private var saveState: SaveState = .idle
    @State private var showPermissionAlert = false
    @State private var showErrorAlert = false
    @State private var errorMessage = ""
    @State private var showMiniHeader = false
    @State private var similarCards: [Card] = []
    @State private var isWideLayout = false

    enum SaveState { case idle, saving, saved }

    init(cardID: String, contextID: UUID?, sourceID: String? = nil, namespace: Namespace.ID) {
        self.cardID = cardID
        self.contextID = contextID
        self.sourceID = sourceID
        self.namespace = namespace
        self._currentCardID = State(initialValue: cardID)
    }

    var body: some View {
        Group {
            if let catalog = app.catalogStore.catalog, let card = catalog.card(currentCardID) {
                detailContent(catalog: catalog, card: card)
            } else {
                EmptyStateView(systemImage: "questionmark.square.dashed", title: String(localized: "detail.not_found.title"), message: String(localized: "detail.not_found.message")) {
                    EmptyView()
                }
            }
        }
        .background(Theme.bgBase.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .zoomTransitionDestination(sourceID: sourceID, in: namespace)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= 680
        } action: { wide in
            if wide != isWideLayout {
                isWideLayout = wide
            }
        }
    }

    // MARK: Content

    private func detailContent(catalog: Catalog, card: Card) -> some View {
        let siblings: [String] = {
            let list = app.router.siblings(for: contextID)
            return list.isEmpty ? [card.id] : list
        }()
        let currentIndex = siblings.firstIndex(of: card.id)
        let prevID: String? = currentIndex.flatMap { $0 > 0 ? siblings[$0 - 1] : nil }
        let nextID: String? = currentIndex.flatMap { $0 + 1 < siblings.count ? siblings[$0 + 1] : nil }
        let neighborCards: [Card] = {
            var result: [Card] = []
            if let nextID, let c = catalog.card(nextID) { result.append(c) }
            if let prevID, let c = catalog.card(prevID), result.count < 2 { result.append(c) }
            return result
        }()
        let effect = effectOverride ?? CardEffect(rawValue: defaultEffectRaw) ?? .gloss
        let isWide = isWideLayout && horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize

        return Group {
            if isWide {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        DetailStageView(
                            card: card,
                            catalog: catalog,
                            neighbors: neighborCards,
                            mode: $mode,
                            showClean: $showClean,
                            effect: effect,
                            stageNamespace: stageNamespace,
                            onSelectEffect: { effectOverride = $0 },
                            onOpenOriginal: { showOriginal = true },
                            onOpenImmersive: { showImmersive = true },
                            debugTilt: debugTilt,
                            switchDirection: navDirection,
                            switchSequence: switchSequence,
                            selectedAsset: activeAsset(for: card),
                            isActive: !showImmersive && !showOriginal
                        )
                        .padding(.top, 12)
                        .padding(.bottom, 100)
                    }
                    .softTopNavigationEdge()
                    .scrollIndicators(.hidden)
                    .containerRelativeFrame(.horizontal, count: 100, span: 54, spacing: 0)

                    Divider()

                    ScrollView {
                        infoSection(catalog: catalog, card: card, prevID: prevID, nextID: nextID, siblings: siblings)
                            .padding(.top, 18)
                            .padding(.bottom, 100)
                    }
                    .softTopNavigationEdge()
                    .scrollIndicators(.hidden)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        DetailStageView(
                            card: card,
                            catalog: catalog,
                            neighbors: neighborCards,
                            mode: $mode,
                            showClean: $showClean,
                            effect: effect,
                            stageNamespace: stageNamespace,
                            onSelectEffect: { effectOverride = $0 },
                            onOpenOriginal: { showOriginal = true },
                            onOpenImmersive: { showImmersive = true },
                            debugTilt: debugTilt,
                            switchDirection: navDirection,
                            switchSequence: switchSequence,
                            selectedAsset: activeAsset(for: card),
                            isActive: !showImmersive && !showOriginal
                        )
                        .padding(.bottom, 16)

                        infoSection(catalog: catalog, card: card, prevID: prevID, nextID: nextID, siblings: siblings)
                            .id(card.id)
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .asymmetric(
                                        insertion: .move(edge: navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                                        removal: .opacity
                                    )
                            )
                    }
                    .padding(.bottom, 124)
                }
                .softTopNavigationEdge()
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y > 200
                } action: { _, passed in
                    withAnimation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion)) {
                        showMiniHeader = passed
                    }
                }
            }
        }
        .background(Theme.bgBase.ignoresSafeArea())
        // Overlay (not safeAreaInset) avoids iOS 26/27 _UICornerProvider feedback loops inside NavigationStack.
        .overlay(alignment: .bottom) {
            GlassActionBar(
                bottomPadding: 4,
                glassTint: Theme.bgBase.opacity(0.60),
                showsEdgeFade: true
            ) {
                actionBarContent(catalog: catalog, card: card)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                if showMiniHeader && !isWide {
                    HStack(spacing: 8) {
                        RemoteCardImage(card: card, variant: .w480, cornerRadius: 4, showsRing: true)
                            .frame(width: 28)
                        Text(catalog.displayTitle(for: card))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if let idx = currentIndex, siblings.count > 1 {
                    HStack(spacing: 2) {
                        Button {
                            if let prevID { switchCard(to: prevID, direction: -1) }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(prevID != nil ? Theme.textPrimary : Theme.textTertiary.opacity(0.35))
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                        }
                        .buttonStyle(IconPressButtonStyle())
                        .disabled(prevID == nil)
                        .accessibilityLabel("detail.prev_card")

                        Text("\(idx + 1) / \(siblings.count)")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .frame(minWidth: 46)

                        Button {
                            if let nextID { switchCard(to: nextID, direction: 1) }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(nextID != nil ? Theme.textPrimary : Theme.textTertiary.opacity(0.35))
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                        }
                        .buttonStyle(IconPressButtonStyle())
                        .disabled(nextID == nil)
                        .accessibilityLabel("detail.next_card")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                moreMenu(catalog: catalog, card: card)
            }
        }
        .fullScreenCover(isPresented: $showOriginal) {
            OriginalSizeView(card: card, catalog: catalog, startClean: showClean, asset: activeAsset(for: card))
                .zoomTransitionDestination(sourceID: "stage-\(card.id)", in: stageNamespace)
        }
        .fullScreenCover(isPresented: $showImmersive) {
            ImmersiveStageView(catalog: catalog, startCard: card, siblings: siblings, effect: effect, clean: showClean)
                .zoomTransitionDestination(sourceID: "stage-\(card.id)", in: stageNamespace)
        }
        .sheet(isPresented: $showAddToAlbum) {
            AddToAlbumSheet(card: card)
        }
        .sheet(item: $walletApplySource) { source in
            WalletApplySheet(source: source)
                .zoomTransitionDestination(sourceID: "apply-\(card.id)", in: applySheetNamespace)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.items)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("detail.save.permission_title", isPresented: $showPermissionAlert) {
            Button("detail.save.open_settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("detail.save.permission_message")
        }
        .alert("detail.save.failed_title", isPresented: $showErrorAlert) {
            Button("common.ok", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
        .task(id: card.id) {
            selectedAsset = card.primaryImageAsset
            app.userData.recordView(cardID: card.id, title: catalog.displayTitle(for: card))
            prefetchNeighbors(catalog: catalog, prevID: prevID, nextID: nextID)
            let computed = catalog.similar(to: card, limit: 6)
            if computed != similarCards {
                similarCards = computed
            }
        }
        .onAppear {
            applyPendingDebug(catalog: catalog, card: card)
        }
    }

    private func prefetchNeighbors(catalog: Catalog, prevID: String?, nextID: String?) {
        let keys = [prevID, nextID].compactMap { $0 }.compactMap { catalog.card($0) }.map { ImageKey(card: $0, variant: .w1024) }
        guard !keys.isEmpty else { return }
        Task { await ImagePipeline.shared.prefetch(keys) }
    }

    /// Applies automation hooks (deep link query params) once the screen appears.
    private func applyPendingDebug(catalog: Catalog, card: Card) {
        guard let req = app.router.pendingDetailRequest else { return }
        app.router.pendingDetailRequest = nil
        if let mode = req.mode { self.mode = mode }
        if let effect = req.effect { effectOverride = effect }
        if let clean = req.clean { showClean = clean }
        if let tilt = req.tilt { debugTilt = tilt }
        if let sheet = req.sheet {
            switch sheet {
            case .original: showOriginal = true
            case .immersive: showImmersive = true
            }
        }
        if let action = req.action {
            switch action {
            case .favorite:
                let title = catalog.displayTitle(for: card)
                app.userData.toggleFavorite(cardID: card.id, title: title)
            case .save:
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    saveOriginal(card: card)
                }
            case .share:
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    share(catalog: catalog, card: card)
                }
            case .album:
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    showAddToAlbum = true
                }
            }
        }
    }

    // MARK: Info sections

    private func infoSection(catalog: Catalog, card: Card, prevID: String?, nextID: String?, siblings: [String]) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            titleBlock(catalog, card)
            if card.allImageAssets.count > 1 {
                assetVariantsRow(card)
            }
            authorAndStatsCard(catalog, card)
            specTable(catalog, card)
            if !card.themeIndices.isEmpty {
                themeChips(catalog, card)
            }
            similarSection(catalog, card)
            if siblings.count > 1 {
                prevNextSection(catalog, prevID: prevID, nextID: nextID)
            }
        }
    }

    private func activeAsset(for card: Card) -> CardImageAsset? {
        if let selectedAsset, card.allImageAssets.contains(selectedAsset) {
            return selectedAsset
        }
        return card.primaryImageAsset
    }

    private func assetVariantsRow(_ card: Card) -> some View {
        let assets = card.allImageAssets
        let currentID = activeAsset(for: card)?.assetID ?? card.assetID
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: String(format: String(localized: "detail.variants_format"), locale: .current, assets.count))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, Theme.editorialMargin)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(Array(assets.enumerated()), id: \.element.id) { idx, asset in
                        let isSelected = asset.assetID == currentID
                        Button {
                            Haptics.selection()
                            withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                                selectedAsset = asset
                            }
                        } label: {
                            VStack(spacing: 4) {
                                RemoteCardImage(card: card, variant: .w480, asset: asset, cornerRadius: 6, showsRing: false)
                                    .frame(width: 92)
                                    .overlay {
                                        CardSpecularRim(cornerRadius: 6, isDark: colorScheme == .dark, lineWidth: 0.5)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(isSelected ? Theme.accent : .clear, lineWidth: 2)
                                    }
                                Text(verbatim: asset.imageSource ?? "#\(idx + 1)")
                                    .font(.caption2)
                                    .foregroundStyle(isSelected ? Theme.accent : Theme.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(CardPressButtonStyle(pressedScale: 0.96))
                    }
                }
                .padding(.horizontal, Theme.editorialMargin)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func titleBlock(_ catalog: Catalog, _ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(catalog.displayTitle(for: card))
                    .font(AppFont.detailTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let alt = catalog.alternateTitle(for: card) {
                    Text(alt)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            FlowLayout(spacing: 6, lineSpacing: 6) {
                if card.source == .cardentify {
                    BadgeLabel(text: "Cardentify", tint: .outlined)
                }
                if card.featured {
                    BadgeLabel(text: String(localized: "badge.featured"), tint: .accent, systemImage: "sparkles")
                }
                if let origin = card.origin {
                    BadgeLabel(text: origin.label, tint: .outlined)
                }
                if let subtype = card.localizedSubtype { BadgeLabel(text: subtype) }
                if card.discontinued { BadgeLabel(text: String(localized: "badge.discontinued")) }
                if card.lowQuality || activeAsset(for: card)?.lowQuality == true { BadgeLabel(text: String(localized: "badge.low_quality")) }
                if card.hasClean { BadgeLabel(text: String(localized: "badge.has_clean")) }
                if card.hasLayers { BadgeLabel(text: String(localized: "badge.layers")) }
            }
        }
        .padding(.horizontal, Theme.editorialMargin)
    }

    @ViewBuilder
    private func authorAndStatsCard(_ catalog: Catalog, _ card: Card) -> some View {
        let author = catalog.author(for: card)
        let showsStats = card.source == .cardart
        if author != nil || showsStats {
            VStack(alignment: .leading, spacing: 6) {
                VStack(spacing: 0) {
                    if let author {
                        Button {
                            if card.authorIndex >= 0 {
                                app.router.push(.author(index: card.authorIndex))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(path: author.image, name: author.name, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(author.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text("@\(author.handle)")
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                if catalog.authorCardCounts.indices.contains(card.authorIndex) {
                                    Text(verbatim: String(format: String(localized: "detail.author_works_format"), locale: .current, catalog.authorCardCounts[card.authorIndex]))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Theme.textSecondary)
                                        .monospacedDigit()
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Theme.surfaceMuted, in: Capsule())
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CardPressButtonStyle(pressedScale: 0.99, pressedBrightness: -0.01))
                        .accessibilityLabel(String(format: String(localized: "author.a11y_format"), locale: .current, author.name, author.handle))
                    }

                    if author != nil && showsStats {
                        Divider().padding(.leading, 14)
                    }

                    if showsStats {
                        HStack(spacing: 0) {
                            statCell(
                                systemImage: "heart",
                                value: Formatters.compact(card.likeCount),
                                label: String(localized: "detail.stats.likes_label"),
                                a11yLabel: String(format: String(localized: "detail.stats.likes_format"), locale: .current, Formatters.compact(card.likeCount))
                            )
                            Divider().frame(height: 28)
                            statCell(
                                systemImage: "arrow.down.circle",
                                value: Formatters.compact(card.downloadCount),
                                label: String(localized: "detail.stats.downloads_label"),
                                a11yLabel: String(format: String(localized: "detail.stats.downloads_format"), locale: .current, Formatters.compact(card.downloadCount))
                            )
                            if card.commentCount > 0 {
                                Divider().frame(height: 28)
                                statCell(
                                    systemImage: "bubble.left",
                                    value: Formatters.compact(card.commentCount),
                                    label: String(localized: "detail.stats.comments_label"),
                                    a11yLabel: "\(String(localized: "detail.stats.comments_label")) \(Formatters.compact(card.commentCount))"
                                )
                            }
                        }
                        .padding(.vertical, 11)
                    }
                }
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                .shadow(color: Theme.panelShadow, radius: 8, x: 0, y: 2)

                if showsStats {
                    Text("detail.stats.notice")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, Theme.editorialMargin)
        }
    }

    private func statCell(systemImage: String, value: String, label: String, a11yLabel: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textTertiary)
                .accessibilityHidden(true)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11yLabel)
    }

    private struct SpecRow: Identifiable {
        let id: String
        let label: String
        let value: String
        var isMonospaced: Bool = false
        var colorHex: String? = nil
        var copyValue: String? = nil
        var copyToast: String? = nil
    }

    private func specTable(_ catalog: Catalog, _ card: Card) -> some View {
        var rows: [SpecRow] = []
        rows.append(SpecRow(id: "source", label: String(localized: "filter.section.source"), value: card.source.displayName))
        rows.append(SpecRow(id: "type", label: String(localized: "detail.spec.type"), value: catalog.typeName(card.type)))
        if let subtype = card.localizedSubtype {
            rows.append(SpecRow(id: "subtype", label: String(localized: "detail.spec.subtype"), value: subtype))
        }
        if let origin = card.origin {
            rows.append(SpecRow(id: "origin", label: String(localized: "filter.section.origin"), value: origin.label))
        }
        if let network = catalog.networkName(card.networkIndex) {
            rows.append(SpecRow(id: "network", label: String(localized: "filter.section.network"), value: network))
        }
        if let level = card.cardLevel, !level.isEmpty {
            rows.append(SpecRow(id: "level", label: String(localized: "detail.spec.level"), value: level))
        }
        if !card.bins.isEmpty {
            let joined = card.bins.joined(separator: " · ")
            rows.append(SpecRow(
                id: "bins",
                label: "BIN",
                value: joined,
                isMonospaced: true,
                copyValue: card.bins.joined(separator: ", "),
                copyToast: String(localized: "toast.bin_copied")
            ))
        }
        if let region = catalog.regionName(card.regionCode) {
            rows.append(SpecRow(id: "region", label: String(localized: "filter.section.region"), value: region))
        }
        if let issuer = catalog.issuerDisplayName(for: card) {
            rows.append(SpecRow(id: "issuer", label: String(localized: "filter.section.issuer"), value: issuer))
        }
        if let manager = card.managerName, !manager.isEmpty {
            rows.append(SpecRow(id: "manager", label: String(localized: "detail.spec.manager"), value: manager))
        }
        let currentAsset = activeAsset(for: card)
        if let imgSrc = currentAsset?.imageSource ?? card.imageSource, !imgSrc.isEmpty {
            rows.append(SpecRow(id: "image_source", label: String(localized: "detail.spec.image_source"), value: imgSrc))
        }
        if card.discontinued {
            rows.append(SpecRow(id: "status", label: String(localized: "detail.spec.status"), value: String(localized: "badge.discontinued")))
        }
        if let hex = card.dominantColorHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty {
            let normalized = hex.hasPrefix("#") ? hex.uppercased() : "#\(hex.uppercased())"
            rows.append(SpecRow(
                id: "color",
                label: String(localized: "detail.spec.dominant_color"),
                value: normalized,
                isMonospaced: true,
                colorHex: normalized,
                copyValue: normalized,
                copyToast: String(localized: "toast.color_copied")
            ))
        }
        let dim: String = {
            if let w = currentAsset?.width ?? card.pixelWidth, let h = currentAsset?.height ?? card.pixelHeight, w > 0, h > 0 {
                return "\(w) × \(h)"
            }
            return card.dimensionsLabel
        }()
        rows.append(SpecRow(id: "size", label: String(localized: "detail.spec.size"), value: dim, isMonospaced: true))
        if card.hasPublishDate {
            rows.append(SpecRow(id: "published", label: String(localized: "detail.spec.published"), value: Formatters.date(card.publishedAt), isMonospaced: true))
        }

        return VStack(alignment: .leading, spacing: 8) {
            Text("detail.section.specs")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, Theme.editorialMargin + 4)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    specRowView(row)
                    if index < rows.count - 1 {
                        Divider().padding(.leading, 14)
                    }
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
            .shadow(color: Theme.panelShadow, radius: 8, x: 0, y: 2)
            .padding(.horizontal, Theme.editorialMargin)
        }
    }

    @ViewBuilder
    private func specRowView(_ row: SpecRow) -> some View {
        let valueContent = HStack(spacing: 6) {
            if let hex = row.colorHex {
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: 13, height: 13)
                    .overlay(Circle().strokeBorder(Theme.cardRingStrong, lineWidth: 0.5))
                    .accessibilityHidden(true)
            }
            Text(row.value)
                .font(row.isMonospaced ? .subheadline.weight(.medium).monospacedDigit() : .subheadline.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
            if row.copyValue != nil {
                Image(systemName: "doc.on.doc")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityHidden(true)
            }
        }

        let bodyRow = Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.label)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    valueContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(row.label)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .layoutPriority(1)
                    Spacer(minLength: 8)
                    valueContent
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())

        if let copyValue = row.copyValue {
            Button {
                Haptics.impact(.light, intensity: 0.7)
                UIPasteboard.general.string = copyValue
                app.showToast(row.copyToast ?? String(localized: "toast.title_copied"), symbol: "doc.on.doc")
            } label: {
                bodyRow
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(row.label), \(row.value)")
        } else {
            bodyRow
        }
    }

    private func themeChips(_ catalog: Catalog, _ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("filter.section.theme")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 4)
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(card.themeIndices, id: \.self) { idx in
                    if let name = catalog.themeName(idx) {
                        Button {
                            Haptics.selection()
                            app.openExplore { $0.themeIndices = [idx] }
                        } label: {
                            Text(name)
                                .font(AppFont.chip)
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .frame(minHeight: 34)
                                .background(Theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.5))
                                .shadow(color: Theme.panelShadow, radius: 4, x: 0, y: 1)
                        }
                        .buttonStyle(ChipPressButtonStyle())
                    }
                }
            }
        }
        .padding(.horizontal, Theme.editorialMargin)
    }

    @ViewBuilder
    private func similarSection(_ catalog: Catalog, _ card: Card) -> some View {
        let similar = similarCards
        if !similar.isEmpty {
            let ids = similar.map(\.id)
            VStack(alignment: .leading, spacing: 10) {
                Text("detail.similar.title")
                    .font(AppFont.sectionTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, Theme.editorialMargin)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(similar) { item in
                            let srcID = "similar-\(card.id)-\(item.id)"
                            Button {
                                app.router.openCard(item.id, siblings: ids, sourceID: srcID)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    RemoteCardImage(card: item, variant: .w480, cornerRadius: Theme.Radius.cardSmall)
                                        .overlay {
                                            CardSpecularRim(cornerRadius: Theme.Radius.cardSmall, isDark: colorScheme == .dark, lineWidth: 0.5)
                                        }
                                        .shadow(color: Theme.gridShadow, radius: 6, x: 0, y: 2)
                                        .frame(width: 152)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(catalog.displayTitle(for: item))
                                            .font(AppFont.cardTitleCompact)
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text(catalog.issuerDisplayName(for: item) ?? catalog.compactTypeName(item.type))
                                            .font(.caption2)
                                            .foregroundStyle(Theme.textTertiary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 152, alignment: .leading)
                                }
                            }
                            .buttonStyle(CardPressButtonStyle())
                            .zoomTransitionSource(id: srcID, in: namespace)
                            .accessibilityLabel(catalog.displayTitle(for: item))
                        }
                    }
                    .padding(.horizontal, Theme.editorialMargin)
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder
    private func prevNextSection(_ catalog: Catalog, prevID: String?, nextID: String?) -> some View {
        HStack(spacing: 10) {
            if let prevID, let prev = catalog.card(prevID) {
                Button {
                    switchCard(to: prevID, direction: -1)
                } label: {
                    HStack(spacing: 9) {
                        RemoteCardImage(card: prev, variant: .w480, cornerRadius: 5, showsRing: true)
                            .frame(width: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 2) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 9, weight: .bold))
                                Text("detail.prev_card")
                                    .font(.caption)
                            }
                            .foregroundStyle(Theme.textTertiary)
                            Text(catalog.displayTitle(for: prev))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                    .shadow(color: Theme.panelShadow, radius: 6, x: 0, y: 2)
                }
                .buttonStyle(CardPressButtonStyle())
                .accessibilityLabel("\(String(localized: "detail.prev_card")), \(catalog.displayTitle(for: prev))")
            } else {
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
            if let nextID, let next = catalog.card(nextID) {
                Button {
                    switchCard(to: nextID, direction: 1)
                } label: {
                    HStack(spacing: 9) {
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 2) {
                                Text("detail.next_card")
                                    .font(.caption)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(Theme.textTertiary)
                            Text(catalog.displayTitle(for: next))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                        }
                        RemoteCardImage(card: next, variant: .w480, cornerRadius: 5, showsRing: true)
                            .frame(width: 40)
                    }
                    .padding(10)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                    .shadow(color: Theme.panelShadow, radius: 6, x: 0, y: 2)
                }
                .buttonStyle(CardPressButtonStyle())
                .accessibilityLabel("\(String(localized: "detail.next_card")), \(catalog.displayTitle(for: next))")
            } else {
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
        }
        .padding(.horizontal, Theme.editorialMargin)
    }

    private func switchCard(to newID: String, direction: Int) {
        Haptics.cardSwitch()
        navDirection = direction
        selectedAsset = nil
        withAnimation(AppMotion.resolve(AppMotion.stage, reduceMotion: reduceMotion)) {
            switchSequence += 1
            currentCardID = newID
        }
    }

    // MARK: Toolbar

    private func moreMenu(catalog: Catalog, card: Card) -> some View {
        Menu {
            Button {
                Haptics.impact(.light, intensity: 0.7)
                CardActions.copyTitle(card, catalog: catalog)
                app.showToast(String(localized: "toast.title_copied"), symbol: "doc.on.doc")
            } label: {
                Label("card.action.copy_title", systemImage: "doc.on.doc")
            }
            if !card.bins.isEmpty {
                Button {
                    Haptics.impact(.light, intensity: 0.7)
                    UIPasteboard.general.string = card.bins.joined(separator: ", ")
                    app.showToast(String(localized: "toast.bin_copied"), symbol: "number")
                } label: {
                    Label("card.action.copy_bins", systemImage: "number")
                }
            }
            if let author = catalog.author(for: card) {
                Button {
                    Haptics.impact(.light, intensity: 0.7)
                    UIPasteboard.general.string = author.handle
                    app.showToast(String(localized: "toast.author_copied"), symbol: "at")
                } label: {
                    Label("card.action.copy_author_handle", systemImage: "at")
                }
            }
        } label: {
            ToolbarIconLabel(systemImage: "ellipsis")
        }
        .accessibilityLabel("common.more")
    }

    // MARK: Floating glass action bar

    private func actionBarContent(catalog: Catalog, card: Card) -> some View {
        let isFav = app.userData.isFavorite(card.id)
        return HStack(spacing: 2) {
            Button {
                let title = catalog.displayTitle(for: card)
                let now = app.userData.toggleFavorite(cardID: card.id, title: title)
                Haptics.favorite(isFavorited: now)
                app.showToast(String(localized: now ? "toast.favorited" : "toast.unfavorited"), symbol: now ? "heart.fill" : "heart.slash")
            } label: {
                VStack(spacing: 2.5) {
                    Image(systemName: isFav ? "heart.fill" : "heart")
                        .font(.callout.weight(.semibold))
                        .symbolEffect(.bounce, value: isFav)
                    Text(isFav ? "card.state.favorited" : "card.action.favorite")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(isFav ? Theme.accent : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .background {
                    if isFav {
                        Capsule()
                            .fill(Theme.accentSoft.opacity(0.85))
                            .padding(.vertical, 2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(IconPressButtonStyle())

            Button {
                Haptics.selection()
                showAddToAlbum = true
            } label: {
                VStack(spacing: 2.5) {
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.callout.weight(.semibold))
                    Text("detail.action.album")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(IconPressButtonStyle())

            Button {
                writeWalletBounce += 1
                Haptics.impact(.medium, intensity: 0.65)
                walletApplySource = .catalog(
                    card: card,
                    title: catalog.displayTitle(for: card),
                    asset: activeAsset(for: card),
                    clean: showClean && card.hasClean
                )
            } label: {
                VStack(spacing: 2.5) {
                    Image(systemName: "wallet.pass.fill")
                        .font(.callout.weight(.semibold))
                        .symbolEffect(.bounce, value: writeWalletBounce)
                    Text("detail.action.write_wallet")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(IconPressButtonStyle())
            .zoomTransitionSource(id: "apply-\(card.id)", in: applySheetNamespace)
            .accessibilityIdentifier("detailWriteWalletButton")

            Button {
                saveOriginal(card: card)
            } label: {
                VStack(spacing: 2.5) {
                    if saveState == .saving {
                        ProgressView()
                            .controlSize(.small)
                            .frame(height: 18)
                    } else {
                        Image(systemName: saveState == .saved ? "checkmark.circle.fill" : "arrow.down.to.line")
                            .font(.callout.weight(.semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    Text(saveState == .saving ? "detail.action.saving" : (saveState == .saved ? "detail.action.saved" : "detail.action.save_original"))
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(saveState == .saved ? Theme.accent : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(IconPressButtonStyle())
            .disabled(saveState == .saving)

            Button {
                Haptics.impact(.light, intensity: 0.65)
                share(catalog: catalog, card: card)
            } label: {
                VStack(spacing: 2.5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.callout.weight(.semibold))
                    Text("common.share")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(IconPressButtonStyle())
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
    }

    // MARK: Actions

    private func saveOriginal(card: Card) {
        guard saveState != .saving else { return }
        Haptics.impact(.light, intensity: 0.65)
        saveState = .saving
        let activeAsset = activeAsset(for: card)
        Task { @MainActor in
            let result = await CardActions.saveOriginalPNG(card: card, asset: activeAsset)
            switch result {
            case .saved:
                withAnimation(AppMotion.snappy) { saveState = .saved }
                Haptics.notify(.success)
                app.showToast(String(localized: "toast.saved_to_photos"), symbol: "checkmark.circle.fill")
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if saveState == .saved {
                    withAnimation(AppMotion.smooth) { saveState = .idle }
                }
            case .denied:
                saveState = .idle
                showPermissionAlert = true
                Haptics.notify(.warning)
            case .failed(let message):
                saveState = .idle
                errorMessage = message
                showErrorAlert = true
                Haptics.notify(.error)
            }
        }
    }

    private func share(catalog: Catalog, card: Card) {
        let activeAsset = activeAsset(for: card)
        Task { @MainActor in
            let text = CardActions.shareText(for: card, catalog: catalog)
            if let image = await CardActions.shareImage(for: card, asset: activeAsset) {
                sharePayload = SharePayload(items: [image, text])
            } else {
                sharePayload = SharePayload(items: [text])
            }
        }
    }
}
