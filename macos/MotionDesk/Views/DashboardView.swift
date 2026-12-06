import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var store: MotionDeskStore

    let project: Project

    private var posts: [Post] {
        store.posts(for: project.id)
    }

    private var assets: [Asset] {
        store.assets(for: project.id)
    }

    private var metrics: [Metric] {
        store.metrics(for: project.id)
    }

    private var todaysPostsCount: Int {
        let calendar = Calendar.current
        return posts.filter {
            guard let scheduledAt = $0.scheduledAt else { return false }
            return calendar.isDateInToday(scheduledAt)
        }.count
    }

    private var scheduledCount: Int {
        posts.filter { $0.scheduledAt != nil }.count
    }

    private var recentAssetsCount: Int {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .distantPast
        return assets.filter { $0.createdAt >= cutoff }.count
    }

    private var ideasCount: Int {
        posts.filter { $0.status == .idea }.count
    }

    private var topPostLabel: String {
        guard let topMetric = metrics.max(by: { score(for: $0) < score(for: $1) }),
              let post = store.post(withID: topMetric.postID) else {
            return "-"
        }
        return preview(for: post.caption)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                StatCard(title: "Today’s Posts", value: "\(todaysPostsCount)")
                StatCard(title: "Scheduled", value: "\(scheduledCount)")
                StatCard(title: "Top Post", value: topPostLabel)
            }

            HStack(spacing: 16) {
                StatCard(title: "Recent Assets", value: "\(recentAssetsCount)")
                StatCard(title: "Ideas", value: "\(ideasCount)")
            }
        }
    }

    private func score(for metric: Metric) -> Int {
        metric.views + metric.likes * 3 + metric.saves * 5 + metric.shares * 6
    }

    private func preview(for text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : String(trimmed.prefix(22))
    }
}
