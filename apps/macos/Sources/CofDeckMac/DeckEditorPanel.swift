import AppKit
import CofDeckCore
import SwiftUI

struct DeckEditorPanel: View {
    @Environment(\.colorScheme) private var colorScheme

    let coordinator: CofDeckCoordinator
    @ObservedObject var deck: DeckStore
    @ObservedObject var connection: ConnectionStore

    @State private var selectedPage: Int = 0
    @State private var showingPickerSheet: Bool = false
    @State private var editingTile: DeckTileWire?
    @State private var dropTargetSlotIndex: Int?
    @State private var hoveredSlotIndex: Int?

    private let slotsPerPage = 8
    private let totalPages = 3

    init(coordinator: CofDeckCoordinator) {
        self.coordinator = coordinator
        self._deck = ObservedObject(wrappedValue: coordinator.deck)
        self._connection = ObservedObject(wrappedValue: coordinator.connection)
    }

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow(palette: palette)
                pageSwitcherRow(palette: palette)
                deckGridCard(palette: palette)
                helperFooter(palette: palette)
            }
            .padding(24)
        }
        .background(palette.canvas)
        .onAppear {
            coordinator.ensureInstalledAppsLoaded()
        }
        .sheet(isPresented: $showingPickerSheet) {
            DeckTilePickerSheet(coordinator: coordinator, deck: deck)
        }
        .sheet(item: $editingTile) { tile in
            DeckTileEditSheet(coordinator: coordinator, tile: tile)
        }
    }

    // MARK: - Header Toolbar

    private func headerRow(palette: CofDeckPalette) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Deck Layout")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(palette.ink)

                HStack(spacing: 6) {
                    Text("\(deck.deckTiles.count) of \(DeckConfigStore.maxTiles) slots used")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.muted)

                    if let msg = deck.syncMessage {
                        Text("·")
                            .foregroundStyle(palette.muted)
                        Text(msg)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.caramel)
                            .lineLimit(1)
                    } else if let syncedAt = deck.lastSyncedAt {
                        Text("·")
                            .foregroundStyle(palette.muted)
                        Text("Synced \(CofDeckFormatters.relativeTime(syncedAt))")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.muted)
                    }
                }
            }

            Spacer(minLength: 8)

            Button {
                coordinator.refreshInstalledApps()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(deck.isScanningApps ? "Scanning…" : "Refresh Apps")
                }
            }
            .buttonStyle(CofDeckSecondaryButtonStyle(compact: true))
            .disabled(deck.isScanningApps)

            Button {
                coordinator.resetDeckToDefaults()
            } label: {
                Text("Reset Defaults")
            }
            .buttonStyle(CofDeckSecondaryButtonStyle(compact: true))

            Button {
                coordinator.pushDeckToAndroid()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Sync to Phone")
                }
            }
            .buttonStyle(CofDeckPrimaryButtonStyle(compact: true))
        }
    }

    // MARK: - Page Switcher

    private func pageSwitcherRow(palette: CofDeckPalette) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<totalPages, id: \.self) { page in
                let count = tileCount(onPage: page)
                let isSelected = (selectedPage == page)
                Button {
                    selectedPage = page
                } label: {
                    HStack(spacing: 6) {
                        Text("Page \(page + 1)")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("\(count)/\(slotsPerPage)")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelected ? Color(hex: 0xFBF9F5).opacity(0.22) : palette.surface)
                            )
                    }
                    .foregroundStyle(isSelected ? Color(hex: 0xFBF9F5) : palette.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSelected ? palette.caramel : palette.well)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isSelected ? Color.clear : palette.line, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            CofDeckPill(
                text: connection.connectedClientCount > 0 ? "Live Sync Active" : "Offline — Syncs on Connect",
                tint: connection.connectedClientCount > 0 ? palette.sage : palette.muted,
                dot: connection.connectedClientCount > 0
            )
        }
    }

    private func tileCount(onPage page: Int) -> Int {
        let start = page * slotsPerPage
        let end = min(deck.deckTiles.count, start + slotsPerPage)
        return max(0, end - start)
    }

    // MARK: - 4x2 Stream Deck Grid

    private func deckGridCard(palette: CofDeckPalette) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 4)
        let pageStart = selectedPage * slotsPerPage

        return CofDeckCard(padding: 18) {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(0..<slotsPerPage, id: \.self) { offset in
                    let globalIndex = pageStart + offset
                    let tile: DeckTileWire? = deck.deckTiles.indices.contains(globalIndex)
                        ? deck.deckTiles[globalIndex]
                        : nil

                    slotView(tile: tile, slotIndex: globalIndex, palette: palette)
                }
            }
        }
    }

    @ViewBuilder
    private func slotView(tile: DeckTileWire?, slotIndex: Int, palette: CofDeckPalette) -> some View {
        let isTargeted = (dropTargetSlotIndex == slotIndex)

        if let tile {
            filledKeycap(tile: tile, slotIndex: slotIndex, isTargeted: isTargeted, palette: palette)
                .draggable(tile.tileID)
                .dropDestination(for: String.self) { items, _ in
                    handleDrop(draggedTileIDs: items, ontoSlot: slotIndex)
                } isTargeted: { targeted in
                    dropTargetSlotIndex = targeted ? slotIndex : (dropTargetSlotIndex == slotIndex ? nil : dropTargetSlotIndex)
                }
        } else {
            emptyKeycap(slotIndex: slotIndex, isTargeted: isTargeted, palette: palette)
                .dropDestination(for: String.self) { items, _ in
                    handleDrop(draggedTileIDs: items, ontoSlot: slotIndex)
                } isTargeted: { targeted in
                    dropTargetSlotIndex = targeted ? slotIndex : (dropTargetSlotIndex == slotIndex ? nil : dropTargetSlotIndex)
                }
        }
    }

    private func filledKeycap(
        tile: DeckTileWire,
        slotIndex: Int,
        isTargeted: Bool,
        palette: CofDeckPalette
    ) -> some View {
        let isHovered = (hoveredSlotIndex == slotIndex)
        let tintBg = tileBackgroundTint(for: tile, palette: palette)

        return ZStack(alignment: .topTrailing) {
            Button {
                editingTile = tile
            } label: {
                VStack(spacing: 10) {
                    tileIconView(for: tile, palette: palette)

                    Text(tile.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .frame(height: 122)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(tintBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            isTargeted ? palette.caramel : (isHovered ? palette.caramel.opacity(0.55) : palette.line),
                            lineWidth: isTargeted ? 2 : 1
                        )
                )
            }
            .buttonStyle(.plain)

            if isHovered {
                HStack(spacing: 4) {
                    Button {
                        editingTile = tile
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(palette.surface))
                            .overlay(Circle().stroke(palette.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Edit tile")

                    Button {
                        coordinator.removeTile(id: tile.tileID)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.terracotta)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(palette.surface))
                            .overlay(Circle().stroke(palette.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Remove tile")
                }
                .padding(7)
            }
        }
        .onHover { hovering in
            hoveredSlotIndex = hovering ? slotIndex : (hoveredSlotIndex == slotIndex ? nil : hoveredSlotIndex)
        }
    }

    private func emptyKeycap(slotIndex: Int, isTargeted: Bool, palette: CofDeckPalette) -> some View {
        let canAddMore = deck.deckTiles.count < DeckConfigStore.maxTiles

        return Button {
            if canAddMore {
                showingPickerSheet = true
            }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isTargeted ? palette.caramel : palette.muted)
                Text("Add Tile")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.muted)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 122)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.well.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isTargeted ? palette.caramel : palette.line,
                        style: StrokeStyle(lineWidth: isTargeted ? 2 : 1, dash: isTargeted ? [] : [5, 4])
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!canAddMore)
    }

    private func tileBackgroundTint(for tile: DeckTileWire, palette: CofDeckPalette) -> Color {
        switch tile.actionID {
        case "url.open": return palette.urlTileTint
        case "file.open": return palette.fileTileTint
        default: return palette.appTileTint
        }
    }

    @ViewBuilder
    private func tileIconView(for tile: DeckTileWire, palette: CofDeckPalette) -> some View {
        if let bundleID = tile.iconBundleID, let icon = coordinator.uiIcon(for: bundleID) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 44, height: 44)
        } else {
            let (symbol, tint): (String, Color) = {
                switch tile.actionID {
                case "url.open": return ("globe", palette.sage)
                case "file.open": return ("folder.fill", palette.amber)
                default: return ("app.fill", palette.caramel)
                }
            }()
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(palette.surface.opacity(0.85))
                    .frame(width: 44, height: 44)
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
            }
        }
    }

    private func handleDrop(draggedTileIDs: [String], ontoSlot targetSlot: Int) -> Bool {
        guard let draggedID = draggedTileIDs.first,
              let sourceIndex = deck.deckTiles.firstIndex(where: { $0.tileID == draggedID }) else {
            return false
        }
        if deck.deckTiles.indices.contains(targetSlot) {
            guard sourceIndex != targetSlot else { return false }
            coordinator.swapTiles(at: sourceIndex, and: targetSlot)
            return true
        } else if !deck.deckTiles.isEmpty {
            let lastIndex = deck.deckTiles.count - 1
            guard sourceIndex != lastIndex else { return false }
            coordinator.moveTile(from: sourceIndex, to: lastIndex)
            return true
        }
        return false
    }

    private func helperFooter(palette: CofDeckPalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.draw")
                .font(.system(size: 12))
                .foregroundStyle(palette.muted)
            Text("Drag any tile onto another slot to swap positions. Click a tile to rename or remove it.")
                .font(.system(size: 12))
                .foregroundStyle(palette.muted)
        }
    }
}

// MARK: - Tile Picker Sheet (Apps / Web URL / File Bookmark)

private struct DeckTilePickerSheet: View {
    enum PickerTab: String, CaseIterable {
        case apps = "Apps"
        case url = "Web URL"
        case file = "File Bookmark"
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let coordinator: CofDeckCoordinator
    @ObservedObject var deck: DeckStore

    @State private var tab: PickerTab = .apps
    @State private var searchQuery: String = ""
    @State private var urlLabel: String = ""
    @State private var urlString: String = "https://"
    @State private var urlError: String?

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Add Deck Tile")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(palette.ink)
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(CofDeckSecondaryButtonStyle(compact: true))
            }

            HStack(spacing: 6) {
                ForEach(PickerTab.allCases, id: \.self) { item in
                    let active = (tab == item)
                    Button {
                        tab = item
                    } label: {
                        Text(item.rawValue)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(active ? Color(hex: 0xFBF9F5) : palette.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(active ? palette.caramel : palette.well)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            switch tab {
            case .apps:
                appsTab(palette: palette)
            case .url:
                urlTab(palette: palette)
            case .file:
                fileBookmarkTab(palette: palette)
            }
        }
        .padding(20)
        .frame(width: 520, height: 460)
        .background(palette.canvas)
    }

    private func appsTab(palette: CofDeckPalette) -> some View {
        let filtered: [MacAppCatalogEntry] = {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmed.isEmpty { return deck.installedApps }
            return deck.installedApps.filter {
                $0.displayName.lowercased().contains(trimmed) || $0.bundleID.lowercased().contains(trimmed)
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(palette.muted)
                TextField("Search installed Mac apps…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .foregroundStyle(palette.ink)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(palette.line, lineWidth: 1)
            )

            if deck.isScanningApps && deck.installedApps.isEmpty {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Scanning installed applications…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                Text("No matching apps found.")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filtered) { app in
                            Button {
                                coordinator.addAppTile(app)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    if let icon = coordinator.uiIcon(for: app.bundleID) {
                                        Image(nsImage: icon)
                                            .resizable()
                                            .aspectRatio(contentMode: .fit)
                                            .frame(width: 28, height: 28)
                                    } else {
                                        Image(systemName: "app.fill")
                                            .font(.system(size: 20))
                                            .foregroundStyle(palette.caramel)
                                            .frame(width: 28, height: 28)
                                    }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(app.displayName)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.ink)
                                        Text(app.bundleID)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(palette.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(palette.caramel)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(palette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(palette.line, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func urlTab(palette: CofDeckPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CofDeckCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tile Label")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.muted)
                        TextField("e.g. GitHub, Linear, Docs", text: $urlLabel)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Web URL (https:// or http://)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.muted)
                        TextField("https://example.com", text: $urlString)
                            .textFieldStyle(.roundedBorder)
                    }

                    if let urlError {
                        Text(urlError)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.terracotta)
                    }

                    HStack {
                        Spacer()
                        Button("Add Web Tile") {
                            let cleanLabel = urlLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                            let cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanLabel.isEmpty else {
                                urlError = "Please enter a label for the tile."
                                return
                            }
                            guard ActionExecutor.validateSafeWebURL(cleanURL) != nil else {
                                urlError = "Enter a valid http:// or https:// URL."
                                return
                            }
                            urlError = nil
                            coordinator.addURLTile(label: cleanLabel, urlString: cleanURL)
                            dismiss()
                        }
                        .buttonStyle(CofDeckPrimaryButtonStyle())
                    }
                }
            }
            Spacer()
        }
    }

    private func fileBookmarkTab(palette: CofDeckPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pre-approved local files & folders")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.muted)
                Spacer()
                Button {
                    pickFileBookmark()
                } label: {
                    Label("Add File / Folder…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(CofDeckSecondaryButtonStyle(compact: true))
            }

            if deck.fileBookmarks.isEmpty {
                CofDeckCard(padding: 18) {
                    VStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 24))
                            .foregroundStyle(palette.muted)
                        Text("No file bookmarks yet")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.ink)
                        Text("Register a local file or folder to allow Android to open it safely.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(deck.fileBookmarks) { entry in
                            HStack(spacing: 10) {
                                Image(systemName: "doc.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(palette.amber)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.bookmarkID)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.ink)
                                    Text(entry.path)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(palette.muted)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer()

                                Button("Add") {
                                    let displayName = entry.fileURL.lastPathComponent.isEmpty
                                        ? entry.bookmarkID
                                        : entry.fileURL.lastPathComponent
                                    coordinator.addBookmarkTile(label: displayName, bookmarkID: entry.bookmarkID)
                                    dismiss()
                                }
                                .buttonStyle(CofDeckPrimaryButtonStyle(compact: true))

                                Button {
                                    coordinator.removeFileBookmark(id: entry.bookmarkID)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.terracotta)
                                }
                                .buttonStyle(.plain)
                                .help("Delete bookmark")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(palette.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(palette.line, lineWidth: 1)
                            )
                        }
                    }
                }
            }
        }
    }

    private func pickFileBookmark() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Register Bookmark"
        if panel.runModal() == .OK, let url = panel.url {
            coordinator.addFileBookmark(url: url)
        }
    }
}

// MARK: - Tile Edit Sheet

private struct DeckTileEditSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let coordinator: CofDeckCoordinator
    let tile: DeckTileWire

    @State private var labelText: String

    init(coordinator: CofDeckCoordinator, tile: DeckTileWire) {
        self.coordinator = coordinator
        self.tile = tile
        self._labelText = State(initialValue: tile.label)
    }

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Edit Tile")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(palette.ink)
                Spacer()
                CofDeckPill(text: tile.actionID, tint: palette.caramel)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Label")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.muted)
                TextField("Tile label", text: $labelText)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Target")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.muted)
                Text(targetSummary)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.ink)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.well)
                    )
            }

            HStack {
                Button("Delete Tile") {
                    coordinator.removeTile(id: tile.tileID)
                    dismiss()
                }
                .buttonStyle(CofDeckSecondaryButtonStyle(destructive: true))

                Spacer()

                Button("Cancel") { dismiss() }
                    .buttonStyle(CofDeckSecondaryButtonStyle())

                Button("Save") {
                    coordinator.renameTile(id: tile.tileID, label: labelText)
                    dismiss()
                }
                .buttonStyle(CofDeckPrimaryButtonStyle())
                .disabled(labelText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
        .background(palette.canvas)
    }

    private var targetSummary: String {
        if let bundleID = tile.arguments["bundleID"] {
            return bundleID
        }
        if let url = tile.arguments["url"] {
            return url
        }
        if let bookmarkID = tile.arguments["bookmarkID"] {
            return "Bookmark: \(bookmarkID)"
        }
        return tile.arguments.map { "\($0.key)=\($0.value)" }.joined(separator: ", ")
    }
}
