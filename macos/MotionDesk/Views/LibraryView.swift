import AVFoundation
import AVKit
import AppKit
import Combine
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: MotionDeskStore

    private static let favoritesCollectionID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    let project: Project
    let miniPlayer: LibraryMiniPlayerController

    @State private var typeFilter: AssetType? = nil
    @State private var statusFilter: AssetStatus? = nil
    @State private var selectedAssetID: UUID?
    @State private var selectedCollectionID: UUID?
    @State private var assetSearchText = ""
    @State private var collectionSearchText = ""
    @State private var isShowingFileImporter = false
    @State private var renamingCollectionID: UUID?
    @State private var collectionNameDraft = ""
    @State private var pendingRemoval: MotionDeskRemovalRequest?
    @State private var expandedCollectionIDs: Set<UUID> = []
    @State private var thumbnailPickerAssetID: UUID?
    @State private var thumbnailPickerCollectionID: UUID?
    @AppStorage("motiondesk.library.unsortedExpanded") private var isUnsortedExpanded = false
    @FocusState private var focusedCollectionRenameID: UUID?
    @FocusState private var isCollectionSearchFocused: Bool
    @FocusState private var isAssetSearchFocused: Bool

    private var projectAssets: [Asset] {
        store.assets(for: project.id)
    }

    private var projectAssetsByID: [UUID: Asset] {
        Dictionary(uniqueKeysWithValues: projectAssets.map { ($0.id, $0) })
    }

    private var filteredAssets: [Asset] {
        projectAssets.filter { asset in
            matchesAssetFilters(asset)
        }
    }

    private var collections: [Collection] {
        store.collections(for: project.id).filter(matchesCollectionSearch)
    }

    private var sidebarCollectionItems: [LibrarySidebarCollectionItem] {
        collections.map { collection in
            LibrarySidebarCollectionItem(
                collection: collection,
                count: collection.assetIDs.reduce(into: 0) { partialResult, assetID in
                    if projectAssetsByID[assetID] != nil {
                        partialResult += 1
                    }
                },
                thumbnailAsset: collectionThumbnailAsset(for: collection)
            )
        }
    }

    private var favoriteAssets: [Asset] {
        filteredAssets.filter(\.isFavorite)
    }

    private var collectionAssetIDs: Set<UUID> {
        Set(store.collections(for: project.id).flatMap(\.assetIDs))
    }

    private var unsortedAssets: [Asset] {
        filteredAssets.filter { !collectionAssetIDs.contains($0.id) }
    }

    private var selectedCollection: Collection? {
        collections.first(where: { $0.id == selectedCollectionID }) ??
        store.collections(for: project.id).first(where: { $0.id == selectedCollectionID })
    }

    private var scopedAssets: [Asset] {
        if isFavoritesSelected {
            return favoriteAssets
        }
        if let selectedCollection {
            return assets(for: selectedCollection)
        }
        return filteredAssets
    }

    private var recentAssets: [Asset] {
        Array(
            scopedAssets
                .sorted {
                    let leftDate = $0.lastAccessedAt ?? $0.createdAt
                    let rightDate = $1.lastAccessedAt ?? $1.createdAt
                    if leftDate == rightDate {
                        return $0.createdAt > $1.createdAt
                    }
                    return leftDate > rightDate
                }
                .prefix(20)
        )
    }

    private var visibleCollectionGroups: [Collection] {
        if isFavoritesSelected {
            return []
        }
        if let selectedCollection {
            return [selectedCollection]
        }
        return collections
    }

    private var selectedAsset: Asset? {
        guard let selectedAssetID else { return nil }
        return store.asset(withID: selectedAssetID)
    }

    private var favoritesCollectionTitle: String {
        "Favourites"
    }

    private var isFavoritesSelected: Bool {
        selectedCollectionID == Self.favoritesCollectionID
    }

    private var selectedCollectionName: String? {
        if isFavoritesSelected {
            return favoritesCollectionTitle
        }
        return selectedCollection?.name
    }

    private var isChoosingThumbnail: Bool {
        thumbnailPickerAssetID != nil || thumbnailPickerCollectionID != nil
    }

    private var thumbnailPickerTargetAsset: Asset? {
        store.asset(withID: thumbnailPickerAssetID)
    }

    private var thumbnailPickerTargetCollection: Collection? {
        guard let thumbnailPickerCollectionID else { return nil }
        return store.collections(for: project.id).first(where: { $0.id == thumbnailPickerCollectionID })
    }

    private var libraryImageAssets: [Asset] {
        projectAssets
            .filter { $0.type == .image }
            .filter { assetSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.title.localizedCaseInsensitiveContains(assetSearchText) }
            .sorted { lhs, rhs in
                let leftDate = lhs.lastAccessedAt ?? lhs.createdAt
                let rightDate = rhs.lastAccessedAt ?? rhs.createdAt
                if leftDate == rightDate {
                    return lhs.createdAt > rhs.createdAt
                }
                return leftDate > rightDate
            }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
                collectionsSidebar
                    .frame(width: 250)

                mainBrowserColumn
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                assetDetailPanel
                    .frame(width: 286, alignment: .topLeading)
            }

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            selectFirstVisibleAssetIfNeeded()
            syncMiniPlayerSelection()
            if isFavoritesSelected {
                expandedCollectionIDs.remove(Self.favoritesCollectionID)
            }
        }
        .onChange(of: project.id) { _, _ in
            selectedCollectionID = nil
            selectedAssetID = nil
            renamingCollectionID = nil
            assetSearchText = ""
            collectionSearchText = ""
            expandedCollectionIDs = []
            selectFirstVisibleAssetIfNeeded()
            syncMiniPlayerSelection()
        }
        .onChange(of: collections.map(\.id)) { _, ids in
            if let selectedCollectionID, selectedCollectionID != Self.favoritesCollectionID, !ids.contains(selectedCollectionID) {
                self.selectedCollectionID = nil
            }
            if let renamingCollectionID, !ids.contains(renamingCollectionID) {
                self.renamingCollectionID = nil
            }
        }
        .onChange(of: filteredAssets.map(\.id)) { _, _ in
            selectFirstVisibleAssetIfNeeded()
            syncMiniPlayerSelection()
        }
        .onChange(of: assetSearchText) { _, _ in
            selectFirstVisibleAssetIfNeeded()
        }
        .onChange(of: typeFilter) { _, _ in
            selectFirstVisibleAssetIfNeeded()
        }
        .onChange(of: statusFilter) { _, _ in
            selectFirstVisibleAssetIfNeeded()
        }
        .onChange(of: selectedCollectionID) { _, newValue in
            if let newValue, newValue != Self.favoritesCollectionID {
                expandedCollectionIDs.insert(newValue)
            }
            selectedAssetID = nil
            syncMiniPlayerSelection()
        }
        .onChange(of: selectedAssetID) { _, _ in
            syncMiniPlayerSelection()
        }
        .onChange(of: focusedCollectionRenameID) { _, newValue in
            if newValue == nil {
                finalizeCollectionRenameIfNeeded()
            }
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: [.image, .movie, .video, .audio],
            allowsMultipleSelection: true
        ) { result in
            handleImport(result)
        }
        .overlay {
            if let request = pendingRemoval {
                MotionDeskRemovalConfirmationDialog(
                    name: request.name,
                    onConfirm: {
                        let action = request.onConfirm
                        self.pendingRemoval = nil
                        action()
                    },
                    onCancel: {
                        self.pendingRemoval = nil
                    }
                )
            }
        }
        .background(
            LibraryKeyboardMonitor(
                canHandle: canHandleLibraryKeyboardShortcuts,
                canHandleEscape: { thumbnailPickerAssetID != nil || thumbnailPickerCollectionID != nil },
                onPlayPause: {
                    guard let selectedAsset, isPlayable(selectedAsset) else { return }
                    playAsset(selectedAsset)
                },
                onPlaySelected: {
                    guard let selectedAsset else { return }
                    performPrimaryAction(for: selectedAsset)
                },
                onEscape: {
                    cancelThumbnailPicker()
                }
            )
        )
        .simultaneousGesture(
            TapGesture().onEnded {
                dismissSearchFocus()
                if renamingCollectionID != nil {
                    focusedCollectionRenameID = nil
                }
            }
        )
    }

    private var collectionsSidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Collections")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)

                    Spacer()

                    Text("\(collections.count + 1)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.7))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }

                collectionSearchField
            }

            ScrollView {
                LazyVStack(spacing: 10) {
                    if collectionSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        favoritesCollectionTitle.localizedCaseInsensitiveContains(collectionSearchText) {
                        favoritesSidebarRow
                    }

                    ForEach(sidebarCollectionItems) { item in
                        collectionSidebarRow(item)
                    }
                }
                .padding(.bottom, 6)
            }

            Button {
                createNewCollection()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                    Text("New Collection")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(Color.white.opacity(0.78))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.06), lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(PanelBackground())
    }

    private var mainBrowserColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isChoosingThumbnail {
                if let targetAsset = thumbnailPickerTargetAsset {
                    thumbnailPickerView(for: targetAsset)
                } else if let targetCollection = thumbnailPickerTargetCollection {
                    thumbnailPickerView(for: targetCollection)
                }
            } else {
                Text("All Assets")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)

                browserToolbar

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        recentSection

                        if isFavoritesSelected {
                            favoritesSection
                        } else {
                            ForEach(visibleCollectionGroups) { collection in
                                collapsibleCollectionSection(collection)
                            }
                        }

                        if selectedCollection == nil && !isFavoritesSelected {
                            unsortedSection
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
        .padding(20)
        .background(PanelBackground())
    }

    private var browserToolbar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        chipButton("All Types", isActive: typeFilter == nil) { typeFilter = nil }
                        ForEach(AssetType.allCases) { type in
                            chipButton(type.title, isActive: typeFilter == type) { typeFilter = type }
                        }
                    }
                }

                assetSearchField
            }

            HStack(spacing: 10) {
                chipButton("All Statuses", isActive: statusFilter == nil) { statusFilter = nil }
                ForEach(AssetStatus.allCases) { status in
                    chipButton(status.title, isActive: statusFilter == status) { statusFilter = status }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func thumbnailPickerView(for asset: Asset) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Choose Thumbnail")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("Select an image from the library for “\(asset.title)”. Press Escape to cancel.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.62))
                }

                Spacer()

                assetSearchField
            }

            if libraryImageAssets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No images available")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("Add or import an image asset to use it as a thumbnail.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.58))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    WindowedAssetGrid(assets: libraryImageAssets) { imageAsset in
                        thumbnailChoiceCard(imageAsset, targetAsset: asset)
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func thumbnailPickerView(for collection: Collection) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Choose Thumbnail")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("Select an image from the library for “\(collection.name)”. Press Escape to cancel.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.62))
                }

                Spacer()

                assetSearchField
            }

            if libraryImageAssets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No images available")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("Add or import an image asset to use it as a thumbnail.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.58))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    WindowedAssetGrid(assets: libraryImageAssets) { imageAsset in
                        thumbnailChoiceCard(imageAsset, targetCollection: collection)
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func thumbnailChoiceCard(_ imageAsset: Asset, targetAsset: Asset) -> some View {
        AssetCardView(
            asset: imageAsset,
            compact: false,
            isSelected: targetAsset.thumbnailAssetID == imageAsset.id,
            gradient: gradient(for: imageAsset),
            onOpen: {
                chooseThumbnail(imageAsset, for: targetAsset)
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            chooseThumbnail(imageAsset, for: targetAsset)
        }
    }

    private func thumbnailChoiceCard(_ imageAsset: Asset, targetCollection: Collection) -> some View {
        AssetCardView(
            asset: imageAsset,
            compact: false,
            isSelected: targetCollection.thumbnailAssetID == imageAsset.id,
            gradient: gradient(for: imageAsset),
            onOpen: {
                chooseThumbnail(imageAsset, for: targetCollection)
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            chooseThumbnail(imageAsset, for: targetCollection)
        }
    }

    private var collectionSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.5))

            TextField("Search collections", text: $collectionSearchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .focused($isCollectionSearchFocused)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
        )
    }

    private var assetSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.5))

            TextField("Search assets", text: $assetSearchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .focused($isAssetSearchFocused)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 260)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
        )
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(title: "Recent", subtitle: "\(recentAssets.count) items")

            if recentAssets.isEmpty {
                emptySectionLabel("No recent assets match the current filters.")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(recentAssets) { asset in
                            assetCard(asset, collectionID: selectedCollectionID)
                                .frame(width: 196)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var favoritesSidebarRow: some View {
        SidebarCollectionRow(
            title: favoritesCollectionTitle,
            countText: "\(favoriteAssets.count) assets",
            thumbnailAsset: favoriteAssets.first,
            isSelected: isFavoritesSelected,
            onTap: {
                if isFavoritesSelected {
                    selectedCollectionID = nil
                } else {
                    selectedAssetID = nil
                    selectedCollectionID = Self.favoritesCollectionID
                }
            }
        )
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(title: favoritesCollectionTitle, subtitle: "\(favoriteAssets.count) items")

            if favoriteAssets.isEmpty {
                emptySectionLabel("No favourite assets match the current filters.")
            } else {
                WindowedAssetGrid(assets: favoriteAssets) { asset in
                    assetCard(asset, collectionID: Self.favoritesCollectionID)
                }
            }
        }
    }

    private var collectionDetailPanel: some View {
        let title = selectedCollectionName ?? "Collection"
        let assets = scopedAssets
        let thumbnailAsset: Asset? = isFavoritesSelected ? favoriteAssets.first : selectedCollection.flatMap(collectionThumbnailAsset(for:))
        let folderCount = selectedCollection.map { collectionHierarchy(for: $0).folderCount } ?? 0

        return VStack(alignment: .leading, spacing: 16) {
            collectionThumbnail(asset: thumbnailAsset, isSelected: true, isHovered: false)
                .frame(height: 126)

            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)

                Text("\(assets.count) assets")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.62))
            }

            if let selectedCollection {
                HStack(spacing: 10) {
                    detailActionButton(title: "Rename", prominent: true) {
                        beginCollectionRename(selectedCollection)
                    }

                    Button {
                        beginThumbnailPicker(for: selectedCollection)
                    } label: {
                        Text("Edit Thumbnail")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.82))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(Color.white.opacity(0.06), lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(libraryImageAssets.isEmpty)
                }
            }

            detailMetaGroup(title: "Overview") {
                detailStatRow(label: "Visible assets", value: "\(assets.count)")
                if !isFavoritesSelected {
                    detailStatRow(label: "Folders", value: "\(folderCount)")
                }
                detailStatRow(label: "Contains favourites", value: "\(assets.filter(\.isFavorite).count)")
            }
        }
    }

    private var assetDetailPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(selectedAsset != nil ? "Asset" : "Collection")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)

                    Spacer()
                }

                if let asset = selectedAsset {
                    LibraryAssetMediaPreview(asset: asset)
                        .frame(height: 126)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(asset.title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)

                        Text(asset.type.title)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.62))

                        if !asset.labels.isEmpty {
                            detailTagCloud(tags: asset.labels.map(\.title))
                        }
                    }

                    HStack(spacing: 10) {
                        detailActionButton(title: "Play", prominent: true, isDisabled: !isPlayable(asset)) {
                            playAsset(asset)
                        }

                        detailActionButton(title: "Open", prominent: false) {
                            openAssetExternally(asset)
                        }
                    }

                    quickActionsRow(for: asset)
                        .padding(.bottom, 8)

                    detailMetaGroup(title: "Labels") {
                        assetLabelsEditor(for: asset)
                    }

                    detailMetaGroup(title: "In Collections") {
                        if containingCollections(for: asset).isEmpty {
                            emptyMetaLine("Not in a collection yet.")
                        } else {
                            detailTagCloud(tags: containingCollections(for: asset).map(\.name))
                        }
                    }

                    detailMetaGroup(title: "Usage") {
                        let usage = usageStats(for: asset)
                        detailStatRow(label: "Last used", value: usage.lastUsedLabel)
                        detailStatRow(label: "Times used", value: "\(usage.timesUsed)")
                        detailStatRow(label: "Used in", value: "\(usage.timesUsed) posts")
                    }

                    detailMetaGroup(title: "Details") {
                        detailStatRow(label: "Created", value: asset.createdAt.formatted(date: .abbreviated, time: .shortened))
                        interactiveDetailStatRow(
                            label: "Local file",
                            value: (asset.localFilePath as NSString).lastPathComponent,
                            onDoubleClick: {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: asset.localFilePath)])
                            }
                        )
                    }
                } else if selectedCollectionID != nil {
                    collectionDetailPanel
                } else {
                    Text("Select an asset to inspect it.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.58))
                }

                Spacer(minLength: 0)
            }
            .padding(18)
        }
        .background(PanelBackground())
    }

    private func collapsibleCollectionSection(_ collection: Collection) -> some View {
        let assets = assets(for: collection)
        let isExpanded = expandedCollectionIDs.contains(collection.id)
        let isSelected = selectedCollectionID == collection.id

        return VStack(alignment: .leading, spacing: 14) {
            Button {
                if isExpanded && selectedCollectionID == collection.id {
                    expandedCollectionIDs.remove(collection.id)
                    selectedCollectionID = nil
                } else if isExpanded {
                    expandedCollectionIDs.remove(collection.id)
                } else {
                    selectedCollectionID = collection.id
                    selectedAssetID = nil
                    expandedCollectionIDs.insert(collection.id)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))

                    Text(collection.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("\(assets.count)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.06)))

                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isSelected ? MotionDeskTheme.accent.opacity(0.12) : Color.white.opacity(isExpanded ? 0.05 : 0.035))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(
                                    isSelected
                                        ? MotionDeskTheme.accent.opacity(0.22)
                                        : Color.white.opacity(isExpanded ? 0.08 : 0.05),
                                    lineWidth: 1
                                )
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Rename") {
                    beginCollectionRename(collection)
                }

                Button("Edit Thumbnail") {
                    beginThumbnailPicker(for: collection)
                }
                .disabled(libraryImageAssets.isEmpty)

                Button("Remove") {
                    confirmCollectionRemoval(collection)
                }
            }

            if isExpanded {
                if assets.isEmpty {
                    emptySectionLabel("No assets in this collection match the current filters.")
                } else {
                    collectionAssetHierarchy(collection)
                }
            }
        }
    }

    private var unsortedSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                isUnsortedExpanded.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isUnsortedExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))

                    Text("Unsorted")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("\(unsortedAssets.count)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.06)))

                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(isUnsortedExpanded ? 0.05 : 0.035))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(isUnsortedExpanded ? 0.08 : 0.05), lineWidth: 1)
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isUnsortedExpanded {
                if unsortedAssets.isEmpty {
                    emptySectionLabel("Every filtered asset is already in a collection.")
                } else {
                    WindowedAssetGrid(assets: unsortedAssets) { asset in
                        assetCard(asset)
                    }
                }
            }
        }
    }

    private func sectionHeader(title: String, subtitle: String? = nil) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)

            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.5))
            }

            Spacer()
        }
    }

    private func collectionSidebarRow(_ item: LibrarySidebarCollectionItem) -> some View {
        let collection = item.collection
        let isSelected = selectedCollectionID == collection.id
        let thumbnailAsset = item.thumbnailAsset

        return Group {
            if renamingCollectionID == collection.id {
                HStack(spacing: 12) {
                    collectionSidebarThumbnail(asset: thumbnailAsset, isSelected: isSelected, isHovered: false)
                        .frame(width: 46, height: 46)

                    TextField("", text: $collectionNameDraft)
                        .focused($focusedCollectionRenameID, equals: collection.id)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .onSubmit {
                            commitCollectionRename(collection.id)
                        }
                        .onExitCommand {
                            cancelCollectionRename()
                        }

                    Spacer()
                }
                .padding(10)
                .background(rowBackground(isSelected: isSelected, isHovered: false))
            } else {
                SidebarCollectionRow(
                    title: collection.name,
                    countText: "\(item.count) assets",
                    thumbnailAsset: thumbnailAsset,
                    isSelected: isSelected,
                    onTap: {
                        selectedAssetID = nil
                        if selectedCollectionID == collection.id {
                            selectedCollectionID = nil
                        } else {
                            selectedCollectionID = collection.id
                        }
                    }
                )
            }
        }
        .contextMenu {
            Button("Rename") {
                beginCollectionRename(collection)
            }

            Button("Edit Thumbnail") {
                beginThumbnailPicker(for: collection)
            }
            .disabled(libraryImageAssets.isEmpty)

            Button("Remove") {
                confirmCollectionRemoval(collection)
            }
        }
    }

    private func rowBackground(isSelected: Bool, isHovered: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(
                isSelected
                    ? MotionDeskTheme.accent.opacity(0.14)
                    : (isHovered ? MotionDeskTheme.hoverFill(.soft) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        isSelected
                            ? MotionDeskTheme.accent.opacity(0.3)
                            : (isHovered ? MotionDeskTheme.hoverBorder(.soft) : Color.white.opacity(0.05)),
                        lineWidth: 1
                    )
            )
    }

    private func detailActionButton(title: String, prominent: Bool, isDisabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(prominent ? .white : Color.white.opacity(0.82))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(prominent ? MotionDeskTheme.accent : Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(prominent ? MotionDeskTheme.accent.opacity(0.18) : Color.white.opacity(0.06), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
    }

    private func quickActionsRow(for asset: Asset) -> some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(store.collections(for: project.id)) { collection in
                    Button(collection.name) {
                        _ = store.addAsset(asset.id, to: collection.id)
                    }
                    .disabled(collection.assetIDs.contains(asset.id))
                }
            } label: {
                quickActionIcon("folder.badge.plus")
            }
            .menuStyle(.borderlessButton)

            Button {
                store.toggleAssetLabel(assetID: asset.id, label: .best)
            } label: {
                quickActionIcon("checkmark.circle", isActive: asset.labels.contains(.best))
            }
            .buttonStyle(.plain)

            quickActionIcon("sparkles", isActive: false)

            Button {
                store.toggleAssetFavorite(assetID: asset.id)
            } label: {
                quickActionIcon(asset.isFavorite ? "star.fill" : "star", isActive: asset.isFavorite)
            }
            .buttonStyle(.plain)

            Menu {
                Button("Choose Thumbnail") {
                    beginThumbnailPicker(for: asset)
                }
            } label: {
                quickActionIcon("photo.stack")
            }
            .menuStyle(.borderlessButton)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: asset.localFilePath)])
            } label: {
                quickActionIcon("folder")
            }
            .buttonStyle(.plain)
        }
    }

    private func quickActionIcon(_ systemName: String, isActive: Bool = false) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isActive ? .white : Color.white.opacity(0.78))
            .frame(width: 34, height: 34)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? MotionDeskTheme.accent.opacity(0.18) : Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isActive ? MotionDeskTheme.accent.opacity(0.28) : Color.white.opacity(0.06), lineWidth: 1)
                    )
            )
    }

    private func assetLabelsEditor(for asset: Asset) -> some View {
        HStack(spacing: 8) {
            ForEach(AssetStatus.allCases) { label in
                Button {
                    store.toggleAssetLabel(assetID: asset.id, label: label)
                } label: {
                    FilterChip(title: label.title, active: asset.labels.contains(label))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detailTagCloud(tags: [String]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 74, maximum: 140), spacing: 8, alignment: .leading)],
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(tags, id: \.self) { tag in
                TagChip(title: tag)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func interactiveDetailStatRow(label: String, value: String, onDoubleClick: @escaping () -> Void) -> some View {
        detailStatRow(label: label, value: value)
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: onDoubleClick)
    }

    private func canHandleLibraryKeyboardShortcuts() -> Bool {
        guard renamingCollectionID == nil else { return false }
        guard selectedAsset != nil else { return false }
        guard !isAssetSearchFocused, !isCollectionSearchFocused else { return false }
        if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
            return false
        }
        return true
    }

    private func dismissSearchFocus() {
        isAssetSearchFocused = false
        isCollectionSearchFocused = false
    }

    private func beginThumbnailPicker(for asset: Asset) {
        dismissSearchFocus()
        thumbnailPickerCollectionID = nil
        thumbnailPickerAssetID = asset.id
    }

    private func beginThumbnailPicker(for collection: Collection) {
        dismissSearchFocus()
        thumbnailPickerAssetID = nil
        thumbnailPickerCollectionID = collection.id
    }

    private func cancelThumbnailPicker() {
        thumbnailPickerAssetID = nil
        thumbnailPickerCollectionID = nil
    }

    private func chooseThumbnail(_ thumbnailAsset: Asset, for asset: Asset) {
        store.setAssetThumbnail(assetID: asset.id, thumbnailAssetID: thumbnailAsset.id)
        selectedAssetID = asset.id
        thumbnailPickerAssetID = nil
        thumbnailPickerCollectionID = nil
    }

    private func chooseThumbnail(_ thumbnailAsset: Asset, for collection: Collection) {
        store.setCollectionThumbnail(collectionID: collection.id, assetID: thumbnailAsset.id)
        selectedCollectionID = collection.id
        thumbnailPickerAssetID = nil
        thumbnailPickerCollectionID = nil
    }

    private func performPrimaryAction(for asset: Asset) {
        if isPlayable(asset) {
            playAsset(asset)
        } else {
            openAssetExternally(asset)
        }
    }

    private func finalizeCollectionRenameIfNeeded() {
        guard let renamingCollectionID else { return }
        let trimmed = collectionNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            cancelCollectionRename()
        } else {
            commitCollectionRename(renamingCollectionID)
        }
    }

    private func detailMetaGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.58))

            content()
        }
    }

    private func detailStatRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.52))

            Spacer()

            Text(value)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
        }
    }

    private func emptyMetaLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.56))
    }

    private func chipButton(_ title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FilterChip(title: title, active: isActive)
        }
        .buttonStyle(.plain)
    }

    private func emptySectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Color.white.opacity(0.58))
    }

    private func assets(for collection: Collection) -> [Asset] {
        collection.assetIDs.compactMap { projectAssetsByID[$0] }.filter(matchesAssetFilters)
    }

    @ViewBuilder
    private func collectionAssetHierarchy(_ collection: Collection) -> some View {
        let hierarchy = collectionHierarchy(for: collection)

        if !hierarchy.rootAssets.isEmpty {
            CollectionAssetGrid(assets: hierarchy.rootAssets) { asset in
                assetCard(asset, collectionID: collection.id, compact: true)
            }
        }

        if !hierarchy.folders.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(hierarchy.folders) { folder in
                    folderSection(folder, collectionID: collection.id)
                }
            }
        }
    }

    private func folderSection(_ folder: LibraryCollectionFolder, collectionID: UUID, depth: Int = 0) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.72))

                    Text(folder.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("\(folder.assetCount)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.06)))

                    Spacer()
                }
                .padding(.leading, CGFloat(depth) * 12)

                if !folder.assets.isEmpty {
                    CollectionAssetGrid(assets: folder.assets) { asset in
                        assetCard(asset, collectionID: collectionID, compact: true)
                    }
                    .padding(.leading, CGFloat(depth) * 12)
                }

                if !folder.children.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(folder.children) { child in
                            folderSection(child, collectionID: collectionID, depth: depth + 1)
                        }
                    }
                }
            }
        )
    }

    private func collectionHierarchy(for collection: Collection) -> LibraryCollectionHierarchy {
        let filteredCollectionAssets = collection.assetIDs.compactMap { assetID -> Asset? in
            guard let asset = projectAssetsByID[assetID], matchesAssetFilters(asset) else { return nil }
            return asset
        }

        let rootAssets = filteredCollectionAssets.filter { asset in
            folderPath(for: asset, in: collection) == nil
        }

        let grouped = Dictionary(grouping: filteredCollectionAssets.filter { folderPath(for: $0, in: collection) != nil }) { asset in
            folderPath(for: asset, in: collection) ?? ""
        }

        return LibraryCollectionHierarchy(
            rootAssets: rootAssets,
            folders: buildFolderNodes(from: grouped, prefix: nil)
        )
    }

    private func buildFolderNodes(from groupedAssets: [String: [Asset]], prefix: String?) -> [LibraryCollectionFolder] {
        let currentPrefix = prefix.map { $0 + "/" } ?? ""
        let childNames = Set(groupedAssets.keys.compactMap { path -> String? in
            guard path.hasPrefix(currentPrefix) else { return nil }
            let remainder = String(path.dropFirst(currentPrefix.count))
            guard !remainder.isEmpty else { return nil }
            return remainder.split(separator: "/", maxSplits: 1).first.map(String.init)
        })

        return childNames.sorted().map { childName in
            let childPath = prefix.map { $0 + "/" + childName } ?? childName
            let directAssets = groupedAssets[childPath, default: []]
                .sorted { $0.createdAt > $1.createdAt }
            let children = buildFolderNodes(from: groupedAssets, prefix: childPath)

            return LibraryCollectionFolder(
                path: childPath,
                name: childName,
                assets: directAssets,
                children: children
            )
        }
    }

    private func folderPath(for asset: Asset, in collection: Collection) -> String? {
        let raw = collection.assetFolderPaths[asset.id.uuidString]
        let trimmed = raw?.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private func matchesCollectionSearch(_ collection: Collection) -> Bool {
        let query = collectionSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return collection.name.localizedCaseInsensitiveContains(query)
    }

    private func matchesAssetFilters(_ asset: Asset) -> Bool {
        (typeFilter == nil || asset.type == typeFilter) &&
        (statusFilter == nil || asset.labels.contains(statusFilter!)) &&
        (assetSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || asset.title.localizedCaseInsensitiveContains(assetSearchText))
    }

    private func toggleCollectionExpansion(_ collection: Collection) {
        if expandedCollectionIDs.contains(collection.id) {
            expandedCollectionIDs.remove(collection.id)
        } else {
            expandedCollectionIDs.insert(collection.id)
        }
    }

    private func selectFirstVisibleAssetIfNeeded() {
        let visibleIDs = Set(scopedAssets.map(\.id))
        if let selectedAssetID, visibleIDs.contains(selectedAssetID) {
            return
        }
        if selectedCollectionID != nil {
            self.selectedAssetID = nil
        } else {
            self.selectedAssetID = filteredAssets.first?.id
        }
    }

    private func syncMiniPlayerSelection() {
        miniPlayer.syncSelection(selectedAsset)
    }

    private func containingCollections(for asset: Asset) -> [Collection] {
        var collections = store.collections(for: project.id).filter { $0.assetIDs.contains(asset.id) }
        if asset.isFavorite {
            collections.insert(
                Collection(
                    id: Self.favoritesCollectionID,
                    projectID: project.id,
                    name: favoritesCollectionTitle,
                    assetIDs: [asset.id],
                    thumbnailAssetID: asset.id
                ),
                at: 0
            )
        }
        return collections
    }

    private func usageStats(for asset: Asset) -> (timesUsed: Int, lastUsedLabel: String) {
        let assetPosts = store.posts(for: project.id).filter { $0.assetID == asset.id }
        let lastDate = assetPosts.compactMap { $0.postedAt ?? $0.scheduledAt }.max()
        let label = lastDate?.formatted(date: .abbreviated, time: .shortened) ?? "Never"
        return (assetPosts.count, label)
    }

    private func playAsset(_ asset: Asset) {
        store.markAssetAccessed(asset.id)
        miniPlayer.togglePlayback(for: asset)
    }

    private func isPlayable(_ asset: Asset?) -> Bool {
        guard let asset else { return false }
        return asset.type == .audio || asset.type == .video
    }

    private func collectionThumbnailAsset(for collection: Collection) -> Asset? {
        let collectionAssets = collection.assetIDs.compactMap { projectAssetsByID[$0] }
        if let thumbnailAssetID = collection.thumbnailAssetID,
           let asset = collectionAssets.first(where: { $0.id == thumbnailAssetID }) {
            return asset
        }
        return collectionAssets.first
    }

    private func collectionThumbnail(asset: Asset?, isSelected: Bool, isHovered: Bool) -> some View {
        ZStack {
            LibraryAssetMediaPreview(
                asset: asset,
                accentGradient: asset.map(gradient(for:)),
                borderColor: isSelected ? MotionDeskTheme.accent.opacity(0.28) : (isHovered ? MotionDeskTheme.hoverBorder(.soft) : Color.white.opacity(0.06)),
                highlightOpacity: isHovered ? 0.04 : 0.02
            )

            if asset == nil {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func collectionSidebarThumbnail(asset: Asset?, isSelected: Bool, isHovered: Bool) -> some View {
        ZStack {
            LibrarySidebarThumbnailPreview(
                asset: asset,
                borderColor: isSelected ? MotionDeskTheme.accent.opacity(0.28) : (isHovered ? MotionDeskTheme.hoverBorder(.soft) : Color.white.opacity(0.06)),
                highlightOpacity: isHovered ? 0.04 : 0.02
            )

            if asset == nil {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func iconActionButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.06))
                )
        }
        .buttonStyle(.plain)
    }

    private func sectionActionButton(systemName: String, isDisabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isDisabled ? Color.white.opacity(0.24) : Color.white.opacity(0.75))
                .frame(width: 24, height: 24)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isDisabled ? 0.03 : 0.06))
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(isDisabled ? 0.03 : 0.06), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    private func createNewCollection() {
        let newCollection = store.createCollection(projectID: project.id, name: "New Collection", assetIDs: [])
        selectedCollectionID = newCollection.id
        selectedAssetID = nil
        beginCollectionRename(newCollection)
        expandedCollectionIDs.insert(newCollection.id)
    }

    private func beginCollectionRename(_ collection: Collection) {
        renamingCollectionID = collection.id
        collectionNameDraft = collection.name
        focusedCollectionRenameID = collection.id
    }

    private func commitCollectionRename(_ collectionID: UUID) {
        store.renameCollection(collectionID: collectionID, name: collectionNameDraft)
        renamingCollectionID = nil
        collectionNameDraft = ""
        focusedCollectionRenameID = nil
    }

    private func cancelCollectionRename() {
        renamingCollectionID = nil
        collectionNameDraft = ""
        focusedCollectionRenameID = nil
    }

    private func confirmCollectionRemoval(_ collection: Collection) {
        pendingRemoval = MotionDeskRemovalRequest(name: collection.name) {
            removeCollection(collection)
        }
    }

    private func removeCollection(_ collection: Collection) {
        store.removeCollection(collection.id)
        expandedCollectionIDs.remove(collection.id)
        if selectedCollectionID == collection.id {
            selectedCollectionID = nil
        }
    }

    private func confirmAssetRemoval(_ asset: Asset, from collectionID: UUID?) {
        pendingRemoval = MotionDeskRemovalRequest(name: asset.title) {
            removeAsset(asset, from: collectionID)
        }
    }

    private func removeAsset(_ asset: Asset, from collectionID: UUID?) {
        if collectionID == Self.favoritesCollectionID {
            store.setAssetFavorite(assetID: asset.id, isFavorite: false)
        } else if let collectionID {
            store.removeAsset(asset.id, from: collectionID)
        } else {
            store.removeAssetFromLibrary(asset.id)
        }
        selectFirstVisibleAssetIfNeeded()
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            store.importDroppedItems(from: urls, into: project.id)
            selectFirstVisibleAssetIfNeeded()
        case .failure:
            break
        }
    }

    private func openAssetExternally(_ asset: Asset) {
        store.markAssetAccessed(asset.id)
        NSWorkspace.shared.open(URL(fileURLWithPath: asset.localFilePath))
    }

    private func handleAssetDrop(providers: [NSItemProvider], into collectionID: UUID) -> Bool {
        guard !providers.isEmpty else { return false }

        for provider in providers where provider.canLoadObject(ofClass: NSString.self) {
            provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let rawValue = object as? NSString, let assetID = UUID(uuidString: rawValue as String) else { return }
                Task { @MainActor in
                    _ = store.addAsset(assetID, to: collectionID)
                }
            }
            return true
        }

        return false
    }

    private func detailField(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.6))

            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.05), lineWidth: 1)
                        )
                )
        }
    }

    private func color(for status: AssetStatus) -> Color {
        switch status {
        case .unused:
            return Color(red: 0.44, green: 0.48, blue: 0.56)
        case .used:
            return MotionDeskTheme.accent
        case .best:
            return MotionDeskTheme.success
        }
    }

    private func gradient(for asset: Asset) -> [Color] {
        switch asset.type {
        case .video:
            return [Color(red: 0.18, green: 0.34, blue: 0.48), Color(red: 0.05, green: 0.11, blue: 0.18)]
        case .image:
            return [Color(red: 0.24, green: 0.27, blue: 0.34), Color(red: 0.08, green: 0.10, blue: 0.16)]
        case .audio:
            return [Color(red: 0.12, green: 0.24, blue: 0.18), Color(red: 0.05, green: 0.11, blue: 0.09)]
        }
    }

    private func assetCard(_ asset: Asset, collectionID: UUID? = nil, compact: Bool = false) -> some View {
        AssetCardView(
            asset: asset,
            compact: compact,
            isSelected: selectedAssetID == asset.id,
            gradient: gradient(for: asset),
            onOpen: {
                performPrimaryAction(for: asset)
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedAssetID = asset.id
        }
        .onTapGesture(count: 2) {
            selectedAssetID = asset.id
            performPrimaryAction(for: asset)
        }
        .contextMenu {
            Button("Remove") {
                confirmAssetRemoval(asset, from: collectionID)
            }

            Menu("Move To…") {
                ForEach(store.collections(for: project.id)) { collection in
                    Button(collection.name) {
                        _ = store.addAsset(asset.id, to: collection.id)
                    }
                    .disabled(collection.assetIDs.contains(asset.id))
                }
            }
        }
        .onDrag {
            NSItemProvider(object: asset.id.uuidString as NSString)
        }
    }
}

private struct AssetCardView: View {
    let asset: Asset
    let compact: Bool
    let isSelected: Bool
    let gradient: [Color]
    let onOpen: () -> Void

    @State private var isHovered = false

    private var cardFill: Color {
        if isSelected {
            return MotionDeskTheme.accent.opacity(0.14)
        }
        if isHovered {
            return MotionDeskTheme.hoverFill(.full)
        }
        return MotionDeskTheme.panelFill
    }

    private var borderColor: Color {
        if isSelected {
            return MotionDeskTheme.accent.opacity(0.55)
        }
        if isHovered {
            return MotionDeskTheme.hoverBorder(.full)
        }
        return Color.white.opacity(0.06)
    }

    private var previewBorderColor: Color {
        if isSelected {
            return MotionDeskTheme.accent.opacity(0.35)
        }
        if isHovered {
            return MotionDeskTheme.hoverBorder(.soft)
        }
        return Color.white.opacity(0.07)
    }

    private var previewHeight: CGFloat {
        compact ? 96 : 120
    }

    private var outerPadding: CGFloat {
        compact ? 10 : 12
    }

    private var titleFontSize: CGFloat {
        compact ? 12 : 13
    }

    private var metaFontSize: CGFloat {
        compact ? 10 : 11
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            ZStack(alignment: .bottomTrailing) {
                LibraryAssetMediaPreview(
                    asset: asset,
                    accentGradient: gradient,
                    borderColor: previewBorderColor,
                    highlightOpacity: isHovered ? 0.04 : 0.02
                )
                    .frame(height: previewHeight)

                Button(action: onOpen) {
                    Image(systemName: asset.type == .video ? "play.fill" : asset.type == .audio ? "waveform" : "photo")
                        .font(.system(size: compact ? 9 : 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(compact ? 8 : 10)
                        .background(
                            Circle()
                                .fill(Color.black.opacity(0.42))
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .padding(compact ? 8 : 10)
            }

            VStack(alignment: .leading, spacing: compact ? 5 : 6) {
                Text(asset.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(asset.type.title)
                    .font(.system(size: metaFontSize))
                    .foregroundStyle(Color.white.opacity(0.58))

                HStack(spacing: 6) {
                    ForEach(asset.tags.prefix(2), id: \.self) { tag in
                        TagChip(title: tag)
                    }
                }
            }
        }
        .padding(outerPadding)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(borderColor, lineWidth: 1)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(MotionDeskTheme.accent.opacity(isSelected ? 0.18 : 0), lineWidth: 3)
                        .blur(radius: 10)
                )
                .overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHovered ? MotionDeskTheme.hoverHighlightOpacity(.full) : 0.03),
                                    Color.clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
        )
        .shadow(color: Color.black.opacity(isHovered ? MotionDeskTheme.hoverShadow(.full) : 0.14), radius: isHovered ? 12 : 8, y: 4)
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }
}

private enum LibraryPreviewCache {
    private static let imageCache = NSCache<NSString, NSImage>()
    private static let sidebarThumbnailCache = NSCache<NSString, NSImage>()

    static func image(for url: URL, maxPixelSize: Int = 640) -> NSImage? {
        let key = "image:\(maxPixelSize):\(url.path)" as NSString
        if let cached = imageCache.object(forKey: key) {
            return cached
        }
        guard let image = imageThumbnail(for: url, maxPixelSize: maxPixelSize) ?? NSImage(contentsOf: url) else {
            return nil
        }
        imageCache.setObject(image, forKey: key)
        return image
    }

    static func videoThumbnail(for url: URL) -> NSImage? {
        let key = "video:\(url.path)" as NSString
        if let cached = imageCache.object(forKey: key) {
            return cached
        }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 360)

        guard let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: .zero)
        imageCache.setObject(image, forKey: key)
        return image
    }

    static func sidebarThumbnail(for asset: Asset) -> NSImage? {
        let url = URL(fileURLWithPath: asset.localFilePath)
        let key = "sidebar:\(asset.type.rawValue):\(url.path)" as NSString
        if let cached = sidebarThumbnailCache.object(forKey: key) {
            return cached
        }

        let image: NSImage?
        switch asset.type {
        case .image:
            image = imageThumbnail(for: url, maxPixelSize: 128)
        case .video:
            image = videoThumbnail(for: url, maximumSize: CGSize(width: 128, height: 128))
        case .audio:
            image = nil
        }

        if let image {
            sidebarThumbnailCache.setObject(image, forKey: key)
        }
        return image
    }

    private static func imageThumbnail(for url: URL, maxPixelSize: Int) -> NSImage? {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let cgImage = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
                ] as CFDictionary
            )
        else {
            return nil
        }

        return NSImage(cgImage: cgImage, size: .zero)
    }

    private static func videoThumbnail(for url: URL, maximumSize: CGSize) -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maximumSize

        guard let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: .zero)
    }
}

private struct LibrarySidebarCollectionItem: Identifiable {
    let collection: Collection
    let count: Int
    let thumbnailAsset: Asset?

    var id: UUID { collection.id }
}

private struct SidebarCollectionRow: View {
    let title: String
    let countText: String
    let thumbnailAsset: Asset?
    let isSelected: Bool
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                LibrarySidebarThumbnailContainer(
                    asset: thumbnailAsset,
                    isSelected: isSelected,
                    isHovered: isHovered
                )
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(countText)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.56))
                }

                Spacer(minLength: 0)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        isSelected
                            ? MotionDeskTheme.accent.opacity(0.14)
                            : (isHovered ? MotionDeskTheme.hoverFill(.soft) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(
                                isSelected
                                    ? MotionDeskTheme.accent.opacity(0.3)
                                    : (isHovered ? MotionDeskTheme.hoverBorder(.soft) : Color.white.opacity(0.05)),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct LibrarySidebarThumbnailContainer: View {
    let asset: Asset?
    let isSelected: Bool
    let isHovered: Bool

    var body: some View {
        ZStack {
            LibrarySidebarThumbnailPreview(
                asset: asset,
                borderColor: isSelected ? MotionDeskTheme.accent.opacity(0.28) : (isHovered ? MotionDeskTheme.hoverBorder(.soft) : Color.white.opacity(0.06)),
                highlightOpacity: isHovered ? 0.04 : 0.02
            )

            if asset == nil {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct LibrarySidebarThumbnailPreview: View {
    @EnvironmentObject private var store: MotionDeskStore

    let asset: Asset?
    var borderColor: Color = Color.white.opacity(0.07)
    var highlightOpacity: Double = 0.02

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(backgroundGradient)

                if let asset {
                    previewContent(for: asset, size: geometry.size)
                }

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(highlightOpacity))

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.08, green: 0.16, blue: 0.25),
                Color(red: 0.04, green: 0.08, blue: 0.14)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @ViewBuilder
    private func previewContent(for asset: Asset, size: CGSize) -> some View {
        if let image = LibraryPreviewCache.sidebarThumbnail(for: resolvedPreviewAsset(for: asset)) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        } else if asset.type == .audio {
            ZStack {
                LinearGradient(
                    colors: [Color.white.opacity(0.05), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Image(systemName: "waveform")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.84))
            }
            .frame(width: size.width, height: size.height)
        } else {
            Image(systemName: asset.type == .video ? "play.rectangle.fill" : "photo")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .frame(width: size.width, height: size.height)
        }
    }

    private func resolvedPreviewAsset(for asset: Asset) -> Asset {
        if let thumbnailAssetID = asset.thumbnailAssetID,
           let thumbnailAsset = store.asset(withID: thumbnailAssetID),
           thumbnailAsset.type == .image {
            return thumbnailAsset
        }
        return asset
    }
}

private struct LibraryAssetMediaPreview: View {
    @EnvironmentObject private var store: MotionDeskStore

    let asset: Asset?
    var accentGradient: [Color]? = nil
    var borderColor: Color = Color.white.opacity(0.07)
    var highlightOpacity: Double = 0.02

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(backgroundGradient)

                if let asset {
                    previewContent(for: asset, size: geometry.size)
                } else {
                    emptyPreview
                }

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(highlightOpacity))

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
        }
    }

    private var backgroundGradient: LinearGradient {
        let colors = accentGradient ?? [
            Color(red: 0.08, green: 0.16, blue: 0.25),
            Color(red: 0.04, green: 0.08, blue: 0.14)
        ]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    @ViewBuilder
    private func previewContent(for asset: Asset, size: CGSize) -> some View {
        let previewAsset = resolvedPreviewAsset(for: asset)
        let url = URL(fileURLWithPath: previewAsset.localFilePath)

        switch previewAsset.type {
        case .image:
            let maxPixelSize = max(Int(max(size.width, size.height) * 2), 256)
            if let nsImage = LibraryPreviewCache.image(for: url, maxPixelSize: maxPixelSize) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                emptyPreview
            }
        case .video:
            LibraryVideoThumbnailPreview(url: url)
                .frame(width: size.width, height: size.height)
        case .audio:
            LibraryAudioThumbnailPreview()
                .frame(width: size.width, height: size.height)
        }
    }

    private func resolvedPreviewAsset(for asset: Asset) -> Asset {
        if let thumbnailAssetID = asset.thumbnailAssetID,
           let thumbnailAsset = store.asset(withID: thumbnailAssetID),
           thumbnailAsset.type == .image {
            return thumbnailAsset
        }
        return asset
    }

    private var emptyPreview: some View {
        HStack {
            Spacer()
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
            Spacer()
        }
    }
}

private struct LibraryVideoThumbnailPreview: View {
    let url: URL

    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color.white.opacity(0.05), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                }
            }
        }
        .overlay(alignment: .bottomLeading) {
            Image(systemName: "play.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(10)
                .background(Circle().fill(Color.black.opacity(0.35)))
                .padding(12)
        }
        .task(id: url) {
            thumbnail = generateThumbnail(for: url)
        }
    }

    private func generateThumbnail(for url: URL) -> NSImage? {
        LibraryPreviewCache.videoThumbnail(for: url)
    }
}

private struct LibraryAudioThumbnailPreview: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.white.opacity(0.06), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))

                HStack(spacing: 5) {
                    ForEach(0..<16, id: \.self) { index in
                        Capsule()
                            .fill(Color.white.opacity(0.34))
                            .frame(width: 4, height: CGFloat(14 + (index % 5) * 8))
                    }
                }
            }
        }
    }
}

private struct LibraryAudioPlayerSheet: View {
    let asset: Asset

    @Environment(\.dismiss) private var dismiss

    private var assetURL: URL {
        URL(fileURLWithPath: asset.localFilePath)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(asset.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("Audio")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.6))
                }

                Spacer()

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                )
            }

            VStack(spacing: 24) {
                LibraryAudioThumbnailPreview()
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                VideoPlayer(player: AVPlayer(url: assetURL))
                    .frame(height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(MotionDeskTheme.panelFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    )
            )
        }
        .padding(24)
        .frame(minWidth: 560, minHeight: 420, alignment: .topLeading)
        .background(MotionDeskTheme.detailGradient.ignoresSafeArea())
    }
}

private struct LibraryKeyboardMonitor: NSViewRepresentable {
    let canHandle: () -> Bool
    let canHandleEscape: () -> Bool
    let onPlayPause: () -> Void
    let onPlaySelected: () -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            canHandle: canHandle,
            canHandleEscape: canHandleEscape,
            onPlayPause: onPlayPause,
            onPlaySelected: onPlaySelected,
            onEscape: onEscape
        )
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.start()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.canHandle = canHandle
        context.coordinator.canHandleEscape = canHandleEscape
        context.coordinator.onPlayPause = onPlayPause
        context.coordinator.onPlaySelected = onPlaySelected
        context.coordinator.onEscape = onEscape
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        var canHandle: () -> Bool
        var canHandleEscape: () -> Bool
        var onPlayPause: () -> Void
        var onPlaySelected: () -> Void
        var onEscape: () -> Void
        private var monitor: Any?

        init(
            canHandle: @escaping () -> Bool,
            canHandleEscape: @escaping () -> Bool,
            onPlayPause: @escaping () -> Void,
            onPlaySelected: @escaping () -> Void,
            onEscape: @escaping () -> Void
        ) {
            self.canHandle = canHandle
            self.canHandleEscape = canHandleEscape
            self.onPlayPause = onPlayPause
            self.onPlaySelected = onPlaySelected
            self.onEscape = onEscape
        }

        func start() {
            stop()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }

                if event.keyCode == 53, self.canHandleEscape() {
                    self.onEscape()
                    return nil
                }

                guard self.canHandle() else { return event }

                switch event.keyCode {
                case 49:
                    self.onPlayPause()
                    return nil
                case 36, 76:
                    self.onPlaySelected()
                    return nil
                default:
                    return event
                }
            }
        }

        func stop() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}

private struct FlowLayout: View {
    let tags: [String]

    var body: some View {
        FlexibleView(data: tags, spacing: 8, alignment: .leading) { tag in
            TagChip(title: tag)
        }
    }
}

@MainActor
final class LibraryMiniPlayerController: ObservableObject {
    @Published private(set) var asset: Asset?
    @Published private(set) var isPlaying = false
    @Published var progress: Double = 0

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: Any?
    private var duration: Double = 0

    init() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds
            let duration = self.duration
            guard duration > 0, duration.isFinite, seconds.isFinite else {
                self.progress = 0
                return
            }
            self.progress = min(max(seconds / duration, 0), 1)
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard
                let self,
                let currentItem = self.player.currentItem,
                let finishedItem = notification.object as? AVPlayerItem,
                finishedItem == currentItem
            else {
                return
            }

            self.player.seek(to: .zero)
            self.progress = 0
            self.isPlaying = false
        }
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    var canScrub: Bool {
        duration > 0
    }

    var canTogglePlayback: Bool {
        guard let asset else { return false }
        return asset.type == .audio || asset.type == .video
    }

    var timeLabel: String {
        guard duration > 0 else { return "0:00" }
        let current = Int((duration * progress).rounded())
        let minutes = current / 60
        let seconds = current % 60
        return "\(minutes):" + String(format: "%02d", seconds)
    }

    func syncSelection(_ selectedAsset: Asset?) {
        guard !isPlaying else { return }
        guard let selectedAsset else {
            return
        }

        guard selectedAsset.type == .audio || selectedAsset.type == .video else {
            self.asset = selectedAsset
            duration = 0
            progress = 0
            isPlaying = false
            return
        }

        if self.asset?.id != selectedAsset.id {
            let item = AVPlayerItem(url: URL(fileURLWithPath: selectedAsset.localFilePath))
            player.replaceCurrentItem(with: item)
            duration = item.asset.duration.seconds.isFinite ? item.asset.duration.seconds : 0
            progress = 0
            isPlaying = false
        }

        self.asset = selectedAsset
    }

    func togglePlayback(for selectedAsset: Asset) {
        let isSameAsset = asset?.id == selectedAsset.id

        if !isSameAsset {
            syncSelection(selectedAsset)
        }

        if isPlaying, isSameAsset {
            pause()
            return
        }

        player.play()
        asset = selectedAsset
        isPlaying = true
    }

    func toggleCurrentPlayback() {
        guard let asset else { return }
        togglePlayback(for: asset)
    }

    func seek(to value: Double) {
        guard duration > 0 else { return }
        progress = min(max(value, 0), 1)
        let target = CMTime(seconds: duration * progress, preferredTimescale: 600)
        player.seek(to: target)
    }

    func stop() {
        player.pause()
        isPlaying = false
        progress = 0
        duration = 0
        player.replaceCurrentItem(with: nil)
    }

    private func pause() {
        player.pause()
        isPlaying = false
    }
}

struct LibraryMiniPlayerBar: View {
    @ObservedObject var miniPlayer: LibraryMiniPlayerController

    var body: some View {
        let displayAsset = miniPlayer.asset

        HStack(spacing: 14) {
            LibraryAssetMediaPreview(asset: displayAsset)
                .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 4) {
                Text(displayAsset?.title ?? "Nothing selected")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(displayAsset?.type.title ?? "Library")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.56))
            }

            Slider(
                value: Binding(
                    get: { miniPlayer.progress },
                    set: { miniPlayer.seek(to: $0) }
                ),
                in: 0...1
            )
            .tint(MotionDeskTheme.accent)
            .disabled(!miniPlayer.canScrub)

            Text(miniPlayer.timeLabel)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.56))
                .monospacedDigit()

            Button {
                if let asset = displayAsset {
                    miniPlayer.togglePlayback(for: asset)
                }
            } label: {
                Image(systemName: miniPlayer.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(
                        Circle()
                            .fill((displayAsset != nil && (displayAsset?.type == .audio || displayAsset?.type == .video)) ? MotionDeskTheme.accent : Color.white.opacity(0.06))
                    )
            }
            .buttonStyle(.plain)
            .disabled(displayAsset == nil || !(displayAsset?.type == .audio || displayAsset?.type == .video))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(MotionDeskTheme.panelFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                )
        )
    }
}

private struct WindowedAssetGrid<Content: View>: View {
    let assets: [Asset]
    let content: (Asset) -> Content

    @State private var windowStart = 0
    @State private var containerWidth: CGFloat = 0

    private let windowCapacity = 50
    private let windowLead = 14
    private let rowHeight: CGFloat = 250

    private var columns: [GridItem] {
        let availableWidth = max(containerWidth, 720)
        let count = max(1, Int((availableWidth + 16) / 196))
        return Array(repeating: GridItem(.flexible(minimum: 180, maximum: 220), spacing: 16), count: count)
    }

    private var visibleRange: Range<Int> {
        let count = assets.count
        guard count > 0 else { return 0..<0 }
        let lowerBound = max(0, min(windowStart, max(0, count - windowCapacity)))
        let upperBound = min(count, lowerBound + windowCapacity)
        return lowerBound..<upperBound
    }

    private var visibleAssets: ArraySlice<Asset> {
        assets[visibleRange]
    }

    var body: some View {
        let columnCount = max(columns.count, 1)
        let topRows = visibleRange.lowerBound / columnCount
        let renderedRows = Int(ceil(Double(visibleRange.count) / Double(columnCount)))
        let totalRows = Int(ceil(Double(assets.count) / Double(columnCount)))
        let bottomRows = max(0, totalRows - topRows - renderedRows)

        VStack(alignment: .leading, spacing: 0) {
            if topRows > 0 {
                Color.clear
                    .frame(height: CGFloat(topRows) * rowHeight)
            }

            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(Array(visibleAssets.enumerated()), id: \.element.id) { offset, asset in
                    let globalIndex = visibleRange.lowerBound + offset
                    content(asset)
                        .onAppear {
                            updateWindow(around: globalIndex)
                        }
                }
            }

            if bottomRows > 0 {
                Color.clear
                    .frame(height: CGFloat(bottomRows) * rowHeight)
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        containerWidth = proxy.size.width
                    }
                    .onChange(of: proxy.size.width) { _, width in
                        containerWidth = width
                    }
            }
        )
    }

    private func updateWindow(around index: Int) {
        guard assets.count > windowCapacity else {
            windowStart = 0
            return
        }

        let currentRange = visibleRange
        let shouldAdvance = index >= currentRange.upperBound - windowLead
        let shouldRewind = index <= currentRange.lowerBound + windowLead
        guard shouldAdvance || shouldRewind else { return }

        let proposedStart = max(0, min(index - windowLead, assets.count - windowCapacity))
        if proposedStart != windowStart {
            windowStart = proposedStart
        }
    }
}

private struct CollectionAssetGrid<Content: View>: View {
    let assets: [Asset]
    let content: (Asset) -> Content

    @State private var containerWidth: CGFloat = 0

    private var columns: [GridItem] {
        let availableWidth = max(containerWidth, 640)
        let count = max(1, Int((availableWidth + 14) / 157))
        return Array(repeating: GridItem(.flexible(minimum: 144, maximum: 176), spacing: 14), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(assets) { asset in
                content(asset)
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        containerWidth = proxy.size.width
                    }
                    .onChange(of: proxy.size.width) { _, width in
                        containerWidth = width
                    }
            }
        )
    }
}

private struct FlexibleView<Data: Swift.Collection, Content: View>: View where Data.Element: Hashable {
    let data: Data
    let spacing: CGFloat
    let alignment: HorizontalAlignment
    let content: (Data.Element) -> Content

    @State private var availableWidth: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            content(in: geometry)
                .onAppear { availableWidth = geometry.size.width }
                .onChange(of: geometry.size.width) { _, width in availableWidth = width }
        }
        .frame(minHeight: 1)
    }

    private func content(in geometry: GeometryProxy) -> some View {
        var width = CGFloat.zero
        var rows: [[Data.Element]] = [[]]

        for element in data {
            let itemWidth = estimateWidth(for: element)
            if width + itemWidth + spacing > max(availableWidth, geometry.size.width), !rows[rows.count - 1].isEmpty {
                rows.append([element])
                width = itemWidth + spacing
            } else {
                rows[rows.count - 1].append(element)
                width += itemWidth + spacing
            }
        }

        return VStack(alignment: alignment, spacing: spacing) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(row, id: \.self, content: content)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func estimateWidth(for element: Data.Element) -> CGFloat {
        let text = String(describing: element)
        return CGFloat(text.count * 8 + 28)
    }
}

private struct LibraryCollectionHierarchy {
    var rootAssets: [Asset]
    var folders: [LibraryCollectionFolder]

    var folderCount: Int {
        folders.reduce(0) { $0 + $1.totalFolderCount }
    }
}

private struct LibraryCollectionFolder: Identifiable {
    let path: String
    let name: String
    let assets: [Asset]
    let children: [LibraryCollectionFolder]

    var id: String { path }

    var assetCount: Int {
        assets.count + children.reduce(0) { $0 + $1.assetCount }
    }

    var totalFolderCount: Int {
        1 + children.reduce(0) { $0 + $1.totalFolderCount }
    }
}
