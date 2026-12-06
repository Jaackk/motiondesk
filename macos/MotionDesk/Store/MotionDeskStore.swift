import Combine
import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class MotionDeskStore: ObservableObject {
    private static let starterResetVersion = 2

    @Published private(set) var data: AppData
    @Published var selectedProjectID: UUID

    static let preview = MotionDeskStore(inMemory: true)

    private let saveURL: URL?

    init(inMemory: Bool = false) {
        if inMemory {
            let seeded = SeedData.make()
            self.data = seeded
            self.selectedProjectID = seeded.projects.first?.id ?? UUID()
            saveURL = nil
            return
        }

        let resolvedURL = Self.storeURL()
        let loadedData: AppData

        if
            let resolvedURL,
            let loaded = Self.loadData(from: resolvedURL)
        {
            loadedData = Self.bootstrapSocialMetricsIfNeeded(Self.starterResetIfNeeded(loaded))
        } else {
            loadedData = SeedData.make()
        }

        self.saveURL = resolvedURL
        self.data = loadedData
        self.selectedProjectID = loadedData.projects.first?.id ?? UUID()
        self.persist()
    }

    var projects: [Project] {
        data.projects
    }

    var selectedProject: Project? {
        data.projects.first(where: { $0.id == selectedProjectID })
    }

    func assets(for projectID: UUID) -> [Asset] {
        data.assets
            .filter { $0.projectID == projectID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func posts(for projectID: UUID) -> [Post] {
        data.posts
            .filter { $0.projectID == projectID }
            .sorted { lhs, rhs in
                switch (lhs.scheduledAt, rhs.scheduledAt) {
                case let (left?, right?):
                    return left < right
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.caption < rhs.caption
                }
            }
    }

    func collections(for projectID: UUID) -> [Collection] {
        data.collections
            .filter { collection in
                if collection.projectID == projectID {
                    return true
                }
                return collection.projectID == nil && collection.assetIDs.contains { assetID in
                    data.assets.first(where: { $0.id == assetID })?.projectID == projectID
                }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func assets(in collection: Collection, projectID: UUID) -> [Asset] {
        collection.assetIDs.compactMap { assetID in
            guard let asset = data.assets.first(where: { $0.id == assetID }), asset.projectID == projectID else {
                return nil
            }
            return asset
        }
    }

    func metrics(for projectID: UUID) -> [Metric] {
        let projectPostIDs = Set(posts(for: projectID).map(\.id))
        return data.metrics.filter { projectPostIDs.contains($0.postID) }
    }

    func socialMetrics(for projectID: UUID) -> [SocialPostMetric] {
        let projectPostIDs = Set(posts(for: projectID).map(\.id))
        let projectPrefix = projectID.uuidString.lowercased() + ":"

        return data.socialMetrics
            .filter { metric in
                if let postID = metric.postID {
                    return projectPostIDs.contains(postID)
                }

                if let externalID = metric.externalID?.lowercased() {
                    return externalID.hasPrefix(projectPrefix)
                }

                return false
            }
            .sorted { $0.date > $1.date }
    }

    func socialAccounts(for projectID: UUID) -> [SocialConnectedAccount] {
        data.socialAccounts
            .filter { $0.projectID == projectID }
            .sorted { lhs, rhs in
                if lhs.provider == rhs.provider {
                    return lhs.handle.localizedCaseInsensitiveCompare(rhs.handle) == .orderedAscending
                }
                return lhs.provider.title.localizedCaseInsensitiveCompare(rhs.provider.title) == .orderedAscending
            }
    }

    func primaryNote(for projectID: UUID) -> Note? {
        data.notes.first(where: { $0.projectID == projectID })
    }

    func asset(withID id: UUID?) -> Asset? {
        guard let id else { return nil }
        return data.assets.first(where: { $0.id == id })
    }

    func post(withID id: UUID?) -> Post? {
        guard let id else { return nil }
        return data.posts.first(where: { $0.id == id })
    }

    func metric(forPostID postID: UUID) -> Metric? {
        data.metrics.first(where: { $0.postID == postID })
    }

    func latestSocialMetric(forPostID postID: UUID) -> SocialPostMetric? {
        data.socialMetrics
            .filter { $0.postID == postID }
            .max { $0.date < $1.date }
    }

    func markAssetAccessed(_ assetID: UUID, at date: Date = .now) {
        guard let index = data.assets.firstIndex(where: { $0.id == assetID }) else { return }
        data.assets[index].lastAccessedAt = date
        persist()
    }

    func socialMetric(withID id: UUID?) -> SocialPostMetric? {
        guard let id else { return nil }
        return data.socialMetrics.first(where: { $0.id == id })
    }

    func connectSocialAccount(
        projectID: UUID,
        provider: SocialAccountProvider,
        handle: String,
        displayName: String
    ) -> SocialConnectedAccount? {
        let normalizedHandle = normalizedHandle(handle)
        guard !normalizedHandle.isEmpty else { return nil }

        let normalizedDisplayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        if let index = data.socialAccounts.firstIndex(where: {
            $0.projectID == projectID &&
            $0.provider == provider &&
            $0.handle.lowercased() == normalizedHandle.lowercased()
        }) {
            data.socialAccounts[index].displayName = normalizedDisplayName.isEmpty ? normalizedHandle : normalizedDisplayName
            data.socialAccounts[index].isConnected = true
            data.socialAccounts[index].connectedAt = .now
            data.socialAccounts[index].lastSyncStatus = .idle
            data.socialAccounts[index].lastSyncSummary = "Ready to sync"
            persist()
            return data.socialAccounts[index]
        }

        let account = SocialConnectedAccount(
            id: UUID(),
            projectID: projectID,
            provider: provider,
            handle: normalizedHandle,
            displayName: normalizedDisplayName.isEmpty ? normalizedHandle : normalizedDisplayName,
            isConnected: true,
            connectedAt: .now,
            lastSyncAt: nil,
            lastSyncStatus: .idle,
            lastSyncSummary: "Ready to sync",
            accessToken: nil,
            refreshToken: nil
        )
        data.socialAccounts.append(account)
        persist()
        return account
    }

    func upsertInstagramOAuthAccount(
        projectID: UUID,
        username: String,
        accessToken: String
    ) -> SocialConnectedAccount? {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUsername.isEmpty else { return nil }

        let normalizedHandle = normalizedHandle(trimmedUsername)

        if let index = data.socialAccounts.firstIndex(where: {
            $0.projectID == projectID &&
            $0.provider == .instagram &&
            $0.handle.lowercased() == normalizedHandle.lowercased()
        }) {
            data.socialAccounts[index].displayName = trimmedUsername
            data.socialAccounts[index].isConnected = true
            data.socialAccounts[index].connectedAt = .now
            data.socialAccounts[index].lastSyncStatus = .idle
            data.socialAccounts[index].lastSyncSummary = "Connected via Instagram OAuth"
            data.socialAccounts[index].accessToken = accessToken
            persist()
            return data.socialAccounts[index]
        }

        let account = SocialConnectedAccount(
            id: UUID(),
            projectID: projectID,
            provider: .instagram,
            handle: normalizedHandle,
            displayName: trimmedUsername,
            isConnected: true,
            connectedAt: .now,
            lastSyncAt: nil,
            lastSyncStatus: .idle,
            lastSyncSummary: "Connected via Instagram OAuth",
            accessToken: accessToken,
            refreshToken: nil
        )

        data.socialAccounts.append(account)
        persist()
        return account
    }

    func upsertTikTokOAuthAccount(
        projectID: UUID,
        handle: String,
        displayName: String,
        accessToken: String,
        refreshToken: String?
    ) -> SocialConnectedAccount? {
        let trimmedHandle = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHandle.isEmpty else { return nil }

        let normalizedHandle = normalizedHandle(trimmedHandle)
        let trimmedDisplayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        if let index = data.socialAccounts.firstIndex(where: {
            $0.projectID == projectID &&
            $0.provider == .tiktok &&
            (
                $0.handle.lowercased() == normalizedHandle.lowercased() ||
                (!accessToken.isEmpty && $0.accessToken == accessToken) ||
                (refreshToken != nil && $0.refreshToken == refreshToken)
            )
        }) {
            data.socialAccounts[index].handle = normalizedHandle
            data.socialAccounts[index].displayName = trimmedDisplayName.isEmpty ? normalizedHandle : trimmedDisplayName
            data.socialAccounts[index].isConnected = true
            data.socialAccounts[index].connectedAt = .now
            data.socialAccounts[index].lastSyncStatus = .idle
            data.socialAccounts[index].lastSyncSummary = "Connected via TikTok OAuth"
            data.socialAccounts[index].accessToken = accessToken
            data.socialAccounts[index].refreshToken = refreshToken
            persist()
            return data.socialAccounts[index]
        }

        let account = SocialConnectedAccount(
            id: UUID(),
            projectID: projectID,
            provider: .tiktok,
            handle: normalizedHandle,
            displayName: trimmedDisplayName.isEmpty ? normalizedHandle : trimmedDisplayName,
            isConnected: true,
            connectedAt: .now,
            lastSyncAt: nil,
            lastSyncStatus: .idle,
            lastSyncSummary: "Connected via TikTok OAuth",
            accessToken: accessToken,
            refreshToken: refreshToken
        )

        data.socialAccounts.append(account)
        persist()
        return account
    }

    func markSocialAccountSynced(_ accountID: UUID, summary: String, at date: Date = .now) {
        guard let index = data.socialAccounts.firstIndex(where: { $0.id == accountID }) else { return }
        data.socialAccounts[index].lastSyncAt = date
        data.socialAccounts[index].lastSyncStatus = .success
        data.socialAccounts[index].lastSyncSummary = summary
        persist()
    }

    func disconnectSocialAccount(_ accountID: UUID) {
        guard let index = data.socialAccounts.firstIndex(where: { $0.id == accountID }) else { return }
        data.socialAccounts[index].isConnected = false
        data.socialAccounts[index].lastSyncStatus = .disconnected
        data.socialAccounts[index].lastSyncSummary = "Disconnected"
        data.socialAccounts[index].accessToken = nil
        data.socialAccounts[index].refreshToken = nil
        persist()
    }

    func syncSocialAccount(_ accountID: UUID, projectID: UUID) -> SocialSyncResult? {
        guard
            let accountIndex = data.socialAccounts.firstIndex(where: { $0.id == accountID }),
            data.socialAccounts[accountIndex].isConnected,
            let project = data.projects.first(where: { $0.id == projectID }),
            let connector = connector(for: data.socialAccounts[accountIndex].provider)
        else {
            return nil
        }

        let account = data.socialAccounts[accountIndex]
        let payloads = connector.payloads(
            for: account,
            project: project,
            posts: posts(for: projectID),
            existingMetrics: socialMetrics(for: projectID),
            now: .now
        )

        let importResult = importSocialMetrics(projectID: projectID, payloads: payloads)
        let syncedAt = Date()
        let summary = "Imported \(importResult.imported.count) • Skipped \(importResult.duplicateCount)"

        data.socialAccounts[accountIndex].lastSyncAt = syncedAt
        data.socialAccounts[accountIndex].lastSyncStatus = .success
        data.socialAccounts[accountIndex].lastSyncSummary = summary
        persist()

        return SocialSyncResult(
            importedCount: importResult.imported.count,
            duplicateCount: importResult.duplicateCount,
            syncedAt: syncedAt,
            summary: summary
        )
    }

    func updatePost(
        postID: UUID,
        caption: String,
        hashtags: String,
        platform: String,
        scheduledAt: Date?,
        assetID: UUID?,
        status: PostStatus
    ) {
        guard let index = data.posts.firstIndex(where: { $0.id == postID }) else { return }
        data.posts[index].caption = caption
        data.posts[index].hashtags = hashtags
        data.posts[index].platform = platform
        data.posts[index].scheduledAt = scheduledAt
        data.posts[index].assetID = assetID
        data.posts[index].status = status
        persist()
    }

    func importAsset(from sourceURL: URL, into projectID: UUID) throws -> Asset {
        let normalizedSourcePath = normalizedPath(for: sourceURL)
        if let existing = existingAsset(for: normalizedSourcePath, in: projectID) {
            return existing
        }

        let importedURL = try importedAssetURL(for: sourceURL)
        if importedURL != sourceURL {
            try Self.ensureDirectoryExists(for: importedURL)
            try FileManager.default.copyItem(at: sourceURL, to: importedURL)
        }

        let asset = Asset(
            id: UUID(),
            projectID: projectID,
            title: sourceURL.deletingPathExtension().lastPathComponent,
            type: assetType(for: sourceURL),
            tags: [],
            notes: "",
            status: .unused,
            createdAt: .now,
            localFilePath: importedURL.path,
            originalSourcePath: normalizedSourcePath
        )

        data.assets.append(asset)
        persist()
        return asset
    }

    @discardableResult
    func addAsset(_ assetID: UUID, to collectionID: UUID, folderPath: String? = nil) -> Bool {
        guard let collectionIndex = data.collections.firstIndex(where: { $0.id == collectionID }) else { return false }
        guard !data.collections[collectionIndex].assetIDs.contains(assetID) else { return false }
        data.collections[collectionIndex].assetIDs.append(assetID)
        if let folderPath = normalizedFolderPath(folderPath) {
            data.collections[collectionIndex].assetFolderPaths[assetID.uuidString] = folderPath
        } else {
            data.collections[collectionIndex].assetFolderPaths.removeValue(forKey: assetID.uuidString)
        }
        if data.collections[collectionIndex].thumbnailAssetID == nil {
            data.collections[collectionIndex].thumbnailAssetID = assetID
        }
        if data.collections[collectionIndex].projectID == nil {
            data.collections[collectionIndex].projectID = data.assets.first(where: { $0.id == assetID })?.projectID
        }
        persist()
        return true
    }

    func removeAsset(_ assetID: UUID, from collectionID: UUID) {
        guard let collectionIndex = data.collections.firstIndex(where: { $0.id == collectionID }) else { return }
        data.collections[collectionIndex].assetIDs.removeAll { $0 == assetID }
        data.collections[collectionIndex].assetFolderPaths.removeValue(forKey: assetID.uuidString)
        if data.collections[collectionIndex].thumbnailAssetID == assetID {
            data.collections[collectionIndex].thumbnailAssetID = data.collections[collectionIndex].assetIDs.first
        }
        persist()
    }

    func createCollection(projectID: UUID, name: String, assetIDs: [UUID]) -> Collection {
        let collection = Collection(
            id: UUID(),
            projectID: projectID,
            name: name,
            assetIDs: assetIDs,
            thumbnailAssetID: assetIDs.first
        )
        data.collections.append(collection)
        persist()
        return collection
    }

    func renameCollection(collectionID: UUID, name: String) {
        guard let index = data.collections.firstIndex(where: { $0.id == collectionID }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        data.collections[index].name = trimmed
        persist()
    }

    func removeCollection(_ collectionID: UUID) {
        data.collections.removeAll { $0.id == collectionID }
        persist()
    }

    func setCollectionThumbnail(collectionID: UUID, assetID: UUID?) {
        guard let index = data.collections.firstIndex(where: { $0.id == collectionID }) else { return }
        if let assetID {
            guard data.collections[index].assetIDs.contains(assetID) else { return }
            data.collections[index].thumbnailAssetID = assetID
        } else {
            data.collections[index].thumbnailAssetID = data.collections[index].assetIDs.first
        }
        persist()
    }

    func updateAssetStatus(assetID: UUID, status: AssetStatus) {
        guard let index = data.assets.firstIndex(where: { $0.id == assetID }) else { return }
        data.assets[index].status = status
        data.assets[index].labels = Asset.normalizedLabels([status])
        persist()
    }

    func toggleAssetLabel(assetID: UUID, label: AssetStatus) {
        guard let index = data.assets.firstIndex(where: { $0.id == assetID }) else { return }
        if data.assets[index].labels.contains(label) {
            data.assets[index].labels.removeAll { $0 == label }
        } else {
            enforceExclusiveLabels(for: &data.assets[index].labels, enabling: label)
            data.assets[index].labels.append(label)
        }
        data.assets[index].labels = Asset.normalizedLabels(data.assets[index].labels)
        data.assets[index].status = primaryStatus(for: data.assets[index].labels)
        persist()
    }

    func setAssetLabel(assetID: UUID, label: AssetStatus, isEnabled: Bool) {
        guard let index = data.assets.firstIndex(where: { $0.id == assetID }) else { return }
        if isEnabled {
            if !data.assets[index].labels.contains(label) {
                enforceExclusiveLabels(for: &data.assets[index].labels, enabling: label)
                data.assets[index].labels.append(label)
            }
        } else {
            data.assets[index].labels.removeAll { $0 == label }
        }
        data.assets[index].labels = Asset.normalizedLabels(data.assets[index].labels)
        data.assets[index].status = primaryStatus(for: data.assets[index].labels)
        persist()
    }

    func toggleAssetFavorite(assetID: UUID) {
        guard let index = data.assets.firstIndex(where: { $0.id == assetID }) else { return }
        data.assets[index].isFavorite.toggle()
        persist()
    }

    func setAssetFavorite(assetID: UUID, isFavorite: Bool) {
        guard let index = data.assets.firstIndex(where: { $0.id == assetID }) else { return }
        guard data.assets[index].isFavorite != isFavorite else { return }
        data.assets[index].isFavorite = isFavorite
        persist()
    }

    func setAssetThumbnail(assetID: UUID, thumbnailAssetID: UUID?) {
        guard let index = data.assets.firstIndex(where: { $0.id == assetID }) else { return }

        if let thumbnailAssetID {
            guard let thumbnailAsset = data.assets.first(where: { $0.id == thumbnailAssetID }) else { return }
            guard thumbnailAsset.projectID == data.assets[index].projectID, thumbnailAsset.type == .image else { return }
            data.assets[index].thumbnailAssetID = thumbnailAssetID
        } else {
            data.assets[index].thumbnailAssetID = nil
        }

        persist()
    }

    func collection(named name: String, containingProjectID projectID: UUID) -> Collection? {
        collections(for: projectID).first {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }

    func removeAssetFromLibrary(_ assetID: UUID) {
        data.assets.removeAll { $0.id == assetID }
        for index in data.assets.indices where data.assets[index].thumbnailAssetID == assetID {
            data.assets[index].thumbnailAssetID = nil
        }
        for index in data.collections.indices {
            data.collections[index].assetIDs.removeAll { $0 == assetID }
            data.collections[index].assetFolderPaths.removeValue(forKey: assetID.uuidString)
            if data.collections[index].thumbnailAssetID == assetID {
                data.collections[index].thumbnailAssetID = data.collections[index].assetIDs.first
            }
        }
        for index in data.posts.indices where data.posts[index].assetID == assetID {
            data.posts[index].assetID = nil
        }
        persist()
    }

    func createPost(projectID: UUID) -> Post {
        let post = Post(
            id: UUID(),
            projectID: projectID,
            assetID: nil,
            platform: "TikTok",
            caption: "",
            hashtags: "",
            scheduledAt: nil,
            postedAt: nil,
            status: .idea
        )
        data.posts.append(post)
        persist()
        return post
    }

    func removePost(_ postID: UUID) {
        data.posts.removeAll { $0.id == postID }
        data.metrics.removeAll { $0.postID == postID }
        data.socialMetrics.removeAll { $0.postID == postID }
        persist()
    }

    func importDroppedItems(from urls: [URL], into projectID: UUID) {
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }

            if isDirectory.boolValue {
                importFolder(url, into: projectID)
            } else {
                _ = try? importAsset(from: url, into: projectID)
            }
        }
    }

    func updateNote(projectID: UUID, content: String) {
        if let index = data.notes.firstIndex(where: { $0.projectID == projectID }) {
            data.notes[index].content = content
            data.notes[index].updatedAt = .now
        } else {
            data.notes.append(
                Note(
                    id: UUID(),
                    projectID: projectID,
                    content: content,
                    updatedAt: .now
                )
            )
        }
        persist()
    }

    func deleteAllAssets(removeCollections: Bool = false) {
        data.assets.removeAll()
        if removeCollections {
            data.collections.removeAll()
        } else {
            for index in data.collections.indices {
                data.collections[index].assetIDs.removeAll()
                data.collections[index].thumbnailAssetID = nil
                data.collections[index].assetFolderPaths.removeAll()
            }
        }
        for index in data.posts.indices {
            data.posts[index].assetID = nil
        }
        persist()
    }

    func updateMetric(metricID: UUID, values: MetricEditorValues) {
        guard let index = data.metrics.firstIndex(where: { $0.id == metricID }) else { return }
        data.metrics[index].views = values.views
        data.metrics[index].likes = values.likes
        data.metrics[index].comments = values.comments
        data.metrics[index].saves = values.saves
        data.metrics[index].shares = values.shares
        data.metrics[index].followersGained = values.followersGained
        data.metrics[index].postURL = values.postURL.nilIfBlank
        data.metrics[index].notes = values.notes.nilIfBlank
        persist()
    }

    func createSocialMetric(projectID: UUID, values: SocialMetricEditorValues) -> SocialPostMetric {
        let metric = SocialPostMetric(
            id: UUID(),
            postID: values.postID,
            externalID: normalizedExternalID(
                values.externalID,
                title: values.title,
                projectID: projectID,
                postID: values.postID
            ),
            title: values.title.nilIfBlank,
            platform: values.platform,
            date: values.date,
            views: values.views,
            likes: values.likes,
            comments: values.comments,
            saves: values.saves,
            shares: values.shares,
            mediaType: nil,
            mediaProductType: nil,
            mediaURL: nil,
            thumbnailURL: nil,
            classification: values.classification
        )
        data.socialMetrics.append(metric)
        persist()
        return metric
    }

    func updateSocialMetric(metricID: UUID, projectID: UUID, values: SocialMetricEditorValues) {
        guard let index = data.socialMetrics.firstIndex(where: { $0.id == metricID }) else { return }
        data.socialMetrics[index].postID = values.postID
        data.socialMetrics[index].externalID = normalizedExternalID(
            values.externalID,
            title: values.title,
            projectID: projectID,
            postID: values.postID
        )
        data.socialMetrics[index].title = values.title.nilIfBlank
        data.socialMetrics[index].platform = values.platform
        data.socialMetrics[index].date = values.date
        data.socialMetrics[index].views = values.views
        data.socialMetrics[index].likes = values.likes
        data.socialMetrics[index].comments = values.comments
        data.socialMetrics[index].saves = values.saves
        data.socialMetrics[index].shares = values.shares
        data.socialMetrics[index].classification = values.classification
        persist()
    }

    func updateSocialMetricClassification(projectID: UUID, postID: UUID?, externalID: String?, classification: SocialMetricClassification?) {
        let normalized = normalizedExternalID(
            externalID ?? "",
            title: "",
            projectID: projectID,
            postID: postID
        )

        var didUpdate = false
        for index in data.socialMetrics.indices {
            let metric = data.socialMetrics[index]
            let matchesPost = postID != nil && metric.postID == postID
            let matchesExternal = postID == nil && normalized != nil && metric.externalID?.lowercased() == normalized?.lowercased()
            if matchesPost || matchesExternal {
                data.socialMetrics[index].classification = classification
                didUpdate = true
            }
        }

        if didUpdate {
            persist()
        }
    }

    func importSocialMetrics(projectID: UUID, payloads: [SocialMetricImportPayload]) -> SocialMetricImportResult {
        var existingKeys = Set(
            data.socialMetrics.compactMap { duplicateKey(for: $0, projectID: projectID) }
        )
        var imported: [SocialPostMetric] = []
        var duplicateCount = 0

        for payload in payloads {
            let normalizedExternalID = normalizedExternalID(
                payload.externalID,
                title: payload.title,
                projectID: projectID,
                postID: payload.postID
            )

            let duplicateKey = duplicateKey(
                postID: payload.postID,
                externalID: normalizedExternalID,
                platform: payload.platform,
                date: payload.date
            )

            if let duplicateKey, existingKeys.contains(duplicateKey) {
                if let existingIndex = data.socialMetrics.firstIndex(where: {
                    self.duplicateKey(for: $0, projectID: projectID) == duplicateKey
                }) {
                    var didEnrichExistingMetric = false

                    if data.socialMetrics[existingIndex].mediaType == nil, let mediaType = payload.mediaType {
                        data.socialMetrics[existingIndex].mediaType = mediaType
                        didEnrichExistingMetric = true
                    }

                    if data.socialMetrics[existingIndex].mediaProductType == nil, let mediaProductType = payload.mediaProductType {
                        data.socialMetrics[existingIndex].mediaProductType = mediaProductType
                        didEnrichExistingMetric = true
                    }

                    if data.socialMetrics[existingIndex].mediaURL == nil, let mediaURL = payload.mediaURL {
                        data.socialMetrics[existingIndex].mediaURL = mediaURL
                        didEnrichExistingMetric = true
                    }

                    if data.socialMetrics[existingIndex].thumbnailURL == nil, let thumbnailURL = payload.thumbnailURL {
                        data.socialMetrics[existingIndex].thumbnailURL = thumbnailURL
                        didEnrichExistingMetric = true
                    }

                    if didEnrichExistingMetric {
                        persist()
                    }
                }
                duplicateCount += 1
                continue
            }

            let metric = SocialPostMetric(
                id: UUID(),
                postID: payload.postID,
                externalID: normalizedExternalID,
                title: payload.title.nilIfBlank,
                platform: payload.platform,
                date: payload.date,
                views: payload.views,
                likes: payload.likes,
                comments: payload.comments,
                saves: payload.saves,
                shares: payload.shares,
                mediaType: payload.mediaType,
                mediaProductType: payload.mediaProductType,
                mediaURL: payload.mediaURL,
                thumbnailURL: payload.thumbnailURL,
                classification: payload.classification
            )

            data.socialMetrics.append(metric)
            imported.append(metric)

            if let duplicateKey {
                existingKeys.insert(duplicateKey)
            }
        }

        if !imported.isEmpty {
            persist()
        }

        return SocialMetricImportResult(imported: imported, duplicateCount: duplicateCount)
    }

    func removeSocialMetric(_ metricID: UUID) {
        data.socialMetrics.removeAll { $0.id == metricID }
        persist()
    }

    private func persist() {
        guard let saveURL else { return }
        do {
            try Self.ensureDirectoryExists(for: saveURL)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let encoded = try encoder.encode(data)
            try encoded.write(to: saveURL, options: [.atomic])
        } catch {
            assertionFailure("Failed to save Motion Desk data: \(error)")
        }
    }

    private static func loadData(from url: URL) -> AppData? {
        do {
            let payload = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(AppData.self, from: payload)
        } catch {
            return nil
        }
    }

    private static func storeURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("MotionDesk", isDirectory: true)
            .appendingPathComponent("motion-desk-store.json")
    }

    private static func ensureDirectoryExists(for url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func importedAssetURL(for sourceURL: URL) throws -> URL {
        guard let saveURL else {
            return sourceURL
        }

        let importsDirectory = saveURL
            .deletingLastPathComponent()
            .appendingPathComponent("ImportedAssets", isDirectory: true)
        let uniqueName = "\(UUID().uuidString)-\(sourceURL.lastPathComponent)"
        let targetURL = importsDirectory.appendingPathComponent(uniqueName)
        try Self.ensureDirectoryExists(for: targetURL)
        return targetURL
    }

    private func existingAsset(for normalizedSourcePath: String, in projectID: UUID) -> Asset? {
        data.assets.first { asset in
            asset.projectID == projectID &&
            (
                asset.localFilePath == normalizedSourcePath ||
                asset.originalSourcePath == normalizedSourcePath
            )
        }
    }

    private func normalizedPath(for url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private func primaryStatus(for labels: [AssetStatus]) -> AssetStatus {
        if labels.contains(.best) {
            return .best
        }
        if labels.contains(.used) {
            return .used
        }
        return .unused
    }

    private func enforceExclusiveLabels(for labels: inout [AssetStatus], enabling label: AssetStatus) {
        switch label {
        case .unused:
            labels.removeAll { $0 == .used }
        case .used:
            labels.removeAll { $0 == .unused }
        case .best:
            break
        }
    }

    private func assetType(for url: URL) -> AssetType {
        let type = UTType(filenameExtension: url.pathExtension)

        if type?.conforms(to: .image) == true {
            return .image
        }
        if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
            return .video
        }
        if type?.conforms(to: .audio) == true {
            return .audio
        }

        return .video
    }

    private func importFolder(_ folderURL: URL, into projectID: UUID) {
        let fileURLs = supportedMediaFiles(in: folderURL)
        guard !fileURLs.isEmpty else { return }

        let importedAssets = fileURLs.compactMap { fileURL -> (Asset, String?)? in
            guard let asset = try? importAsset(from: fileURL, into: projectID) else { return nil }
            let relativeFolderPath = normalizedFolderPath(fileURL.deletingLastPathComponent().path.replacingOccurrences(of: folderURL.path, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/")))
            return (asset, relativeFolderPath)
        }
        let assets = importedAssets.map(\.0)
        guard !assets.isEmpty else { return }

        let collectionName = folderURL.lastPathComponent
        let collection = collection(named: collectionName, containingProjectID: projectID) ?? createCollection(projectID: projectID, name: collectionName, assetIDs: [])
        importedAssets.forEach { asset, relativeFolderPath in
            _ = addAsset(asset.id, to: collection.id, folderPath: relativeFolderPath)
        }
    }

    private static func starterResetIfNeeded(_ loadedData: AppData) -> AppData {
        guard
            !loadedData.hasAppliedStarterReset ||
            loadedData.starterResetVersion < starterResetVersion
        else {
            return loadedData
        }
        return SeedData.make()
    }

    private static func bootstrapSocialMetricsIfNeeded(_ loadedData: AppData) -> AppData {
        guard loadedData.socialMetrics.isEmpty else {
            return loadedData
        }

        let postLookup = Dictionary(uniqueKeysWithValues: loadedData.posts.map { ($0.id, $0) })
        let migratedMetrics = loadedData.metrics.compactMap { metric -> SocialPostMetric? in
            guard let post = postLookup[metric.postID] else { return nil }

            return SocialPostMetric(
                id: metric.id,
                postID: metric.postID,
                externalID: nil,
                title: nil,
                platform: post.platform,
                date: post.postedAt ?? post.scheduledAt ?? .now,
                views: metric.views,
                likes: metric.likes,
                comments: metric.comments,
                saves: metric.saves,
                shares: metric.shares,
                mediaType: nil,
                mediaProductType: nil,
                mediaURL: nil,
                thumbnailURL: nil,
                classification: nil
            )
        }

        var updatedData = loadedData
        updatedData.socialMetrics = migratedMetrics
        return updatedData
    }

    private func normalizedExternalID(_ rawValue: String, title: String, projectID: UUID, postID: UUID?) -> String? {
        guard postID == nil else { return nil }

        if let existing = rawValue.nilIfBlank?.lowercased() {
            let projectPrefix = projectID.uuidString.lowercased() + ":"
            return existing.hasPrefix(projectPrefix) ? existing : projectPrefix + existing
        }

        let slugSource = title.nilIfBlank ?? "social-post"
        let slug = slugSource
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let safeSlug = slug.isEmpty ? "social-post" : slug
        return projectID.uuidString.lowercased() + ":" + safeSlug + "-" + UUID().uuidString.lowercased().prefix(6)
    }

    private func connector(for provider: SocialAccountProvider) -> SocialAccountConnector? {
        switch provider {
        case .instagram:
            return InstagramAccountConnector()
        case .tiktok:
            return TikTokAccountConnector()
        }
    }

    private func normalizedHandle(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.hasPrefix("@") ? trimmed : "@\(trimmed)"
    }

    private func duplicateKey(for metric: SocialPostMetric, projectID: UUID) -> String? {
        let normalizedExternalID = metric.externalID?.lowercased() ?? normalizedExternalID(
            "",
            title: metric.title ?? "",
            projectID: projectID,
            postID: metric.postID
        )
        return duplicateKey(
            postID: metric.postID,
            externalID: normalizedExternalID,
            platform: metric.platform,
            date: metric.date
        )
    }

    private func duplicateKey(postID: UUID?, externalID: String?, platform: String, date: Date) -> String? {
        let identifier: String
        if let postID {
            identifier = "post:\(postID.uuidString.lowercased())"
        } else if let externalID {
            identifier = "external:\(externalID.lowercased())"
        } else {
            return nil
        }

        return [
            identifier,
            platform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            String(Int(date.timeIntervalSince1970))
        ].joined(separator: "|")
    }

    private func supportedMediaFiles(in folderURL: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return enumerator.compactMap { item in
            guard let url = item as? URL else { return nil }
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            let type = UTType(filenameExtension: url.pathExtension)
            guard
                type?.conforms(to: .image) == true ||
                type?.conforms(to: .movie) == true ||
                type?.conforms(to: .video) == true ||
                type?.conforms(to: .audio) == true
            else {
                return nil
            }
            return url
        }
    }

    private func normalizedFolderPath(_ rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        let trimmed = rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private protocol SocialAccountConnector {
    var provider: SocialAccountProvider { get }
    func payloads(
        for account: SocialConnectedAccount,
        project: Project,
        posts: [Post],
        existingMetrics: [SocialPostMetric],
        now: Date
    ) -> [SocialMetricImportPayload]
}

private struct InstagramAccountConnector: SocialAccountConnector {
    let provider: SocialAccountProvider = .instagram

    func payloads(
        for account: SocialConnectedAccount,
        project: Project,
        posts: [Post],
        existingMetrics: [SocialPostMetric],
        now: Date
    ) -> [SocialMetricImportPayload] {
        let instagramPosts = posts.filter { $0.platform.localizedCaseInsensitiveCompare("Instagram") == .orderedSame }
        let linkedPayloads = instagramPosts.prefix(2).enumerated().map { index, post in
            let baseline = existingMetrics
                .filter { $0.postID == post.id }
                .max { $0.date < $1.date }

            let multiplier = index == 0 ? 1.12 : 1.06
            return SocialMetricImportPayload(
                postID: post.id,
                externalID: "",
                title: "",
                platform: "Instagram",
                date: now.addingTimeInterval(TimeInterval(index)),
                views: scaledMetricValue(baseline?.views ?? 2400, multiplier: multiplier, floor: 1800),
                likes: scaledMetricValue(baseline?.likes ?? 180, multiplier: multiplier, floor: 140),
                comments: scaledMetricValue(baseline?.comments ?? 14, multiplier: multiplier, floor: 8),
                saves: scaledMetricValue(baseline?.saves ?? 48, multiplier: multiplier, floor: 20),
                shares: scaledMetricValue(baseline?.shares ?? 12, multiplier: multiplier, floor: 6)
            )
        }

        let externalPayload = SocialMetricImportPayload(
            postID: nil,
            externalID: "\(project.id.uuidString.lowercased()):instagram:\(account.handle.lowercased())",
            title: "\(account.displayName) Instagram Post",
            platform: "Instagram",
            date: now.addingTimeInterval(5),
            views: scaledMetricValue(existingMetrics.filter { $0.platform == "Instagram" && $0.postID == nil }.map(\.views).max() ?? 3200, multiplier: 1.08, floor: 2600),
            likes: 240,
            comments: 18,
            saves: 54,
            shares: 17
        )

        return linkedPayloads + [externalPayload]
    }
}

private struct TikTokAccountConnector: SocialAccountConnector {
    let provider: SocialAccountProvider = .tiktok

    func payloads(
        for account: SocialConnectedAccount,
        project: Project,
        posts: [Post],
        existingMetrics: [SocialPostMetric],
        now: Date
    ) -> [SocialMetricImportPayload] {
        let tiktokPosts = posts.filter { $0.platform.localizedCaseInsensitiveCompare("TikTok") == .orderedSame }
        let linkedPayloads = tiktokPosts.prefix(2).enumerated().map { index, post in
            let baseline = existingMetrics
                .filter { $0.postID == post.id }
                .max { $0.date < $1.date }

            let multiplier = index == 0 ? 1.09 : 1.04
            return SocialMetricImportPayload(
                postID: post.id,
                externalID: "",
                title: "",
                platform: "TikTok",
                date: now.addingTimeInterval(TimeInterval(index)),
                views: scaledMetricValue(baseline?.views ?? 4200, multiplier: multiplier, floor: 2800),
                likes: scaledMetricValue(baseline?.likes ?? 320, multiplier: multiplier, floor: 180),
                comments: scaledMetricValue(baseline?.comments ?? 22, multiplier: multiplier, floor: 10),
                saves: scaledMetricValue(baseline?.saves ?? 72, multiplier: multiplier, floor: 28),
                shares: scaledMetricValue(baseline?.shares ?? 24, multiplier: multiplier, floor: 10)
            )
        }

        let externalPayload = SocialMetricImportPayload(
            postID: nil,
            externalID: "\(project.id.uuidString.lowercased()):tiktok:\(account.handle.lowercased())",
            title: "\(account.displayName) TikTok Video",
            platform: "TikTok",
            date: now.addingTimeInterval(5),
            views: scaledMetricValue(existingMetrics.filter { $0.platform == "TikTok" && $0.postID == nil }.map(\.views).max() ?? 5400, multiplier: 1.07, floor: 3600),
            likes: 410,
            comments: 26,
            saves: 86,
            shares: 31
        )

        return linkedPayloads + [externalPayload]
    }
}

private func scaledMetricValue(_ value: Int, multiplier: Double, floor: Int) -> Int {
    max(Int((Double(value) * multiplier).rounded()), floor)
}
