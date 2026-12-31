import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// User-selectable layout mode for the Wallet card browser.
enum WalletDisplayStyle: String, CaseIterable, Identifiable, Sendable {
    static let storageKey = "walletDisplayStyle"

    case stack
    case list

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .stack: "rectangle.stack"
        case .list: "list.bullet"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .stack: String(localized: "wallet.style.stack")
        case .list: String(localized: "wallet.style.list")
        }
    }
}

/// Apple Wallet-inspired interactive card stack with persistent spatial card flight,
/// pull-down-to-fold gesture, layered mechanical haptics, and optional flat list mode.
struct WalletCardsView: View {
    var isTabRoot: Bool = false

    @Environment(AppModel.self) private var app
    @Environment(\.cardNamespace) private var namespace
    @Namespace private var fallbackNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayStyle: WalletDisplayStyle = {
        let raw = UserDefaults.standard.string(forKey: WalletDisplayStyle.storageKey) ?? ""
        return WalletDisplayStyle(rawValue: raw) ?? .stack
    }()
    @Namespace private var styleToggleNamespace

    @State private var status: WalletAccessStatus?
    @State private var cards: [WalletCard] = []
    @State private var backupAvailable: Set<String> = []
    @State private var appliedRecords: [String: WalletAppliedRecord] = [:]
    @State private var scanError: String?
    @State private var isLoading = false
    @State private var reloadToken = 0
    @State private var stackVisible = false

    @State private var selectedCardHash: String?
    @State private var liftKickHash: String?
    @State private var liftKickTask: Task<Void, Never>?
    @State private var hapticTask: Task<Void, Never>?
    @State private var heroDragY: CGFloat = 0
    @State private var crossedDismissThreshold = false
    @State private var containerWidth: CGFloat = 370
    @State private var actionPanelHeight: CGFloat = 186

    @State private var showCatalogPickerForCard: WalletCard?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var singlePhotoTargetHash: String?
    @State private var pickedApplySource: WalletSkinSource?
    @State private var showFolderPicker = false

    @State private var showRestoreConfirm = false
    @State private var restoreTargetCard: WalletCard?
    @State private var isRestoring = false
    @State private var restoreAlertTitle = ""
    @State private var restoreAlertMessage = ""
    @State private var showRestoreAlert = false

    private let stackStep: CGFloat = 76
    private let tuckedStep: CGFloat = 54
    private let headerStripHeight: CGFloat = 42

    // Calibrated Apple Wallet springs: crisp liftoff with gentle physical settle.
    private let walletSelectSpring = Animation.spring(duration: 0.50, bounce: 0.16)
    private let walletSwapSpring = Animation.spring(duration: 0.46, bounce: 0.13)
    private let walletFoldSpring = Animation.spring(duration: 0.44, bounce: 0.10)

    private var activeCard: WalletCard? {
        if let selectedCardHash, let match = cards.first(where: { $0.hash == selectedCardHash }) {
            return match
        }
        return cards.count == 1 ? cards.first : nil
    }

    private var isExpanded: Bool {
        activeCard != nil
    }

    private var dismissProgress: CGFloat {
        min(max(heroDragY / 130, 0), 1)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                compactStatusBar

                if isLoading && cards.isEmpty {
                    loadingStackPlaceholder
                } else if let scanError {
                    deniedView(message: scanError)
                } else if cards.isEmpty {
                    emptyView
                } else if displayStyle == .list {
                    walletListView
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                } else {
                    unifiedWalletDeck
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.top, isTabRoot ? 6 : 10)
            .padding(.bottom, isTabRoot ? 104 : 38)
            .animation(AppMotion.resolve(AppMotion.smooth, reduceMotion: reduceMotion), value: displayStyle)
        }
        .softTopNavigationEdge()
        .safeAreaInset(edge: .top, spacing: 0) {
            if isTabRoot {
                TabPageHeader(title: "wallet.cards.nav_title") {
                    TabHeaderCapsule {
                        if !cards.isEmpty {
                            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                ToolbarIconLabel(systemImage: "photo.on.rectangle.angled")
                                    .frame(width: 40, height: 38)
                                    .contentShape(Capsule())
                            }
                            .simultaneousGesture(TapGesture().onEnded {
                                singlePhotoTargetHash = nil
                            })
                            .buttonStyle(IconPressButtonStyle())
                            .accessibilityLabel("wallet.cards.bulk_photo")
                        }

                        Button {
                            Haptics.impact(.light, intensity: 0.55)
                            app.router.push(.walletAccess)
                        } label: {
                            ToolbarIconLabel(systemImage: "slider.horizontal.3")
                                .frame(width: 40, height: 38)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(IconPressButtonStyle())
                        .accessibilityLabel("wallet.access.nav_title")
                    }
                }
                .softTopHeaderBackdrop()
            }
        }
        .scrollDisabled(displayStyle == .stack && heroDragY > 2)
        .background(Theme.bgBase.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { proxy in
            max(220, proxy.size.width - Theme.pageMargin * 2)
        } action: { newWidth in
            if abs(newWidth - containerWidth) > 1 {
                containerWidth = newWidth
            }
        }
        .refreshable {
            await refresh(forceImages: true)
        }
        .modifier(WalletNavigationChromeModifier(
            isTabRoot: isTabRoot,
            hasCards: !cards.isEmpty,
            selectedPhotoItem: $selectedPhotoItem,
            onBulkPhotoTap: { singlePhotoTargetHash = nil },
            onAccessTap: {
                Haptics.impact(.light, intensity: 0.55)
                app.router.push(.walletAccess)
            }
        ))
        .task {
            await refresh(forceImages: false)
        }
        .onDisappear {
            liftKickTask?.cancel()
            hapticTask?.cancel()
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            let targetHash = singlePhotoTargetHash
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    pickedApplySource = .photo(image: image, title: String(localized: "wallet.photo.picked_title"))
                    if let targetHash {
                        selectCard(hash: targetHash)
                    }
                }
                selectedPhotoItem = nil
                singlePhotoTargetHash = nil
            }
        }
        .sheet(item: $pickedApplySource) { source in
            WalletApplySheet(source: source, preselectedHash: singlePhotoTargetHash ?? selectedCardHash) {
                Task { await refresh(forceImages: true) }
            }
        }
        .sheet(item: $showCatalogPickerForCard) { target in
            WalletQuickCatalogSheet { pickedCard, title, clean in
                selectedCardHash = target.hash
                pickedApplySource = .catalog(
                    card: pickedCard,
                    title: title,
                    asset: pickedCard.primaryImageAsset,
                    clean: clean
                )
            }
        }
        .confirmationDialog(
            "wallet.restore.confirm_title",
            isPresented: $showRestoreConfirm,
            titleVisibility: .visible
        ) {
            Button("wallet.restore.action", role: .destructive) {
                if let target = restoreTargetCard {
                    Task { await performRestore(for: target) }
                }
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
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task {
                let accepted = await WalletSkinEngine.shared.setCarrierFolder(url)
                if accepted {
                    Haptics.notify(.success)
                    app.showToast(String(localized: "wallet.access.relay_saved"), symbol: "checkmark.circle.fill")
                    await refresh(forceImages: true)
                } else {
                    Haptics.notify(.warning)
                    app.showToast(String(localized: "wallet.access.relay_invalid"), symbol: "exclamationmark.triangle", isDestructive: true)
                }
            }
        }
    }

    // MARK: - Unified Persistent Apple Wallet Deck

    private var unifiedWalletDeck: some View {
        let cardW = containerWidth
        let cardH = cardW / CardAspect.ratio
        let expanded = isExpanded
        let active = activeCard
        let others = active.map { act in cards.filter { $0.hash != act.hash } } ?? []
        let heroTop: CGFloat = (expanded && cards.count > 1) ? headerStripHeight : 0
        let panelTop: CGFloat = heroTop + cardH + 14
        let tuckedHeaderTop: CGFloat = panelTop + actionPanelHeight + 22
        let tuckedCardsTop: CGFloat = tuckedHeaderTop + 24

        let totalHeight: CGFloat = {
            if expanded {
                let deckTail = others.isEmpty
                    ? (panelTop + actionPanelHeight + 12)
                    : (tuckedCardsTop + CGFloat(max(0, others.count - 1)) * tuckedStep + 104)
                return deckTail
            } else {
                return cardH + CGFloat(max(0, cards.count - 1)) * stackStep + 34
            }
        }()

        return ZStack(alignment: .top) {
            // Top "All Cards" pill row (only when expanded with >1 card)
            if let active, cards.count > 1 {
                HStack {
                    Button {
                        foldStack()
                    } label: {
                        Label("wallet.stack.back", systemImage: "rectangle.stack")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.5))
                    }
                    .buttonStyle(ChipPressButtonStyle())

                    Spacer()

                    Button {
                        Haptics.selection()
                        app.router.push(.walletCard(card: active, sourceID: "wallet-card-\(active.hash)"))
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(IconPressButtonStyle())
                    .accessibilityLabel("home.menu.view_detail")
                }
                .opacity(1 - dismissProgress * 0.85)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(200)
            }

            // Action panel rising smoothly beneath the active hero card
            if let active {
                expandedActionPanel(for: active)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                        if abs(h - actionPanelHeight) > 1 && h > 60 {
                            actionPanelHeight = h
                        }
                    }
                    .offset(y: panelTop + dismissProgress * 18)
                    .opacity(Double(1 - dismissProgress * 1.15))
                    .scaleEffect(1 - dismissProgress * 0.03, anchor: .top)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .bottom).combined(with: .scale(scale: 0.96, anchor: .top)).combined(with: .opacity)
                    )
                    .zIndex(40)
            }

            // Label above tucked cards fan
            if expanded && !others.isEmpty {
                HStack {
                    Text("wallet.stack.other_cards")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.leading, 4)
                    Spacer()
                }
                .offset(y: tuckedHeaderTop - dismissProgress * 12)
                .opacity(Double(1 - dismissProgress * 0.7))
                .transition(.opacity)
                .zIndex(5)
            }

            // Persistent cards — every card flies smoothly between stack slot, hero slot, and tucked fan!
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                let isHero = active?.hash == card.hash
                let tuckedSlot = others.firstIndex(where: { $0.hash == card.hash })
                let isBottomTucked = tuckedSlot == max(0, others.count - 1)
                let isFrontStacked = index == cards.count - 1
                let isLifting = liftKickHash == card.hash && !reduceMotion

                let yOffset: CGFloat = {
                    if !stackVisible && !reduceMotion {
                        return CGFloat(index) * stackStep + 30
                    }
                    if isHero {
                        return heroTop + heroDragY - (isLifting ? 14 : 0)
                    }
                    if let slot = tuckedSlot {
                        let rest = tuckedCardsTop + CGFloat(slot) * tuckedStep
                        return rest - dismissProgress * 28
                    }
                    return CGFloat(index) * stackStep
                }()

                let cardScale: CGFloat = {
                    if isHero {
                        return (1 - dismissProgress * 0.045) + (isLifting ? 0.028 : 0)
                    }
                    if let slot = tuckedSlot {
                        let depth = CGFloat(max(0, others.count - 1 - slot))
                        return max(0.90, 1 - depth * 0.028) + dismissProgress * 0.015
                    }
                    return 1.0
                }()

                let tiltAngleX: Double = {
                    if reduceMotion { return 0 }
                    if isHero {
                        return isLifting ? -3.8 : Double(dismissProgress * 5.5)
                    }
                    return 0
                }()

                let maskHeight: CGFloat = {
                    if isHero || !expanded { return cardH }
                    return isBottomTucked ? 104 : 88
                }()

                let zValue: Double = {
                    if isHero { return 120 }
                    if let slot = tuckedSlot { return 10 + Double(slot) }
                    return Double(index)
                }()

                let shadowRadius: CGFloat = isHero ? (isLifting ? 26 : 20) : (isFrontStacked && !expanded ? 16 : 9)
                let shadowY: CGFloat = isHero ? (isLifting ? 14 : 10) : (isFrontStacked && !expanded ? 8 : -2)

                WalletStackPassCard(
                    card: card,
                    index: index,
                    appliedTitle: appliedRecords[card.hash]?.catalogCardTitle,
                    hasBackup: backupAvailable.contains(card.hash),
                    showOverlayHeader: expanded ? !isHero : !isFrontStacked,
                    reloadToken: reloadToken
                )
                .frame(width: cardW, height: cardH)
                .mask(alignment: .top) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .frame(width: cardW, height: maskHeight)
                }
                .zoomTransitionSource(id: "wallet-card-\(card.hash)", in: namespace ?? fallbackNamespace)
                .contentShape(WalletMaskClipShape(visibleHeight: maskHeight, cornerRadius: 16))
                .accessibilityIdentifier("walletCard-\(index)")
                .onTapGesture {
                    handleCardTap(card, isHero: isHero, wasExpanded: expanded)
                }
                .gesture(
                    isHero && cards.count > 1
                        ? DragGesture(minimumDistance: 10)
                            .onChanged { value in
                                let dy = value.translation.height
                                if dy >= 0 {
                                    heroDragY = dy * 0.82
                                    let shouldCross = dy > 74
                                    if shouldCross != crossedDismissThreshold {
                                        crossedDismissThreshold = shouldCross
                                        if shouldCross {
                                            Haptics.impact(.soft, intensity: 0.45)
                                        }
                                    }
                                } else {
                                    heroDragY = dy * 0.18
                                }
                            }
                            .onEnded { value in
                                let shouldFold = value.translation.height > 74 || value.predictedEndTranslation.height > 175
                                crossedDismissThreshold = false
                                if shouldFold {
                                    foldStack()
                                } else {
                                    Haptics.impact(.soft, intensity: 0.32)
                                    withAnimation(AppMotion.resolve(walletSelectSpring, reduceMotion: reduceMotion)) {
                                        heroDragY = 0
                                    }
                                }
                            }
                        : nil
                )
                .brightness((expanded && !isHero) ? (colorScheme == .dark ? -0.06 : -0.03) : 0)
                .opacity((stackVisible || reduceMotion) ? 1 : 0)
                .scaleEffect(cardScale, anchor: isHero ? .center : .top)
                .rotation3DEffect(.degrees(tiltAngleX), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                .offset(y: yOffset)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? (isHero ? 0.52 : 0.36) : (isHero ? 0.22 : 0.14)),
                    radius: shadowRadius,
                    x: 0,
                    y: shadowY
                )
                .zIndex(zValue)
                .animation(
                    AppMotion.resolve(
                        AppMotion.stage.delay(stackVisible ? 0 : Double(min(index, 6)) * 0.05),
                        reduceMotion: reduceMotion
                    ),
                    value: stackVisible
                )
            }

            // Quiet hint below stacked cards
            if !expanded {
                Text("wallet.stack.hint")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .offset(y: cardH + CGFloat(max(0, cards.count - 1)) * stackStep + 16)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .frame(width: cardW, height: totalHeight, alignment: .top)
    }

    // MARK: - Selection Choreography & Haptics

    private func handleCardTap(_ card: WalletCard, isHero: Bool, wasExpanded: Bool) {
        if isHero {
            Haptics.impact(.light, intensity: 0.55)
            app.router.push(.walletCard(card: card, sourceID: "wallet-card-\(card.hash)"))
            return
        }
        selectCard(hash: card.hash, isSwap: wasExpanded)
    }

    private func selectCard(hash: String, isSwap: Bool = false) {
        heroDragY = 0
        crossedDismissThreshold = false
        playCardSelectHaptic(isSwap: isSwap)

        let spring = isSwap ? walletSwapSpring : walletSelectSpring
        liftKickTask?.cancel()

        withAnimation(AppMotion.resolve(spring, reduceMotion: reduceMotion)) {
            selectedCardHash = hash
            if !reduceMotion {
                liftKickHash = hash
            }
        }

        // Release the momentary lift tilt & scale pop so the card settles crisply into the hero slot.
        if !reduceMotion {
            liftKickTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(155))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(duration: 0.34, bounce: 0.22)) {
                    if liftKickHash == hash {
                        liftKickHash = nil
                    }
                }
            }
        }
    }

    private func foldStack() {
        liftKickTask?.cancel()
        hapticTask?.cancel()
        crossedDismissThreshold = false
        Haptics.impact(.soft, intensity: 0.48)
        withAnimation(AppMotion.resolve(walletFoldSpring, reduceMotion: reduceMotion)) {
            heroDragY = 0
            liftKickHash = nil
            selectedCardHash = nil
        }
    }

    /// Two-stage physical pulse inspired by pulling a card out of a Wallet sleeve:
    /// crisp rigid liftoff followed by a gentle settling thud ~65ms later.
    private func playCardSelectHaptic(isSwap: Bool) {
        hapticTask?.cancel()
        Haptics.impact(isSwap ? .medium : .rigid, intensity: isSwap ? 0.58 : 0.68)
        hapticTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(isSwap ? 55 : 70))
            guard !Task.isCancelled else { return }
            Haptics.impact(.soft, intensity: isSwap ? 0.32 : 0.40)
        }
    }

    // MARK: - Expanded Action Panel

    private func expandedActionPanel(for active: WalletCard) -> some View {
        let applied = appliedRecords[active.hash]
        let hasBackup = backupAvailable.contains(active.hash)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(active.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .contentTransition(.opacity)
                    Text(active.detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 8)
                if hasBackup {
                    BadgeLabel(text: String(localized: "wallet.badge.backed_up"), tint: .accent)
                }
            }

            if let applied {
                let appliedSrcID = "wallet-applied-\(applied.walletHash)-\(applied.catalogCardID ?? "none")"
                let catalogCard = applied.catalogCardID.flatMap { app.catalogStore.catalog?.card($0) }
                Button {
                    if let catalogID = applied.catalogCardID {
                        Haptics.selection()
                        app.openCard(catalogID, sourceID: appliedSrcID)
                    }
                } label: {
                    HStack(spacing: 10) {
                        if let catalogCard {
                            RemoteCardImage(card: catalogCard, variant: .w480, clean: applied.clean && catalogCard.hasClean, cornerRadius: 5, showsRing: true)
                                .frame(width: 44)
                                .zoomTransitionSource(id: appliedSrcID, in: namespace ?? fallbackNamespace)
                        } else {
                            Image(systemName: "sparkles.rectangle.stack.fill")
                                .foregroundStyle(Theme.accent)
                        }
                        Text(String(format: String(localized: "wallet.card.applied_format"), locale: .current, applied.catalogCardTitle))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if applied.catalogCardID != nil {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(CardPressButtonStyle(pressedScale: 0.985, pressedBrightness: -0.01))
                .disabled(applied.catalogCardID == nil)
            }

            HStack(spacing: 10) {
                Button {
                    Haptics.impact(.medium, intensity: 0.65)
                    showCatalogPickerForCard = active
                } label: {
                    Label("wallet.stack.pick_catalog_short", systemImage: "square.grid.2x2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onAccentFill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                }
                .buttonStyle(CardPressButtonStyle(pressedScale: 0.97))

                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Label("wallet.stack.pick_photo_short", systemImage: "photo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                }
                .simultaneousGesture(TapGesture().onEnded {
                    Haptics.impact(.light, intensity: 0.55)
                    singlePhotoTargetHash = active.hash
                })
                .buttonStyle(CardPressButtonStyle(pressedScale: 0.97))
            }

            HStack(spacing: 10) {
                Button {
                    Haptics.impact(.light, intensity: 0.55)
                    restoreTargetCard = active
                    showRestoreConfirm = true
                } label: {
                    HStack(spacing: 6) {
                        if isRestoring {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        Text("wallet.restore.action")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(hasBackup ? Color.orange : Theme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(Theme.surfaceMuted.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(ChipPressButtonStyle())
                .disabled(!hasBackup || isRestoring)

                Button {
                    Haptics.selection()
                    app.router.push(.walletCard(card: active, sourceID: "wallet-card-\(active.hash)"))
                } label: {
                    Label("home.menu.view_detail", systemImage: "info.circle")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(Theme.surfaceMuted.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(ChipPressButtonStyle())
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
        .shadow(color: Theme.panelShadow, radius: 10, x: 0, y: 4)
    }

    // MARK: - Flat Card List Style

    private var walletListView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(format: String(localized: "wallet.cards.count_format"), locale: .current, cards.count))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                    Button {
                        Haptics.impact(.light, intensity: 0.55)
                        app.router.push(.walletCard(card: card, sourceID: "wallet-list-\(card.hash)"))
                    } label: {
                        walletListRow(card)
                    }
                    .buttonStyle(CardPressButtonStyle(pressedScale: 0.985, pressedBrightness: -0.01))
                    .opacity(stackVisible || reduceMotion ? 1 : 0)
                    .offset(y: stackVisible || reduceMotion ? 0 : 12)
                    .animation(
                        AppMotion.resolve(AppMotion.smooth.delay(Double(min(index, 6)) * 0.04), reduceMotion: reduceMotion),
                        value: stackVisible
                    )

                    if index < cards.count - 1 {
                        Divider().padding(.leading, 114)
                    }
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
            .shadow(color: Theme.panelShadow, radius: 8, x: 0, y: 2)

            Text("wallet.cards.footer")
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 4)
        }
    }

    private func walletListRow(_ card: WalletCard) -> some View {
        let applied = appliedRecords[card.hash]
        let hasBackup = backupAvailable.contains(card.hash)
        return HStack(spacing: 12) {
            WalletCardThumbnail(card: card, maxPixelSize: 420, cornerRadius: 8, reloadToken: reloadToken)
                .frame(width: 90)
                .zoomTransitionSource(id: "wallet-list-\(card.hash)", in: namespace ?? fallbackNamespace)

            VStack(alignment: .leading, spacing: 4) {
                Text(card.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Text(card.detail)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)

                if applied != nil || hasBackup {
                    HStack(spacing: 6) {
                        if let applied {
                            BadgeLabel(text: applied.catalogCardTitle, tint: .accent)
                        }
                        if hasBackup {
                            BadgeLabel(text: String(localized: "wallet.badge.backed_up"))
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            SettingsChevron()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - Compact Status Pill & Style Switcher

    private var compactStatusBar: some View {
        let ready = status?.isReady == true && scanError == nil
        let dotColor: Color = ready ? .green : (status?.hasHotdogConnectionFailure == true ? .red : .orange)
        return HStack(spacing: 10) {
            Button {
                Haptics.selection()
                app.router.push(.walletAccess)
            } label: {
                HStack(spacing: 9) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: dotColor.opacity(0.6), radius: 4)

                    Text(status?.summary ?? String(localized: "wallet.status.checking"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if !cards.isEmpty {
                        Text(String(format: String(localized: "wallet.stack.count_short"), locale: .current, cards.count))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Theme.surfaceMuted, in: Capsule())
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 13)
                .frame(height: 40)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.5))
                .shadow(color: Theme.panelShadow, radius: 6, x: 0, y: 2)
            }
            .buttonStyle(CardPressButtonStyle(pressedScale: 0.98))

            styleTogglePill
        }
    }

    private var styleTogglePill: some View {
        let isDark = colorScheme == .dark
        let thumbFill = isDark ? Color.white.opacity(0.18) : Theme.surfaceMuted
        let current = displayStyle

        return HStack(spacing: 2) {
            ForEach(WalletDisplayStyle.allCases) { option in
                let isSelected = current == option
                Button {
                    guard option != current else { return }
                    Haptics.selection()
                    withAnimation(AppMotion.resolve(AppMotion.snappy, reduceMotion: reduceMotion)) {
                        displayStyle = option
                        UserDefaults.standard.set(option.rawValue, forKey: WalletDisplayStyle.storageKey)
                        selectedCardHash = nil
                        heroDragY = 0
                        liftKickHash = nil
                    }
                } label: {
                    Image(systemName: option.symbol)
                        .font(.caption.weight(isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textTertiary)
                        .frame(width: 34, height: 32)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(thumbFill)
                                    .matchedGeometryEffect(id: "walletStyleThumb", in: styleToggleNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.accessibilityTitle)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(option == .stack ? "walletStyleStack" : "walletStyleList")
            }
        }
        .padding(3)
        .frame(height: 40)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.5))
        .shadow(color: Theme.panelShadow, radius: 6, x: 0, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("walletStyleToggle")
    }

    // MARK: - States

    private var loadingStackPlaceholder: some View {
        VStack(spacing: -140) {
            ForEach(0..<3, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.surfaceMuted)
                    .aspectRatio(CardAspect.ratio, contentMode: .fit)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
                    .opacity(0.65 + Double(idx) * 0.15)
            }
        }
        .overlay {
            HStack(spacing: 10) {
                ProgressView()
                Text("wallet.scanning")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .appGlassSurface(in: Capsule())
        }
    }

    private func deniedView(message: String) -> some View {
        VStack(spacing: 14) {
            SettingsIconWell(systemImage: "lock.shield.fill", tint: .orange, size: 52)
            Text("wallet.access.needed_title")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                Button {
                    showFolderPicker = true
                } label: {
                    Label("wallet.access.choose_relay", systemImage: "folder.badge.plus")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)

                Button {
                    app.router.push(.walletAccess)
                } label: {
                    Text("wallet.access.open_settings")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
    }

    private var emptyView: some View {
        EmptyStateView(
            systemImage: "wallet.pass",
            title: String(localized: "wallet.cards.empty_title"),
            message: String(localized: "wallet.cards.empty_message")
        ) {
            Button("common.retry") {
                Task { await refresh(forceImages: true) }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    // MARK: - Data loading & actions

    private func refresh(forceImages: Bool) async {
        isLoading = true
        scanError = nil
        let engine = WalletSkinEngine.shared
        status = await engine.accessStatus()
        appliedRecords = await engine.allAppliedRecords()
        do {
            let scanned = try await engine.scanCards()
            cards = scanned
            var backups = Set<String>()
            for card in scanned {
                if await engine.canRestoreOriginal(for: card) {
                    backups.insert(card.hash)
                }
            }
            backupAvailable = backups
            if let sel = selectedCardHash, !scanned.contains(where: { $0.hash == sel }) {
                selectedCardHash = nil
            }
            if forceImages {
                reloadToken += 1
                Haptics.impact(.soft, intensity: 0.5)
            }
            if !stackVisible {
                withAnimation(AppMotion.resolve(walletSelectSpring, reduceMotion: reduceMotion)) {
                    stackVisible = true
                }
            }
        } catch {
            cards = []
            backupAvailable = []
            scanError = error.localizedDescription
        }
        isLoading = false
    }

    private func performRestore(for card: WalletCard) async {
        isRestoring = true
        do {
            let result = try await WalletSkinEngine.shared.restoreOriginal(for: card)
            Haptics.notify(.success)
            reloadToken += 1
            await refresh(forceImages: false)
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

// MARK: - Single Pass Card in the Wallet Stack

private struct WalletStackPassCard: View {
    let card: WalletCard
    let index: Int
    let appliedTitle: String?
    let hasBackup: Bool
    let showOverlayHeader: Bool
    let reloadToken: Int

    @State private var image: UIImage?

    private var fallbackGradient: LinearGradient {
        let palettes: [[Color]] = [
            [Color(hex: "#0F4C5C"), Color(hex: "#2A9D8F")],
            [Color(hex: "#163A5F"), Color(hex: "#2B6CB0")],
            [Color(hex: "#1E293B"), Color(hex: "#475569")],
            [Color(hex: "#3D2C5E"), Color(hex: "#6B4E9B")],
            [Color(hex: "#5C2A2E"), Color(hex: "#9B4D54")],
        ]
        let pair = palettes[index % palettes.count]
        return LinearGradient(colors: pair, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                fallbackGradient
                    .overlay {
                        if !showOverlayHeader {
                            VStack {
                                Spacer()
                                HStack {
                                    Text(card.name)
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.white.opacity(0.92))
                                    Spacer()
                                    Image(systemName: "wave.3.right")
                                        .font(.title3)
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                .padding(.horizontal, 18)
                                .padding(.bottom, 16)
                            }
                            .transition(.opacity)
                        }
                    }
            }

            if showOverlayHeader {
                LinearGradient(
                    colors: [.black.opacity(0.55), .black.opacity(0.18), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 68)
                .allowsHitTesting(false)

                HStack(spacing: 8) {
                    Text(card.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)

                    Spacer(minLength: 6)

                    if hasBackup {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(5)
                            .background(.white.opacity(0.20), in: Circle())
                    }

                    if !card.detail.isEmpty {
                        Text(card.detail.components(separatedBy: " · ").last ?? card.detail)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.92))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .transition(.opacity)
            } else if image == nil, appliedTitle != nil {
                HStack(spacing: 6) {
                    Spacer()
                    if let appliedTitle {
                        Text(appliedTitle)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.32), in: Capsule())
                    }
                }
                .padding(14)
            }
        }
        .aspectRatio(CardAspect.ratio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            CardSpecularRim(cornerRadius: 16, isDark: true, lineWidth: 0.8)
        }
        .task(id: "\(card.hash)-\(reloadToken)") {
            let loaded = await WalletSkinEngine.shared.artworkImage(
                for: card,
                forceReload: reloadToken > 0,
                maxPixelSize: 1024
            )
            if !Task.isCancelled {
                image = loaded
            }
        }
    }
}

// MARK: - Navigation Chrome (Tab Root vs Pushed)

private struct WalletNavigationChromeModifier: ViewModifier {
    let isTabRoot: Bool
    let hasCards: Bool
    @Binding var selectedPhotoItem: PhotosPickerItem?
    let onBulkPhotoTap: () -> Void
    let onAccessTap: () -> Void

    func body(content: Content) -> some View {
        if isTabRoot {
            content
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(.visible, for: .tabBar)
        } else {
            content
                .navigationTitle("wallet.cards.nav_title")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar(.hidden, for: .tabBar)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if hasCards {
                            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                Image(systemName: "photo.on.rectangle.angled")
                            }
                            .simultaneousGesture(TapGesture().onEnded {
                                onBulkPhotoTap()
                            })
                            .accessibilityLabel("wallet.cards.bulk_photo")
                        }

                        Button {
                            onAccessTap()
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("wallet.access.nav_title")
                    }
                }
        }
    }
}

// MARK: - Hit-test Shape Matching Masked Card Region

private struct WalletMaskClipShape: Shape {
    var visibleHeight: CGFloat
    var cornerRadius: CGFloat

    var animatableData: CGFloat {
        get { visibleHeight }
        set { visibleHeight = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(visibleHeight, 0), rect.height)
        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: clamped))
    }
}

// MARK: - Quick Catalog Picker for Stack Actions

private struct WalletQuickCatalogSheet: View {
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
