import Foundation

struct Project: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var description: String?
}

enum AssetType: String, Codable, CaseIterable, Identifiable {
    case video
    case image
    case audio

    var id: String { rawValue }

    var title: String {
        rawValue.capitalized
    }
}

enum AssetStatus: String, Codable, CaseIterable, Identifiable {
    case unused
    case used
    case best

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unused:
            return "Unused"
        case .used:
            return "Used"
        case .best:
            return "Ready"
        }
    }
}

struct Asset: Identifiable, Codable, Hashable {
    let id: UUID
    let projectID: UUID
    var title: String
    var type: AssetType
    var tags: [String]
    var notes: String
    var status: AssetStatus
    var labels: [AssetStatus]
    var isFavorite: Bool
    var createdAt: Date
    var lastAccessedAt: Date?
    var thumbnailAssetID: UUID?
    var localFilePath: String
    var originalSourcePath: String?

    enum CodingKeys: String, CodingKey {
        case id
        case projectID
        case title
        case type
        case tags
        case notes
        case status
        case labels
        case isFavorite
        case createdAt
        case lastAccessedAt
        case thumbnailAssetID
        case localFilePath
        case originalSourcePath
    }

    init(
        id: UUID,
        projectID: UUID,
        title: String,
        type: AssetType,
        tags: [String],
        notes: String,
        status: AssetStatus,
        labels: [AssetStatus]? = nil,
        isFavorite: Bool = false,
        createdAt: Date,
        lastAccessedAt: Date? = nil,
        thumbnailAssetID: UUID? = nil,
        localFilePath: String,
        originalSourcePath: String?
    ) {
        self.id = id
        self.projectID = projectID
        self.title = title
        self.type = type
        self.tags = tags
        self.notes = notes
        self.status = status
        self.labels = Self.normalizedLabels(labels ?? [status])
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.lastAccessedAt = lastAccessedAt
        self.thumbnailAssetID = thumbnailAssetID
        self.localFilePath = localFilePath
        self.originalSourcePath = originalSourcePath
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        projectID = try container.decode(UUID.self, forKey: .projectID)
        title = try container.decode(String.self, forKey: .title)
        type = try container.decode(AssetType.self, forKey: .type)
        tags = try container.decode([String].self, forKey: .tags)
        notes = try container.decode(String.self, forKey: .notes)
        status = try container.decode(AssetStatus.self, forKey: .status)
        labels = Self.normalizedLabels(try container.decodeIfPresent([AssetStatus].self, forKey: .labels) ?? [status])
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        lastAccessedAt = try container.decodeIfPresent(Date.self, forKey: .lastAccessedAt)
        thumbnailAssetID = try container.decodeIfPresent(UUID.self, forKey: .thumbnailAssetID)
        localFilePath = try container.decode(String.self, forKey: .localFilePath)
        originalSourcePath = try container.decodeIfPresent(String.self, forKey: .originalSourcePath)
    }

    static func normalizedLabels(_ labels: [AssetStatus]) -> [AssetStatus] {
        var seen = Set<AssetStatus>()
        return labels.filter { seen.insert($0).inserted }
    }
}

struct Collection: Identifiable, Codable, Hashable {
    let id: UUID
    var projectID: UUID?
    var name: String
    var assetIDs: [UUID]
    var thumbnailAssetID: UUID?
    var assetFolderPaths: [String: String]

    enum CodingKeys: String, CodingKey {
        case id
        case projectID
        case name
        case assetIDs
        case thumbnailAssetID
        case assetFolderPaths
    }

    init(
        id: UUID,
        projectID: UUID?,
        name: String,
        assetIDs: [UUID],
        thumbnailAssetID: UUID? = nil,
        assetFolderPaths: [String: String] = [:]
    ) {
        self.id = id
        self.projectID = projectID
        self.name = name
        self.assetIDs = assetIDs
        self.thumbnailAssetID = thumbnailAssetID
        self.assetFolderPaths = assetFolderPaths
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        projectID = try container.decodeIfPresent(UUID.self, forKey: .projectID)
        name = try container.decode(String.self, forKey: .name)
        assetIDs = try container.decode([UUID].self, forKey: .assetIDs)
        thumbnailAssetID = try container.decodeIfPresent(UUID.self, forKey: .thumbnailAssetID)
        assetFolderPaths = try container.decodeIfPresent([String: String].self, forKey: .assetFolderPaths) ?? [:]
    }
}

enum PostStatus: String, Codable, CaseIterable, Identifiable {
    case idea
    case ready
    case `repeat`

    var id: String { rawValue }

    var title: String {
        rawValue.capitalized
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)

        switch rawValue {
        case "idea":
            self = .idea
        case "ready", "posted":
            self = .ready
        case "repeat":
            self = .repeat
        default:
            self = .idea
        }
    }
}

struct Post: Identifiable, Codable, Hashable {
    let id: UUID
    let projectID: UUID
    var assetID: UUID?
    var platform: String
    var caption: String
    var hashtags: String
    var scheduledAt: Date?
    var postedAt: Date?
    var status: PostStatus
}

struct Metric: Identifiable, Codable, Hashable {
    let id: UUID
    let postID: UUID
    var views: Int
    var likes: Int
    var comments: Int
    var saves: Int
    var shares: Int
    var followersGained: Int?
    var postURL: String?
    var notes: String?
}

struct SocialPostMetric: Identifiable, Codable, Hashable {
    let id: UUID
    var postID: UUID?
    var externalID: String?
    var title: String?
    var platform: String
    var date: Date
    var views: Int
    var likes: Int
    var comments: Int
    var saves: Int
    var shares: Int
    var mediaType: String?
    var mediaProductType: String?
    var mediaURL: String?
    var thumbnailURL: String?
    var classification: SocialMetricClassification?
}

enum SocialMetricClassification: String, Codable, CaseIterable, Identifiable {
    case music
    case personal

    var id: String { rawValue }

    var title: String {
        rawValue.capitalized
    }
}

enum SocialAccountProvider: String, Codable, CaseIterable, Identifiable {
    case instagram
    case tiktok

    var id: String { rawValue }

    var title: String {
        switch self {
        case .instagram: return "Instagram"
        case .tiktok: return "TikTok"
        }
    }

    var platformTitle: String {
        title
    }
}

enum SocialSyncStatus: String, Codable {
    case idle
    case success
    case failed
    case disconnected
}

struct SocialConnectedAccount: Identifiable, Codable, Hashable {
    let id: UUID
    let projectID: UUID
    var provider: SocialAccountProvider
    var handle: String
    var displayName: String
    var isConnected: Bool
    var connectedAt: Date
    var lastSyncAt: Date?
    var lastSyncStatus: SocialSyncStatus
    var lastSyncSummary: String?
    var accessToken: String?
    var refreshToken: String?
}

struct SocialSyncResult {
    var importedCount: Int
    var duplicateCount: Int
    var syncedAt: Date
    var summary: String
}

struct SocialMetricEditorValues: Equatable {
    var postID: UUID? = nil
    var externalID: String = ""
    var title: String = ""
    var platform: String = "Instagram"
    var date: Date = .now
    var views: Int = 0
    var likes: Int = 0
    var comments: Int = 0
    var saves: Int = 0
    var shares: Int = 0
    var classification: SocialMetricClassification? = nil

    init(metric: SocialPostMetric? = nil) {
        guard let metric else { return }
        postID = metric.postID
        externalID = metric.externalID ?? ""
        title = metric.title ?? ""
        platform = metric.platform
        date = metric.date
        views = metric.views
        likes = metric.likes
        comments = metric.comments
        saves = metric.saves
        shares = metric.shares
        classification = metric.classification
    }
}

struct SocialMetricImportPayload: Equatable {
    var postID: UUID? = nil
    var externalID: String = ""
    var title: String = ""
    var platform: String
    var date: Date
    var views: Int
    var likes: Int
    var comments: Int
    var saves: Int
    var shares: Int
    var mediaType: String? = nil
    var mediaProductType: String? = nil
    var mediaURL: String? = nil
    var thumbnailURL: String? = nil
    var classification: SocialMetricClassification? = nil
}

struct SocialMetricImportResult {
    var imported: [SocialPostMetric]
    var duplicateCount: Int
}

struct MetricEditorValues: Equatable {
    var views: Int = 0
    var likes: Int = 0
    var comments: Int = 0
    var saves: Int = 0
    var shares: Int = 0
    var followersGained: Int? = nil
    var postURL: String = ""
    var notes: String = ""

    init(metric: Metric? = nil) {
        guard let metric else { return }
        views = metric.views
        likes = metric.likes
        comments = metric.comments
        saves = metric.saves
        shares = metric.shares
        followersGained = metric.followersGained
        postURL = metric.postURL ?? ""
        notes = metric.notes ?? ""
    }
}

struct Note: Identifiable, Codable, Hashable {
    let id: UUID
    let projectID: UUID
    var content: String
    var updatedAt: Date
}

struct AppData: Codable {
    var projects: [Project]
    var assets: [Asset]
    var collections: [Collection]
    var posts: [Post]
    var metrics: [Metric]
    var socialMetrics: [SocialPostMetric]
    var socialAccounts: [SocialConnectedAccount]
    var notes: [Note]
    var hasAppliedStarterReset: Bool
    var starterResetVersion: Int

    enum CodingKeys: String, CodingKey {
        case projects
        case assets
        case collections
        case posts
        case metrics
        case socialMetrics
        case socialAccounts
        case notes
        case hasAppliedStarterReset
        case starterResetVersion
    }

    init(
        projects: [Project],
        assets: [Asset],
        collections: [Collection],
        posts: [Post],
        metrics: [Metric],
        socialMetrics: [SocialPostMetric],
        socialAccounts: [SocialConnectedAccount],
        notes: [Note],
        hasAppliedStarterReset: Bool = true,
        starterResetVersion: Int = 2
    ) {
        self.projects = projects
        self.assets = assets
        self.collections = collections
        self.posts = posts
        self.metrics = metrics
        self.socialMetrics = socialMetrics
        self.socialAccounts = socialAccounts
        self.notes = notes
        self.hasAppliedStarterReset = hasAppliedStarterReset
        self.starterResetVersion = starterResetVersion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        projects = try container.decode([Project].self, forKey: .projects)
        assets = try container.decode([Asset].self, forKey: .assets)
        collections = try container.decodeIfPresent([Collection].self, forKey: .collections) ?? []
        posts = try container.decode([Post].self, forKey: .posts)
        metrics = try container.decode([Metric].self, forKey: .metrics)
        socialMetrics = try container.decodeIfPresent([SocialPostMetric].self, forKey: .socialMetrics) ?? []
        socialAccounts = try container.decodeIfPresent([SocialConnectedAccount].self, forKey: .socialAccounts) ?? []
        notes = try container.decode([Note].self, forKey: .notes)
        hasAppliedStarterReset = try container.decodeIfPresent(Bool.self, forKey: .hasAppliedStarterReset) ?? false
        starterResetVersion = try container.decodeIfPresent(Int.self, forKey: .starterResetVersion) ?? 0
    }
}
