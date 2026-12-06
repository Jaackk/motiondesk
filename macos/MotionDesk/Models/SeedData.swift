import Foundation

enum SeedData {
    static func make(referenceDate: Date = .now) -> AppData {
        let paleMotionID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55010001")!
        let raskyjackID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55010002")!

        let oceanDreamsAssetID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55020001")!
        let lostWavesAssetID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55020002")!
        let deepDriftAssetID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55020003")!
        let palePost1ID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55030001")!
        let palePost2ID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55030002")!
        let palePost3ID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55030003")!
        let paleCollection1ID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55060001")!
        let paleCollection2ID = UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55060002")!
        let paleExternalInstagramID = "\(paleMotionID.uuidString.lowercased()):instagram:studio-session"

        let calendar = Calendar.current
        let todayAtSix = calendar.date(bySettingHour: 18, minute: 30, second: 0, of: referenceDate)
        let tomorrowAtNoon = calendar.date(byAdding: .day, value: 1, to: calendar.date(bySettingHour: 12, minute: 0, second: 0, of: referenceDate) ?? referenceDate)
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: referenceDate) ?? referenceDate
        let fiveDaysAgo = calendar.date(byAdding: .day, value: -5, to: referenceDate) ?? referenceDate
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: referenceDate) ?? referenceDate
        let eightDaysAgo = calendar.date(byAdding: .day, value: -8, to: referenceDate) ?? referenceDate
        let twelveDaysAgo = calendar.date(byAdding: .day, value: -12, to: referenceDate) ?? referenceDate
        let twentyDaysAgo = calendar.date(byAdding: .day, value: -20, to: referenceDate) ?? referenceDate

        return AppData(
            projects: [
                Project(
                    id: paleMotionID,
                    name: "Pale Motion",
                    description: "Ambient visual worldbuilding and release planning."
                ),
                Project(
                    id: raskyjackID,
                    name: "Raskyjack",
                    description: "Performance clips, riffs, and social rollouts."
                )
            ],
            assets: [
                Asset(
                    id: oceanDreamsAssetID,
                    projectID: paleMotionID,
                    title: "Ocean Dreams Loop",
                    type: .video,
                    tags: ["Ambient", "Underwater", "Lead"],
                    notes: "Primary loop for next TikTok post.",
                    status: .best,
                    createdAt: threeDaysAgo,
                    localFilePath: "ocean-dreams-loop.mov",
                    originalSourcePath: nil
                ),
                Asset(
                    id: lostWavesAssetID,
                    projectID: paleMotionID,
                    title: "Lost in Waves Cover",
                    type: .image,
                    tags: ["Artwork", "Blue", "Cover"],
                    notes: "Still version for Instagram carousel.",
                    status: .used,
                    createdAt: fiveDaysAgo,
                    localFilePath: "lost-in-waves-cover.png",
                    originalSourcePath: nil
                ),
                Asset(
                    id: deepDriftAssetID,
                    projectID: paleMotionID,
                    title: "Deep Drift Stem",
                    type: .audio,
                    tags: ["Stem", "Loop", "Soft"],
                    notes: "Can be reused for snippets or reels.",
                    status: .unused,
                    createdAt: twoDaysAgo,
                    localFilePath: "deep-drift-stem.wav",
                    originalSourcePath: nil
                ),
            ],
            collections: [
                Collection(
                    id: paleCollection1ID,
                    projectID: paleMotionID,
                    name: "Release Visuals",
                    assetIDs: [oceanDreamsAssetID, lostWavesAssetID]
                ),
                Collection(
                    id: paleCollection2ID,
                    projectID: paleMotionID,
                    name: "Sound Sources",
                    assetIDs: [deepDriftAssetID]
                )
            ],
            posts: [
                Post(
                    id: palePost1ID,
                    projectID: paleMotionID,
                    assetID: oceanDreamsAssetID,
                    platform: "TikTok",
                    caption: "drifting through the quiet",
                    hashtags: "#ambient #dreamcore #lofi",
                    scheduledAt: todayAtSix,
                    postedAt: nil,
                    status: .ready
                ),
                Post(
                    id: palePost2ID,
                    projectID: paleMotionID,
                    assetID: lostWavesAssetID,
                    platform: "Instagram",
                    caption: "lost between tides and light",
                    hashtags: "#ocean #nightdrive #cinematic",
                    scheduledAt: nil,
                    postedAt: nil,
                    status: .idea
                ),
                Post(
                    id: palePost3ID,
                    projectID: paleMotionID,
                    assetID: deepDriftAssetID,
                    platform: "Instagram",
                    caption: "slow currents, soft skies",
                    hashtags: "#drift #atmospheric #instagram",
                    scheduledAt: tomorrowAtNoon,
                    postedAt: nil,
                    status: .repeat
                )
            ],
            metrics: [
                Metric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55040001")!,
                    postID: palePost1ID,
                    views: 18240,
                    likes: 1320,
                    comments: 48,
                    saves: 219,
                    shares: 71,
                    followersGained: 23,
                    postURL: nil,
                    notes: "Best ambient post this week."
                ),
                Metric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55040002")!,
                    postID: palePost3ID,
                    views: 9240,
                    likes: 610,
                    comments: 19,
                    saves: 120,
                    shares: 34,
                    followersGained: 9,
                    postURL: nil,
                    notes: "Strong repeat candidate."
                )
            ],
            socialMetrics: [
                SocialPostMetric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55070001")!,
                    postID: palePost1ID,
                    externalID: nil,
                    title: nil,
                    platform: "TikTok",
                    date: twentyDaysAgo,
                    views: 6240,
                    likes: 410,
                    comments: 18,
                    saves: 74,
                    shares: 19,
                    mediaType: nil,
                    mediaProductType: nil,
                    mediaURL: nil,
                    thumbnailURL: nil,
                    classification: nil
                ),
                SocialPostMetric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55070002")!,
                    postID: palePost1ID,
                    externalID: nil,
                    title: nil,
                    platform: "TikTok",
                    date: twelveDaysAgo,
                    views: 11280,
                    likes: 860,
                    comments: 31,
                    saves: 128,
                    shares: 43,
                    mediaType: nil,
                    mediaProductType: nil,
                    mediaURL: nil,
                    thumbnailURL: nil,
                    classification: nil
                ),
                SocialPostMetric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55070003")!,
                    postID: palePost1ID,
                    externalID: nil,
                    title: nil,
                    platform: "TikTok",
                    date: fiveDaysAgo,
                    views: 18240,
                    likes: 1320,
                    comments: 48,
                    saves: 219,
                    shares: 71,
                    mediaType: nil,
                    mediaProductType: nil,
                    mediaURL: nil,
                    thumbnailURL: nil,
                    classification: nil
                ),
                SocialPostMetric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55070004")!,
                    postID: palePost3ID,
                    externalID: nil,
                    title: nil,
                    platform: "Instagram",
                    date: eightDaysAgo,
                    views: 4380,
                    likes: 288,
                    comments: 9,
                    saves: 62,
                    shares: 15,
                    mediaType: nil,
                    mediaProductType: nil,
                    mediaURL: nil,
                    thumbnailURL: nil,
                    classification: nil
                ),
                SocialPostMetric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55070005")!,
                    postID: palePost3ID,
                    externalID: nil,
                    title: nil,
                    platform: "Instagram",
                    date: twoDaysAgo,
                    views: 9240,
                    likes: 610,
                    comments: 19,
                    saves: 120,
                    shares: 34,
                    mediaType: nil,
                    mediaProductType: nil,
                    mediaURL: nil,
                    thumbnailURL: nil,
                    classification: nil
                ),
                SocialPostMetric(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55070006")!,
                    postID: nil,
                    externalID: paleExternalInstagramID,
                    title: "Instagram Post",
                    platform: "Instagram",
                    date: threeDaysAgo,
                    views: 13860,
                    likes: 980,
                    comments: 27,
                    saves: 161,
                    shares: 39,
                    mediaType: nil,
                    mediaProductType: nil,
                    mediaURL: nil,
                    thumbnailURL: nil,
                    classification: nil
                )
            ],
            socialAccounts: [],
            notes: [
                Note(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55050001")!,
                    projectID: paleMotionID,
                    content: "Lean into calm captions, cool blue imagery, and short atmospheric phrases.",
                    updatedAt: referenceDate
                ),
                Note(
                    id: UUID(uuidString: "3F72D49C-BF9E-4C37-9A38-5D8A55050002")!,
                    projectID: raskyjackID,
                    content: "Keep copy looser and more live. Focus on riffs, energy, and real-time moments.",
                    updatedAt: referenceDate
                )
            ]
        )
    }
}
