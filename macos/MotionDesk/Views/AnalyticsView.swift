import AVFoundation
import AppKit
import Charts
import CryptoKit
import Network
import Security
import SwiftUI
import UniformTypeIdentifiers

struct AnalyticsView: View {
    private static let isGraphDebugLoggingEnabled = false
    private static let isGraphVerboseLoggingEnabled = false

private enum EntryPanelTab: String, CaseIterable, Identifiable {
    case topPosts = "Top Posts"
    case autoPosted = "Auto-Posted"

    var id: String { rawValue }
}

private enum SocialCardSlot: String, CaseIterable, Identifiable {
    case instagram
    case tiktok
    case youtube

    var id: String { rawValue }

    var title: String {
        switch self {
        case .instagram: return "Instagram"
        case .tiktok: return "TikTok"
        case .youtube: return "YouTube"
        }
    }

    var systemImage: String {
        switch self {
        case .instagram: return "camera"
        case .tiktok: return "music.note"
        case .youtube: return "play.rectangle"
        }
    }
}

    enum PlatformFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case tiktok = "TikTok"
        case instagram = "Instagram"
        case youtube = "YouTube"

        var id: String { rawValue }

        func matches(_ platform: String) -> Bool {
            self == .all || platform.localizedCaseInsensitiveCompare(rawValue) == .orderedSame
        }
    }

    enum TimeRangeFilter: String, CaseIterable, Identifiable {
        case sevenDays = "7 Days"
        case thirtyDays = "30 Days"
        case allTime = "All Time"

        var id: String { rawValue }

        var dayCount: Int? {
            switch self {
            case .sevenDays:
                return 7
            case .thirtyDays:
                return 30
            case .allTime:
                return nil
            }
        }

        var chartTitle: String {
            switch self {
            case .sevenDays:
                return "Views Last 7 Days"
            case .thirtyDays:
                return "Views Last 30 Days"
            case .allTime:
                return "Views All Time"
            }
        }
    }

    @EnvironmentObject private var store: MotionDeskStore

    let project: Project
    let availableHeight: CGFloat?

    @State private var platformFilter: PlatformFilter = .all
    @State private var timeRangeFilter: TimeRangeFilter = .allTime
    @State private var selectedEntryID: String?
    @State private var socialMetricDraft = SocialMetricEditorValues()
    @State private var editingMetricID: UUID?
    @State private var isShowingMetricSheet = false
    @State private var metricImportPreview: SocialMetricImportPreview?
    @State private var removalRequest: MotionDeskRemovalRequest?
    @State private var instagramConnectionMessage: String?
    @State private var isConnectingInstagram = false
    @State private var isConnectingTikTok = false
    @State private var tikTokPendingAuthSession: TikTokPendingAuthSession?
    @State private var isShowingConnectSheet = false
    @State private var latestInstagramGraphSyncPreview: [InstagramGraphSyncPreview] = []
    @State private var activeEntryPanelTab: EntryPanelTab = .topPosts
    @State private var isExcludedExpanded = false
    @State private var analyticsHeaderHeight: CGFloat = 0

    init(project: Project, availableHeight: CGFloat? = nil) {
        self.project = project
        self.availableHeight = availableHeight
    }

    private var eligiblePostsByID: [UUID: Post] {
        Dictionary(uniqueKeysWithValues: store.posts(for: project.id)
            .filter(isEligibleSocialPost)
            .map { ($0.id, $0) })
    }

    private var visibleMetrics: [SocialPostMetric] {
        store.socialMetrics(for: project.id)
            .filter { metric in
                if let postID = metric.postID {
                    return eligiblePostsByID[postID] != nil
                }
                return metric.externalID != nil
            }
    }

    private var excludedMetrics: [SocialPostMetric] {
        guard project.name.localizedCaseInsensitiveCompare("Raskyjack") == .orderedSame else {
            return []
        }

        return visibleMetrics.filter { metric in
            metric.platform.localizedCaseInsensitiveCompare("Instagram") == .orderedSame &&
            metric.classification == .personal
        }
    }

    private var analyticsEligibleMetrics: [SocialPostMetric] {
        visibleMetrics.filter { metric in
            !excludedMetrics.contains(where: { $0.id == metric.id })
        }
    }

    private var filteredMetrics: [SocialPostMetric] {
        analyticsEligibleMetrics
            .filter { platformFilter.matches($0.platform) }
            .filter(matchesTimeRange)
    }

    private var filteredVisibleMetrics: [SocialPostMetric] {
        visibleMetrics
            .filter { platformFilter.matches($0.platform) }
            .filter(matchesTimeRange)
    }

    private var analyticsEntries: [SocialAnalyticsEntry] {
        buildEntries(from: filteredMetrics)
    }

    private var visibleEntries: [SocialAnalyticsEntry] {
        buildEntries(from: filteredVisibleMetrics)
    }

    private var topEntries: [SocialAnalyticsEntry] {
        analyticsEntries
    }

    private var autoPostedEntries: [SocialAnalyticsEntry] {
        analyticsEntries.filter { $0.post != nil }
    }

    private var excludedEntries: [SocialAnalyticsEntry] {
        guard project.name.localizedCaseInsensitiveCompare("Raskyjack") == .orderedSame else {
            return []
        }

        let excludedIDs = Set(excludedMetrics.map(\.id))
        return visibleEntries.filter { excludedIDs.contains($0.latestMetric.id) }
    }

    private var activePanelEntries: [SocialAnalyticsEntry] {
        switch activeEntryPanelTab {
        case .topPosts:
            return topEntries
        case .autoPosted:
            return autoPostedEntries
        }
    }

    private var selectableEntries: [SocialAnalyticsEntry] {
        activePanelEntries + excludedEntries.filter { excluded in
            !activePanelEntries.contains(where: { $0.id == excluded.id })
        }
    }

    private var selectedEntry: SocialAnalyticsEntry? {
        visibleEntries.first(where: { $0.id == selectedEntryID }) ?? selectableEntries.first ?? visibleEntries.first
    }

    private var selectedMetricID: UUID? {
        selectedEntry?.latestMetric.id
    }

    private func buildEntries(from metrics: [SocialPostMetric]) -> [SocialAnalyticsEntry] {
        let grouped = Dictionary(grouping: metrics, by: entryKey(for:))

        return grouped.compactMap { key, metrics in
            guard let latestMetric = metrics.max(by: { $0.date < $1.date }) else { return nil }
            let linkedPost = latestMetric.postID.flatMap { eligiblePostsByID[$0] }

            return SocialAnalyticsEntry(
                id: key,
                post: linkedPost,
                externalID: linkedPost == nil ? latestMetric.externalID : nil,
                platform: latestMetric.platform,
                title: entryTitle(for: linkedPost, metric: latestMetric),
                subtitle: linkedPost.map { post in
                    let trimmed = post.caption.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.isEmpty ? nil : trimmed
                } ?? nil,
                asset: linkedPost.flatMap { store.asset(withID: $0.assetID) },
                previewURL: selectedPreviewURL(for: latestMetric),
                mediaType: latestMetric.mediaType,
                mediaProductType: latestMetric.mediaProductType,
                classification: latestMetric.classification,
                latestMetric: latestMetric,
                history: metrics.sorted { $0.date < $1.date }
            )
        }
        .sorted { lhs, rhs in
            if lhs.latestMetric.views == rhs.latestMetric.views {
                return lhs.latestMetric.date > rhs.latestMetric.date
            }
            return lhs.latestMetric.views > rhs.latestMetric.views
        }
    }

    private var socialAccounts: [SocialConnectedAccount] {
        store.socialAccounts(for: project.id)
    }

    private var instagramAccounts: [SocialConnectedAccount] {
        socialAccounts.filter { $0.provider == .instagram }
    }

    private var connectedAccounts: [SocialConnectedAccount] {
        socialAccounts.filter(\.isConnected)
    }

    private var availableLinkedPosts: [Post] {
        Array(eligiblePostsByID.values).sorted { lhs, rhs in
            postDisplayTitle(for: lhs) < postDisplayTitle(for: rhs)
        }
    }

    private var chartData: [AnalyticsChartPoint] {
        chartData(from: filteredMetrics)
    }

    private var selectedTrendData: [AnalyticsChartPoint] {
        guard let selectedEntry else { return [] }
        return chartData(from: selectedEntry.history)
    }

    private var totalViews: Int {
        analyticsEntries.reduce(0) { $0 + $1.latestMetric.views }
    }

    private var postsCreated: Int {
        analyticsEntries.count
    }

    private var bestPostLabel: String {
        analyticsEntries.first?.title ?? "No Posts Yet"
    }

    private var growthValue: Double? {
        let nonZeroBuckets = chartData.filter { $0.views > 0 }
        guard nonZeroBuckets.count >= 2 else { return nil }

        let splitIndex = max(nonZeroBuckets.count / 2, 1)
        let previous = nonZeroBuckets.prefix(splitIndex).reduce(0) { $0 + $1.views }
        let current = nonZeroBuckets.suffix(nonZeroBuckets.count - splitIndex).reduce(0) { $0 + $1.views }

        guard previous > 0, current > 0 else { return nil }
        return ((Double(current) - Double(previous)) / Double(previous)) * 100
    }

    private var growthLabel: String {
        guard let growthValue else { return "—" }
        let prefix = growthValue > 0 ? "+" : ""
        return prefix + growthValue.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private var growthColor: Color {
        guard let growthValue else { return .white }
        if growthValue < 0 {
            return Color(red: 0.86, green: 0.34, blue: 0.34)
        }
        if growthValue > 0 {
            return MotionDeskTheme.success
        }
        return .white
    }

    private var bestPlatformLabel: String {
        let grouped = Dictionary(grouping: analyticsEntries, by: \.platform)
        guard let best = grouped.max(by: { lhs, rhs in
            lhs.value.reduce(0) { $0 + $1.latestMetric.views } < rhs.value.reduce(0) { $0 + $1.latestMetric.views }
        }) else {
            return "—"
        }

        let value = best.value.reduce(0) { $0 + $1.latestMetric.views }
        return value > 0 ? best.key : "—"
    }

    private var bestDayLabel: String {
        let calendar = Calendar.current
        let weekdayAverages = filteredMetrics.reduce(into: [Int: (totalViews: Int, count: Int)]()) { partial, metric in
            let weekday = calendar.component(.weekday, from: metric.date)
            partial[weekday, default: (0, 0)].totalViews += metric.views
            partial[weekday, default: (0, 0)].count += 1
        }

        guard let best = weekdayAverages.max(by: { lhs, rhs in
            let lhsAverage = lhs.value.count == 0 ? 0 : Double(lhs.value.totalViews) / Double(lhs.value.count)
            let rhsAverage = rhs.value.count == 0 ? 0 : Double(rhs.value.totalViews) / Double(rhs.value.count)
            return lhsAverage < rhsAverage
        }), best.value.count > 0, best.value.totalViews > 0 else {
            return "—"
        }

        let formatter = DateFormatter()
        return formatter.weekdaySymbols[max(best.key - 1, 0)]
    }

    private var bestTimeLabel: String {
        let calendar = Calendar.current
        let hourAverages = filteredMetrics.reduce(into: [Int: (totalViews: Int, count: Int)]()) { partial, metric in
            let hour = calendar.component(.hour, from: metric.date)
            partial[hour, default: (0, 0)].totalViews += metric.views
            partial[hour, default: (0, 0)].count += 1
        }

        guard let best = hourAverages.max(by: { lhs, rhs in
            let lhsAverage = lhs.value.count == 0 ? 0 : Double(lhs.value.totalViews) / Double(lhs.value.count)
            let rhsAverage = rhs.value.count == 0 ? 0 : Double(rhs.value.totalViews) / Double(rhs.value.count)
            return lhsAverage < rhsAverage
        }), best.value.count > 0, best.value.totalViews > 0 else {
            return "—"
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "h a"
        let date = calendar.date(bySettingHour: best.key, minute: 0, second: 0, of: .now) ?? .now
        return formatter.string(from: date)
    }

    private var topStatusLabel: String {
        let statusViews = analyticsEntries.reduce(into: [String: Int]()) { partial, entry in
            let label = entry.post?.status.title ?? "External"
            partial[label, default: 0] += entry.latestMetric.views
        }

        guard let best = statusViews.max(by: { $0.value < $1.value }), best.value > 0 else {
            return "—"
        }
        return best.key
    }

    private var averageViewsLabel: String {
        guard postsCreated > 0 else { return "—" }
        return formatted(totalViews / postsCreated)
    }

    private var sharedPanelHeight: CGFloat {
        guard let availableHeight else { return 720 }
        return max(620, availableHeight - analyticsHeaderHeight - 18)
    }

    private var instagramAnalyticsCutoffDate: Date {
        Calendar.current.date(from: DateComponents(year: 2025, month: 10, day: 1)) ?? .distantPast
    }

    private var bestPostInsightLabel: String {
        analyticsEntries.first?.title ?? "—"
    }

    private var worstPostInsightLabel: String {
        analyticsEntries.last?.title ?? "—"
    }

    private var chartHasMeaningfulData: Bool {
        chartData.contains { $0.views > 0 }
    }

    private var isConnectingSocialAccount: Bool {
        isConnectingInstagram || isConnectingTikTok
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 18) {
                summaryStrip
                filterRow

                if instagramConnectionMessage != nil {
                    instagramAccountsPanel
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: AnalyticsHeaderHeightPreferenceKey.self, value: proxy.size.height)
                }
            )

            HStack(alignment: .top, spacing: 20) {
                topPostsPanel
                    .frame(width: 280, alignment: .topLeading)
                    .frame(height: sharedPanelHeight, alignment: .topLeading)

                chartPanel
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .frame(height: sharedPanelHeight, alignment: .topLeading)

                selectedPostPanel
                    .frame(width: 320, alignment: .topLeading)
                    .frame(height: sharedPanelHeight, alignment: .topLeading)
            }
        }
        .sheet(isPresented: $isShowingMetricSheet, content: metricEditorSheet)
        .sheet(item: $metricImportPreview, content: metricImportPreviewSheet)
        .sheet(isPresented: $isShowingConnectSheet, content: connectAccountSheet)
        .overlay(content: removalOverlay)
        .onAppear {
            syncSelection()
        }
        .onChange(of: project.id) { _, _ in
            syncSelection(forceReload: true)
        }
        .onChange(of: visibleEntries.map(\.id)) { _, _ in
            syncSelection()
        }
        .onChange(of: platformFilter) { _, _ in
            syncSelection(forceReload: true)
        }
        .onChange(of: timeRangeFilter) { _, _ in
            syncSelection(forceReload: true)
        }
        .onChange(of: activeEntryPanelTab) { _, _ in
            syncSelection(forceReload: true)
        }
        .onPreferenceChange(AnalyticsHeaderHeightPreferenceKey.self) { height in
            guard height > 0 else { return }
            analyticsHeaderHeight = height
        }
    }

    @ViewBuilder
    private func metricEditorSheet() -> some View {
        SocialMetricEditorSheet(
            values: $socialMetricDraft,
            availablePosts: availableLinkedPosts,
            onSave: {
                saveMetricDraft()
            },
            onCancel: {
                isShowingMetricSheet = false
            },
            projectName: project.name,
            title: editingMetricID == nil ? "Add Metric" : "Edit Metric"
        )
    }

    @ViewBuilder
    private func connectAccountSheet() -> some View {
        SocialAccountConnectSheet(
            instagramAccount: connectedAccount(for: .instagram),
            tikTokAccount: connectedAccount(for: .tiktok),
            instagramSubtitle: connectedAccount(for: .instagram).map { connectedAccountSubtitle(for: $0) } ?? "Connect now",
            tikTokSubtitle: connectedAccount(for: .tiktok).map { connectedAccountSubtitle(for: $0) } ?? "Connect now",
            onConnectInstagram: {
                isShowingConnectSheet = false
                beginInstagramConnection()
            },
            onConnectTikTok: {
                isShowingConnectSheet = false
                beginTikTokConnection()
            },
            onRefreshInstagram: {
                isShowingConnectSheet = false
                if let account = connectedAccount(for: .instagram) {
                    refreshConnectedAccount(account)
                }
            },
            onRefreshTikTok: {
                isShowingConnectSheet = false
                if let account = connectedAccount(for: .tiktok) {
                    refreshConnectedAccount(account)
                }
            },
            onDisconnectInstagram: {
                isShowingConnectSheet = false
                if let account = connectedAccount(for: .instagram) {
                    disconnectConnectedAccount(account)
                }
            },
            onDisconnectTikTok: {
                isShowingConnectSheet = false
                if let account = connectedAccount(for: .tiktok) {
                    disconnectConnectedAccount(account)
                }
            },
            onClose: {
                isShowingConnectSheet = false
            }
        )
    }

    @ViewBuilder
    private func removalOverlay() -> some View {
        if let request = removalRequest {
            MotionDeskRemovalConfirmationDialog(
                name: request.name,
                onConfirm: {
                    let action = request.onConfirm
                    removalRequest = nil
                    action()
                },
                onCancel: {
                    removalRequest = nil
                }
            )
        }
    }

    @ViewBuilder
    private func metricImportPreviewSheet(preview: SocialMetricImportPreview) -> some View {
        SocialMetricImportPreviewSheet(
            preview: preview,
            onCancel: {
                metricImportPreview = nil
            },
            onImport: {
                confirmMetricImport(preview)
            }
        )
    }

    private var summaryStrip: some View {
        HStack(spacing: 16) {
            SocialSummaryCard(title: "Total Views", value: formatted(totalViews))
            SocialSummaryCard(title: "Posts Created", value: "\(postsCreated)")
            SocialSummaryCard(title: "Best Post", value: bestPostLabel, lineLimit: 1)
            SocialSummaryCard(title: "Growth %", value: growthLabel, valueColor: growthColor)
        }
    }

    private var filterRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        ForEach(PlatformFilter.allCases) { filter in
                            Button {
                                platformFilter = filter
                            } label: {
                                FilterChip(title: filter.rawValue, active: platformFilter == filter)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 10) {
                        ForEach(TimeRangeFilter.allCases) { filter in
                            Button {
                                timeRangeFilter = filter
                            } label: {
                                FilterChip(title: filter.rawValue, active: timeRangeFilter == filter)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(3)

                HStack(spacing: 12) {
                    ForEach(SocialCardSlot.allCases) { slot in
                        socialAccountSlotCard(slot)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(2)
            }
        }
    }

    private var instagramAccountsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let instagramConnectionMessage {
                Text(instagramConnectionMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
                            )
                    )
            }
        }
    }

    @ViewBuilder
    private func socialAccountSlotCard(_ slot: SocialCardSlot) -> some View {
        let account = accountForSlot(slot)
        let content = HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(slot == .instagram ? MotionDeskTheme.accent.opacity(0.18) : Color.white.opacity(0.08))
                    .frame(width: 38, height: 38)

                Image(systemName: slot.systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(slot.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .layoutPriority(2)

                    Text(account == nil ? "Disconnected" : "Connected")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(account == nil ? Color.red.opacity(0.9) : MotionDeskTheme.success)
                        .lineLimit(1)
                        .layoutPriority(1)
                }

                Text(account.map(connectedAccountSubtitle(for:)) ?? "Connect for analytics")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.68))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(account?.lastSyncAt.map { "Updated " + $0.formatted(date: .abbreviated, time: .shortened) } ?? " ")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            if let account {
                HStack(spacing: 8) {
                    Button {
                        refreshConnectedAccount(account)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.82))
                            .frame(width: 30, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isConnectingSocialAccount)

                    Button {
                        disconnectConnectedAccount(account)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.red.opacity(0.9))
                            .frame(width: 30, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isConnectingSocialAccount)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minWidth: 280, maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
        )

        if account == nil, slot != .youtube {
            Button {
                isShowingConnectSheet = true
            } label: {
                content
            }
            .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var topPostsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ForEach(EntryPanelTab.allCases) { tab in
                    Button {
                        activeEntryPanelTab = tab
                    } label: {
                        FilterChip(title: tab.rawValue, active: activeEntryPanelTab == tab)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if activePanelEntries.isEmpty {
                        SocialEmptyState(
                            title: activeEntryPanelTab == .topPosts ? "No top posts" : "No auto-posted posts",
                            message: activeEntryPanelTab == .topPosts
                                ? "Stored social metrics will appear here once this project has local analytics data."
                                : "Planner-linked social posts will appear here once this project has local analytics data."
                        )
                    } else {
                        ForEach(activePanelEntries) { entry in
                            topPostRow(entry)
                        }
                    }

                    if project.name.localizedCaseInsensitiveCompare("Raskyjack") == .orderedSame {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                isExcludedExpanded.toggle()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isExcludedExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.6))

                                    Text("Excluded")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.white)

                                    if !excludedEntries.isEmpty {
                                        Text("\(excludedEntries.count)")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.68))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(Color.white.opacity(0.06)))
                                    }

                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)

                            if isExcludedExpanded {
                                if excludedEntries.isEmpty {
                                    Text("No excluded Instagram posts match the current filters.")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color.white.opacity(0.5))
                                        .padding(.top, 2)
                                } else {
                                    ForEach(excludedEntries) { entry in
                                        topPostRow(entry)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(PanelBackground())
    }

    private var chartPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 12) {
                Text(timeRangeFilter.chartTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer(minLength: 12)

                Button {
                    isShowingConnectSheet = true
                } label: {
                    analyticsActionButton(isConnectingSocialAccount ? "Connecting…" : "Connect", systemImage: "person.crop.circle.badge.plus")
                }
                .buttonStyle(.plain)
                .disabled(isConnectingSocialAccount)

                Button {
                    beginCreatingMetric()
                } label: {
                    analyticsActionButton("Add Metric", systemImage: "plus")
                }
                .buttonStyle(.plain)

                Button {
                    beginImportMetrics()
                } label: {
                    analyticsActionButton("Import Metrics", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.plain)
            }

            if chartHasMeaningfulData {
                SocialViewsChart(data: chartData, timeRangeFilter: timeRangeFilter)
                    .frame(height: 280)
                    .background(fieldBackground)
            } else {
                SocialEmptyState(
                    title: "No chart data yet",
                    message: "Visible social metrics will appear here once this project has stored analytics history."
                )
                .frame(maxWidth: .infinity, minHeight: 280)
                .background(fieldBackground)
            }

            insightsGrid
        }
        .padding(20)
        .background(PanelBackground())
    }

    private var selectedPostPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Spacer()

                    if selectedEntry != nil {
                        Button {
                            beginEditingSelectedMetric()
                        } label: {
                            analyticsTextActionButton("Edit Metric")
                        }
                        .buttonStyle(.plain)

                        Button {
                            requestDeleteSelectedMetric()
                        } label: {
                            analyticsTextActionButton("Delete")
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let selectedEntry {
                    let metric = selectedEntry.latestMetric

                    AnalyticsAssetPreview(
                        asset: selectedEntry.asset,
                        remotePreviewURL: selectedEntry.previewURL,
                        remoteMediaType: selectedEntry.mediaType,
                        remoteMediaProductType: selectedEntry.mediaProductType
                    )
                        .frame(height: 148)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(selectedEntry.title)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)

                        Text(selectedEntry.subtitle ?? "Stored social analytics without an attached Planner post.")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.68))
                            .lineLimit(3)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        metadataRow(label: "Platform", value: selectedEntry.platform)
                        metadataRow(label: "Status", value: selectedEntry.post?.status.title ?? "External")
                        metadataRow(label: "Timing", value: scheduleLabel(for: selectedEntry))
                    }

                    if shouldShowInstagramClassification(for: selectedEntry) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Classification")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)

                            HStack(spacing: 10) {
                                ForEach(SocialMetricClassification.allCases) { classification in
                                    Button {
                                        updateClassification(classification, for: selectedEntry)
                                    } label: {
                                        FilterChip(title: classification.title, active: selectedEntry.classification == classification)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        statBlock(title: "Views", value: formatted(metric.views))
                        statBlock(title: "Likes", value: formatted(metric.likes))
                        statBlock(title: "Comments", value: formatted(metric.comments))
                        statBlock(title: "Saves", value: formatted(metric.saves))
                        statBlock(title: "Shares", value: formatted(metric.shares))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Engagement Trend")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)

                        if selectedTrendData.filter({ $0.views > 0 }).count >= 2 {
                            SocialMiniTrend(data: selectedTrendData)
                                .frame(height: 72)
                                .background(fieldBackground)
                        } else {
                            Text("A fuller trend view will appear as more local analytics points build up.")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.white.opacity(0.56))
                                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                                .padding(.horizontal, 14)
                                .background(fieldBackground)
                        }
                    }
                } else {
                    SocialEmptyState(
                        title: "No post selected",
                        message: "Choose a visible post to inspect its analytics."
                    )
                }
            }
        }
        .padding(20)
        .background(PanelBackground())
    }

    private func topPostRow(_ entry: SocialAnalyticsEntry) -> some View {
        let isSelected = selectedEntryID == entry.id

        return Button {
            selectedEntryID = entry.id
        } label: {
            HStack(spacing: 12) {
                AnalyticsAssetPreview(
                    asset: entry.asset,
                    remotePreviewURL: entry.previewURL,
                    remoteMediaType: entry.mediaType,
                    remoteMediaProductType: entry.mediaProductType
                )
                    .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(entry.platform)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.56))

                        if activeEntryPanelTab == .autoPosted, entry.post != nil {
                            Circle()
                                .fill(Color.white.opacity(0.18))
                                .frame(width: 3, height: 3)

                            Text("Planner")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.white.opacity(0.56))
                        }

                        Circle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 3, height: 3)

                        Text("\(formatted(entry.latestMetric.views)) views")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.74))
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.08) : Color.white.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(
                                isSelected ? Color.white.opacity(0.12) : Color.white.opacity(0.05),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func metadataRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.5))

            Spacer()

            Text(value)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
        }
    }

    private func statBlock(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.56))

            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
        .padding(12)
        .background(fieldBackground)
    }

    private var insightsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Insights")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                spacing: 12
            ) {
                SocialInsightTile(title: "Best Platform", value: bestPlatformLabel)
                SocialInsightTile(title: "Best Day", value: bestDayLabel)
                SocialInsightTile(title: "Best Time", value: bestTimeLabel)
                SocialInsightTile(title: "Top Status", value: topStatusLabel)
                SocialInsightTile(title: "Growth %", value: growthLabel)
                SocialInsightTile(title: "Avg Views/Post", value: averageViewsLabel)
                SocialInsightTile(title: "Best Post", value: bestPostInsightLabel)
                SocialInsightTile(title: "Worst Post", value: worstPostInsightLabel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(18)
        .background(fieldBackground)
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.04))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
            )
    }

    private func syncSelection(forceReload: Bool = false) {
        debugGraphLog("analytics panel counts", message: "top=\(topEntries.count) • auto=\(autoPostedEntries.count) • excluded=\(excludedEntries.count)")

        guard let firstEntry = selectableEntries.first ?? visibleEntries.first else {
            selectedEntryID = nil
            return
        }

        if forceReload || !visibleEntries.contains(where: { $0.id == selectedEntryID }) {
            selectedEntryID = firstEntry.id
        }
    }

    private func isEligibleSocialPost(_ post: Post) -> Bool {
        guard !post.platform.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }

        if project.name.localizedCaseInsensitiveCompare("Raskyjack") == .orderedSame,
           post.platform.localizedCaseInsensitiveCompare("Instagram") == .orderedSame {
            return !excludedPersonalInstagramPostIDs.contains(post.id)
        }

        return true
    }

    // Reserved for future Raskyjack Instagram post-level personal/music separation.
    private var excludedPersonalInstagramPostIDs: Set<UUID> {
        []
    }

    private func matchesTimeRange(_ metric: SocialPostMetric) -> Bool {
        if metric.platform.localizedCaseInsensitiveCompare("Instagram") == .orderedSame,
           metric.date < instagramAnalyticsCutoffDate {
            return false
        }

        guard let dayCount = timeRangeFilter.dayCount else { return true }
        let cutoff = Calendar.current.date(byAdding: .day, value: -dayCount, to: .now) ?? .distantPast
        return metric.date >= cutoff
    }

    private func entryKey(for metric: SocialPostMetric) -> String {
        if let postID = metric.postID {
            return "post:\(postID.uuidString.lowercased())"
        }
        if let externalID = metric.externalID?.lowercased() {
            return "external:\(externalID)"
        }
        return "metric:\(metric.id.uuidString.lowercased())"
    }

    private func entryTitle(for post: Post?, metric: SocialPostMetric) -> String {
        if let title = metric.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }

        if let post {
            if let assetTitle = store.asset(withID: post.assetID)?.title, !assetTitle.isEmpty {
                return assetTitle
            }

            let trimmed = post.caption.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return String(trimmed.prefix(28))
            }
        }

        return "\(metric.platform) Post"
    }

    private func selectedPreviewURL(for metric: SocialPostMetric) -> String? {
        let mediaType = metric.mediaType?.uppercased()
        let mediaProductType = metric.mediaProductType?.uppercased()

        let selectedURL: String?
        let sourceLabel: String

        if mediaProductType == "REELS" || mediaType == "VIDEO" {
            selectedURL = metric.thumbnailURL ?? metric.mediaURL
            sourceLabel = metric.thumbnailURL != nil ? "thumbnailURL" : (metric.mediaURL != nil ? "mediaURL" : "fallback")
        } else if mediaType == "IMAGE" {
            selectedURL = metric.mediaURL ?? metric.thumbnailURL
            sourceLabel = metric.mediaURL != nil ? "mediaURL" : (metric.thumbnailURL != nil ? "thumbnailURL" : "fallback")
        } else if mediaType == "CAROUSEL_ALBUM" {
            selectedURL = metric.thumbnailURL ?? metric.mediaURL
            sourceLabel = metric.thumbnailURL != nil ? "thumbnailURL" : (metric.mediaURL != nil ? "mediaURL" : "fallback")
        } else {
            selectedURL = metric.thumbnailURL ?? metric.mediaURL
            sourceLabel = metric.thumbnailURL != nil ? "thumbnailURL" : (metric.mediaURL != nil ? "mediaURL" : "fallback")
        }

        if metric.platform.localizedCaseInsensitiveCompare("Instagram") == .orderedSame {
            debugGraphLog(
                "preview source",
                message: "mediaId=\(metric.externalID ?? metric.id.uuidString) • mediaType=\(metric.mediaType ?? "unknown") • mediaProductType=\(metric.mediaProductType ?? "unknown") • thumbnail=\(metric.thumbnailURL == nil ? "missing" : "present") • media=\(metric.mediaURL == nil ? "missing" : "present") • chosen=\(sourceLabel)"
            )
        }

        return selectedURL
    }

    private func shouldShowInstagramClassification(for entry: SocialAnalyticsEntry) -> Bool {
        project.name.localizedCaseInsensitiveCompare("Raskyjack") == .orderedSame &&
        entry.post == nil &&
        entry.platform.localizedCaseInsensitiveCompare("Instagram") == .orderedSame
    }

    private func updateClassification(_ classification: SocialMetricClassification, for entry: SocialAnalyticsEntry) {
        store.updateSocialMetricClassification(
            projectID: project.id,
            postID: entry.post?.id,
            externalID: entry.externalID,
            classification: classification
        )
        debugGraphLog("classification updated", message: "entry=\(entry.id) • classification=\(classification.rawValue)")
        syncSelection()
    }

    private func postDisplayTitle(for post: Post) -> String {
        if let assetTitle = store.asset(withID: post.assetID)?.title, !assetTitle.isEmpty {
            return assetTitle
        }

        let trimmed = post.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return String(trimmed.prefix(28))
        }

        return "\(project.name) Post"
    }

    private func beginCreatingMetric() {
        editingMetricID = nil
        socialMetricDraft = SocialMetricEditorValues()

        if let selectedEntry {
            socialMetricDraft.postID = selectedEntry.post?.id
            socialMetricDraft.platform = selectedEntry.platform
            socialMetricDraft.title = selectedEntry.post == nil ? selectedEntry.title : ""
            socialMetricDraft.externalID = selectedEntry.externalID ?? ""
        } else if let firstPost = eligiblePostsByID.values.first {
            socialMetricDraft.postID = firstPost.id
            socialMetricDraft.platform = firstPost.platform
        }

        isShowingMetricSheet = true
    }

    private func beginEditingSelectedMetric() {
        guard let selectedMetricID, let metric = store.socialMetric(withID: selectedMetricID) else { return }
        editingMetricID = selectedMetricID
        socialMetricDraft = SocialMetricEditorValues(metric: metric)
        isShowingMetricSheet = true
    }

    private func saveMetricDraft() {
        if let editingMetricID {
            store.updateSocialMetric(metricID: editingMetricID, projectID: project.id, values: socialMetricDraft)
        } else {
            let created = store.createSocialMetric(projectID: project.id, values: socialMetricDraft)
            selectedEntryID = entryKey(for: created)
        }

        isShowingMetricSheet = false
        syncSelection(forceReload: false)
    }

    private func requestDeleteSelectedMetric() {
        guard let selectedEntry, let selectedMetricID else { return }
        removalRequest = MotionDeskRemovalRequest(
            name: selectedEntry.title,
            onConfirm: {
                store.removeSocialMetric(selectedMetricID)
                syncSelection(forceReload: true)
            }
        )
    }

    private func disconnectConnectedAccount(_ account: SocialConnectedAccount) {
        store.disconnectSocialAccount(account.id)
        instagramConnectionMessage = nil
    }

    private func refreshConnectedAccount(_ account: SocialConnectedAccount) {
        switch account.provider {
        case .instagram:
            guard let accessToken = account.accessToken, !accessToken.isEmpty else {
                instagramConnectionMessage = "Reconnect Instagram to refresh this account."
                return
            }

            isConnectingInstagram = true
            instagramConnectionMessage = "Refreshing Instagram sync…"

            Task {
                await runInstagramSync(accessToken: accessToken)
                isConnectingInstagram = false
            }
        case .tiktok:
            guard let accessToken = account.accessToken, !accessToken.isEmpty else {
                instagramConnectionMessage = "Reconnect TikTok to refresh this account."
                return
            }

            isConnectingTikTok = true
            instagramConnectionMessage = "Refreshing TikTok sync…"

            Task {
                await runTikTokSync(accessToken: accessToken, existingAccount: account)
                isConnectingTikTok = false
            }
        }
    }

    private func beginInstagramConnection() {
        guard let config = InstagramOAuthConfig.load() else {
            instagramConnectionMessage = "Set MOTION_DESK_INSTAGRAM_CLIENT_ID and MOTION_DESK_INSTAGRAM_CLIENT_SECRET to enable account connection."
            return
        }

        isConnectingInstagram = true
        instagramConnectionMessage = "Opening account sign-in…"

        Task {
            await runInstagramOAuth(config: config)
        }
    }

    private func beginTikTokConnection() {
        guard let config = TikTokOAuthConfig.load() else {
            instagramConnectionMessage = "Set MOTION_DESK_TIKTOK_CLIENT_KEY and MOTION_DESK_TIKTOK_CLIENT_SECRET to enable TikTok connection."
            return
        }

        isConnectingTikTok = true
        instagramConnectionMessage = "Opening TikTok sign-in…"

        Task {
            await runTikTokOAuth(config: config)
        }
    }

    private func runInstagramOAuth(config: InstagramOAuthConfig) async {
        defer {
            isConnectingInstagram = false
        }

        let state = UUID().uuidString.lowercased()
        let configID = "1254308396916732"

        var components = URLComponents(string: "https://www.facebook.com/v19.0/dialog/oauth")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "config_id", value: configID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: state)
        ]

        guard let authURL = components?.url else {
            instagramConnectionMessage = "Unable to build the Instagram authorization request."
            return
        }

        debugGraphLog("oauth auth url", message: "client_id=\(config.clientID) • config_id=\(configID) • redirect_uri=\(config.redirectURI)")

        do {
            let callbackServer = try InstagramOAuthCallbackServer(config: config)
            let callbackTask = Task {
                try await callbackServer.waitForCallback()
            }

            if !NSWorkspace.shared.open(authURL) {
                callbackServer.cancel()
                callbackTask.cancel()
                instagramConnectionMessage = "Unable to open the browser for Instagram sign-in."
                return
            }

            instagramConnectionMessage = "Waiting for the Instagram callback…"
            let callbackURL = try await callbackTask.value
            await finishInstagramConnection(callbackURL: callbackURL, expectedState: state, config: config)
        } catch {
            instagramConnectionMessage = error.localizedDescription
        }
    }

    private func runTikTokOAuth(config: TikTokOAuthConfig) async {
        let state = UUID().uuidString.lowercased()
        let verifier = makeTikTokPKCEVerifier()
        let challenge = makeTikTokPKCEChallenge(from: verifier)
        let pendingSession = TikTokPendingAuthSession(
            state: state,
            verifier: verifier,
            redirectURI: config.redirectURI
        )
        tikTokPendingAuthSession = pendingSession
        socialAuthLog("TikTok auth started")

        var components = URLComponents(string: "https://www.tiktok.com/v2/auth/authorize/")
        components?.queryItems = [
            URLQueryItem(name: "client_key", value: config.clientKey),
            URLQueryItem(name: "redirect_uri", value: pendingSession.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "user.info.basic,user.info.profile,video.list"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]

        guard let authURL = components?.url else {
            isConnectingTikTok = false
            tikTokPendingAuthSession = nil
            instagramConnectionMessage = "Unable to build the TikTok authorization request."
            return
        }

        do {
            let callbackServer = try InstagramOAuthCallbackServer(
                host: config.callbackHost,
                port: config.callbackPort,
                platformName: "TikTok"
            )
            let callbackTask = Task {
                try await callbackServer.waitForCallback()
            }

            if !NSWorkspace.shared.open(authURL) {
                callbackServer.cancel()
                callbackTask.cancel()
                isConnectingTikTok = false
                tikTokPendingAuthSession = nil
                instagramConnectionMessage = "Unable to open the browser for TikTok sign-in."
                return
            }

            instagramConnectionMessage = "Waiting for the TikTok callback…"
            let callbackURL = try await callbackTask.value
            await finishTikTokConnection(callbackURL: callbackURL, config: config)
        } catch {
            isConnectingTikTok = false
            tikTokPendingAuthSession = nil
            socialAuthLog("TikTok auth failed", detail: error.localizedDescription)
            instagramConnectionMessage = error.localizedDescription
        }
    }

    private func finishInstagramConnection(
        callbackURL: URL,
        expectedState: String,
        config: InstagramOAuthConfig
    ) async {
        debugGraphLog("oauth callback received", message: callbackURL.absoluteString)

        guard let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
            instagramConnectionMessage = "Instagram returned an unreadable callback."
            return
        }

        if let error = components.queryItems?.first(where: { $0.name == "error_description" })?.value
            ?? components.queryItems?.first(where: { $0.name == "error" })?.value {
            instagramConnectionMessage = error
            return
        }

        let returnedState = components.queryItems?.first(where: { $0.name == "state" })?.value
        guard returnedState == expectedState else {
            instagramConnectionMessage = "Instagram sign-in returned an unexpected state."
            return
        }

        guard let code = components.queryItems?.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            instagramConnectionMessage = "Instagram did not return an authorization code."
            return
        }

        do {
            let token = try await exchangeInstagramCode(code: code, config: config)
            debugGraphLog("oauth token", message: "exchanged_token=\(maskedToken(token))")
            await runInstagramSync(accessToken: token)
        } catch {
            instagramConnectionMessage = error.localizedDescription
        }
    }

    private func finishTikTokConnection(
        callbackURL: URL,
        config: TikTokOAuthConfig
    ) async {
        defer {
            isConnectingTikTok = false
            tikTokPendingAuthSession = nil
        }

        socialAuthLog("TikTok callback received")

        guard let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
            instagramConnectionMessage = "TikTok returned an unreadable callback."
            return
        }

        guard let pendingSession = tikTokPendingAuthSession else {
            instagramConnectionMessage = "TikTok sign-in session expired before completion."
            return
        }

        let callbackCode = components.queryItems?.first(where: { $0.name == "code" })?.value
        let callbackState = components.queryItems?.first(where: { $0.name == "state" })?.value
        let callbackError = components.queryItems?.first(where: { $0.name == "error_description" })?.value
            ?? components.queryItems?.first(where: { $0.name == "error" })?.value

        if let error = callbackError {
            instagramConnectionMessage = error
            return
        }

        let returnedState = callbackState
        guard returnedState == pendingSession.state else {
            instagramConnectionMessage = "TikTok sign-in returned an unexpected state."
            return
        }

        guard let code = callbackCode, !code.isEmpty else {
            instagramConnectionMessage = "TikTok did not return an authorization code."
            return
        }

        do {
            let tokenResponse = try await exchangeTikTokCode(
                code: code,
                verifier: pendingSession.verifier,
                redirectURI: pendingSession.redirectURI,
                config: config
            )

            var handle = tokenResponse.openID ?? "tiktok-user"
            var displayName = "TikTok User"

            do {
                let profile = try await fetchTikTokProfile(accessToken: tokenResponse.accessToken)
                handle = preferredTikTokHandle(from: profile, fallback: tokenResponse.openID) ?? "tiktok-user"
                displayName = preferredTikTokDisplayName(from: profile) ?? handle
            } catch {
                socialAuthLog("TikTok profile fetch skipped", detail: error.localizedDescription)
            }

            if let account = store.upsertTikTokOAuthAccount(
                projectID: project.id,
                handle: handle,
                displayName: displayName,
                accessToken: tokenResponse.accessToken,
                refreshToken: tokenResponse.refreshToken
            ) {
                socialAuthLog("TikTok account saved", detail: account.displayName.isEmpty ? account.handle : account.displayName)
                await runTikTokSync(accessToken: tokenResponse.accessToken, existingAccount: account)
            } else {
                instagramConnectionMessage = "TikTok connected, but the local account record could not be saved."
            }
        } catch {
            socialAuthLog("TikTok token exchange failed", detail: error.localizedDescription)
            instagramConnectionMessage = error.localizedDescription
        }
    }

    private func runInstagramSync(accessToken: String) async {
        socialAuthLog("Instagram sync started")
        do {
            let syncOutcome = try await runPostLoginMetaGraphDebugFetch(accessToken: accessToken)
            let instagramAccountID = syncOutcome.instagramAccountID
            let username = try await fetchInstagramUsername(instagramAccountID: instagramAccountID, accessToken: accessToken)
            instagramConnectionMessage = nil

            if let account = store.upsertInstagramOAuthAccount(
                projectID: project.id,
                username: username,
                accessToken: accessToken
            ) {
                store.markSocialAccountSynced(
                    account.id,
                    summary: "Imported \(syncOutcome.importedCount) • Skipped \(syncOutcome.duplicateCount)"
                )
                socialAuthLog("Instagram sync completed", detail: "imported=\(syncOutcome.importedCount) • duplicates=\(syncOutcome.duplicateCount)")
                instagramConnectionMessage = "Connected Instagram account \(account.handle)"
            } else {
                instagramConnectionMessage = "Instagram connected, but the local account record could not be saved."
            }
        } catch {
            socialAuthLog("Instagram sync failed", detail: error.localizedDescription)
            instagramConnectionMessage = error.localizedDescription
        }
    }

    private func runTikTokSync(accessToken: String, existingAccount: SocialConnectedAccount) async {
        socialAuthLog("TikTok sync started")

        do {
            let profile = try? await fetchTikTokProfile(accessToken: accessToken)

            let refreshedAccount = store.upsertTikTokOAuthAccount(
                projectID: project.id,
                handle: preferredTikTokHandle(from: profile, fallback: existingAccount.handle) ?? existingAccount.handle,
                displayName: preferredTikTokDisplayName(from: profile) ?? existingAccount.displayName,
                accessToken: accessToken,
                refreshToken: existingAccount.refreshToken
            ) ?? existingAccount

            let videos = try await fetchTikTokVideos(accessToken: accessToken)
            let payloads = tikTokMetricImportPayloads(from: videos)
            let importResult = store.importSocialMetrics(projectID: project.id, payloads: payloads)

            store.markSocialAccountSynced(
                refreshedAccount.id,
                summary: "Imported \(importResult.imported.count) • Skipped \(importResult.duplicateCount)"
            )

            socialAuthLog(
                "TikTok sync completed",
                detail: "videos=\(videos.count) • imported=\(importResult.imported.count) • duplicates=\(importResult.duplicateCount)"
            )

            instagramConnectionMessage = "Connected TikTok account \(refreshedAccount.displayName.isEmpty ? refreshedAccount.handle : refreshedAccount.displayName)"
        } catch {
            socialAuthLog("TikTok sync failed", detail: error.localizedDescription)
            instagramConnectionMessage = "Connected TikTok account \(existingAccount.displayName.isEmpty ? existingAccount.handle : existingAccount.displayName), but TikTok video import failed."
        }
    }

    private func exchangeInstagramCode(code: String, config: InstagramOAuthConfig) async throws -> String {
        guard let tokenURL = URL(string: "https://graph.facebook.com/v19.0/oauth/access_token") else {
            throw InstagramOAuthError.invalidConfiguration
        }

        debugGraphLog("oauth token exchange", message: "endpoint=\(tokenURL.absoluteString)")

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "client_secret", value: config.clientSecret),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "code", value: code)
        ]

        var bodyComponents = URLComponents()
        bodyComponents.queryItems = bodyItems
        request.httpBody = bodyComponents.percentEncodedQuery?.data(using: .utf8)

        debugGraphLog("oauth token exchange params", message: "client_id=\(config.clientID) • client_secret=\(maskedSecret(config.clientSecret)) • grant_type=authorization_code • redirect_uri=\(config.redirectURI) • code=\(maskedCode(code))")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstagramOAuthError.invalidResponse
        }

        debugGraphLog("oauth token exchange", message: "HTTP \(httpResponse.statusCode)")

        if !(200...299).contains(httpResponse.statusCode) {
            throw InstagramOAuthError.exchangeFailed(message: oauthErrorMessage(from: data) ?? "Instagram token exchange failed.")
        }

        let decoded = try JSONDecoder().decode(InstagramAccessTokenResponse.self, from: data)
        return decoded.accessToken
    }

    private func exchangeTikTokCode(code: String, verifier: String, redirectURI: String, config: TikTokOAuthConfig) async throws -> TikTokAccessTokenResponse {
        guard let tokenURL = URL(string: "https://open.tiktokapis.com/v2/oauth/token/") else {
            throw TikTokOAuthError.invalidConfiguration
        }

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyItems = [
            URLQueryItem(name: "client_key", value: config.clientKey),
            URLQueryItem(name: "client_secret", value: config.clientSecret),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_verifier", value: verifier)
        ]

        var bodyComponents = URLComponents()
        bodyComponents.queryItems = bodyItems
        request.httpBody = bodyComponents.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TikTokOAuthError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            socialAuthLog("TikTok token exchange failed", detail: oauthErrorMessage(from: data) ?? "HTTP \(httpResponse.statusCode)")
            throw TikTokOAuthError.exchangeFailed(message: oauthErrorMessage(from: data) ?? "TikTok token exchange failed.")
        }

        let decoded: TikTokAccessTokenEnvelope
        do {
            decoded = try JSONDecoder().decode(TikTokAccessTokenEnvelope.self, from: data)
        } catch {
            socialAuthLog("TikTok token decode failed", detail: "\(error.localizedDescription) • body=\(rawResponseBody(from: data))")
            throw TikTokOAuthError.exchangeFailed(message: "TikTok token response could not be decoded.")
        }

        let accessToken = decoded.accessToken ?? decoded.data?.accessToken
        let refreshToken = decoded.refreshToken ?? decoded.data?.refreshToken
        let openID = decoded.openID ?? decoded.data?.openID

        guard let accessToken, !accessToken.isEmpty else {
            let message = decoded.errorDescription
                ?? decoded.error
                ?? oauthErrorMessage(from: data)
                ?? "TikTok token response missing access token."
            socialAuthLog("TikTok token exchange failed", detail: message)
            throw TikTokOAuthError.exchangeFailed(message: message)
        }

        return TikTokAccessTokenResponse(
            accessToken: accessToken,
            refreshToken: refreshToken,
            openID: openID
        )
    }

    private func fetchInstagramUsername(instagramAccountID: String, accessToken: String) async throws -> String {
        var components = URLComponents(string: "https://graph.facebook.com/v19.0/\(instagramAccountID)")
        components?.queryItems = [
            URLQueryItem(name: "fields", value: "username"),
            URLQueryItem(name: "access_token", value: accessToken)
        ]

        guard let url = components?.url else {
            throw InstagramOAuthError.invalidConfiguration
        }

        debugGraphLog("profile fetch request", message: "igUserId=\(instagramAccountID)")

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstagramOAuthError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let message = oauthErrorMessage(from: data) ?? "Instagram user lookup failed."
            debugGraphLog("profile fetch failed", message: message)
            throw InstagramOAuthError.exchangeFailed(message: message)
        }

        let decoded = try JSONDecoder().decode(InstagramUserResponse.self, from: data)
        debugGraphLog("profile fetch success", message: "username=\(decoded.username)")
        return decoded.username
    }

    private func fetchTikTokProfile(accessToken: String) async throws -> TikTokUserInfo {
        var components = URLComponents(string: "https://open.tiktokapis.com/v2/user/info/")
        components?.queryItems = [
            URLQueryItem(name: "fields", value: "open_id,display_name,username")
        ]

        guard let url = components?.url else {
            throw TikTokOAuthError.invalidConfiguration
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TikTokOAuthError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let message = oauthErrorMessage(from: data) ?? "TikTok profile lookup failed."
            socialAuthLog("TikTok profile fetch failed", detail: message)
            throw TikTokOAuthError.exchangeFailed(message: message)
        }

        do {
            let decoded = try JSONDecoder().decode(TikTokUserInfoResponse.self, from: data)
            return decoded.data.user
        } catch {
            socialAuthLog("TikTok profile decode failed", detail: error.localizedDescription)
            throw TikTokOAuthError.exchangeFailed(message: "TikTok profile response could not be decoded.")
        }
    }

    private func fetchTikTokVideos(accessToken: String) async throws -> [TikTokVideoItem] {
        guard let baseURL = URL(string: "https://open.tiktokapis.com/v2/video/list/") else {
            throw TikTokOAuthError.invalidConfiguration
        }

        var videos: [TikTokVideoItem] = []
        var cursor: Int?
        var hasMore = true

        while hasMore {
            var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
            components?.queryItems = [
                URLQueryItem(
                    name: "fields",
                    value: "id,title,video_description,create_time,cover_image_url,share_url,view_count,like_count,comment_count,share_count"
                )
            ]

            guard let url = components?.url else {
                throw TikTokOAuthError.invalidConfiguration
            }

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONEncoder().encode(TikTokVideoListRequestBody(cursor: cursor, maxCount: 20))

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw TikTokOAuthError.invalidResponse
            }

            if !(200...299).contains(httpResponse.statusCode) {
                let message = oauthErrorMessage(from: data) ?? "TikTok video list failed."
                socialAuthLog("TikTok video fetch failed", detail: message)
                throw TikTokOAuthError.exchangeFailed(message: message)
            }

            let decoded = try JSONDecoder().decode(TikTokVideoListResponse.self, from: data)
            videos.append(contentsOf: decoded.data.videos)
            hasMore = decoded.data.hasMore
            cursor = decoded.data.cursor
        }

        return videos
    }

    private func runPostLoginMetaGraphDebugFetch(accessToken: String) async throws -> InstagramGraphSyncOutcome {
        let pages = try await fetchFacebookPages(accessToken: accessToken)
        debugGraphLog("pages fetched", message: "count=\(pages.count)")

        guard let selectedPage = pages.first(where: { $0.name == "Raskyjack" }) ?? pages.first else {
            debugGraphLog("selected page", message: "No Facebook pages were returned for this account.")
            throw InstagramOAuthError.exchangeFailed(message: "No Facebook pages were returned for this account.")
        }

        debugGraphLog("selected page", message: "id=\(selectedPage.id) • name=\(selectedPage.name)")

        guard let instagramBusinessAccountID = try await fetchInstagramBusinessAccountID(
            pageID: selectedPage.id,
            pageAccessToken: selectedPage.accessToken
        ) else {
            debugGraphLog("instagram business account", message: "No instagram_business_account or connected_instagram_account found for page \(selectedPage.id).")
            throw InstagramOAuthError.exchangeFailed(message: "No Instagram account was linked to the selected Facebook page.")
        }

        debugGraphLog("instagram business account", message: "id=\(instagramBusinessAccountID)")

        let mediaItems = try await fetchInstagramMedia(
            instagramUserID: instagramBusinessAccountID,
            accessToken: accessToken
        )

        debugGraphLog("media fetched", message: "count=\(mediaItems.count)")

        var parsedMediaItems: [InstagramGraphSyncPreview] = []
        var mediaItemsWithInsights = 0

        for mediaItem in mediaItems {
            let insights = try await fetchMediaInsights(
                mediaID: mediaItem.id,
                mediaType: mediaItem.mediaType,
                mediaProductType: mediaItem.mediaProductType,
                accessToken: accessToken
            )
            parsedMediaItems.append(
                InstagramGraphSyncPreview(
                    instagramAccountID: instagramBusinessAccountID,
                    mediaID: mediaItem.id,
                    caption: mediaItem.caption,
                    mediaType: mediaItem.mediaType,
                    mediaProductType: mediaItem.mediaProductType,
                    mediaURL: mediaItem.mediaURL,
                    thumbnailURL: mediaItem.thumbnailURL,
                    permalink: mediaItem.permalink,
                    timestamp: mediaItem.timestamp,
                    likes: mediaItem.likeCount ?? insights.metricValue(named: "likes"),
                    comments: mediaItem.commentsCount ?? insights.metricValue(named: "comments"),
                    reach: insights.metricValue(named: "reach"),
                    saves: insights.metricValue(named: "saved"),
                    shares: insights.metricValue(named: "shares"),
                    views: insights.metricValue(named: "views") ?? insights.metricValue(named: "video_views"),
                    totalInteractions: insights.metricValue(named: "total_interactions")
                )
            )
            mediaItemsWithInsights += 1
            debugGraphLog("insights response", message: "mediaId=\(mediaItem.id) • metricCount=\(insights.count)")
        }

        latestInstagramGraphSyncPreview = parsedMediaItems
        debugGraphLog("media parsed", message: "count=\(parsedMediaItems.count) • insightsCount=\(mediaItemsWithInsights)")
        debugGraphLog(
            "media mapping fields",
            message: "available=externalID,title/platform/date,caption,mediaType,mediaProductType,mediaURL,thumbnailURL,permalink,likes,comments,reach,saves,shares,views,totalInteractions"
        )
        debugGraphLog("media unmapped fields", message: "unmapped=permalink,totalInteractions")

        let payloads = socialMetricImportPayloads(from: parsedMediaItems)
        debugGraphLog("media import preview", message: "previewCount=\(parsedMediaItems.count) • payloadCount=\(payloads.count)")

        if !payloads.isEmpty {
            let importResult = store.importSocialMetrics(projectID: project.id, payloads: payloads)
            debugGraphLog(
                "media import result",
                message: "imported=\(importResult.imported.count) • duplicates=\(importResult.duplicateCount) • success=true"
            )
            return InstagramGraphSyncOutcome(
                instagramAccountID: instagramBusinessAccountID,
                importedCount: importResult.imported.count,
                duplicateCount: importResult.duplicateCount
            )
        } else {
            debugGraphLog("media import result", message: "imported=0 • duplicates=0 • success=false")
            return InstagramGraphSyncOutcome(
                instagramAccountID: instagramBusinessAccountID,
                importedCount: 0,
                duplicateCount: 0
            )
        }
    }

    private func socialMetricImportPayloads(from previews: [InstagramGraphSyncPreview]) -> [SocialMetricImportPayload] {
        let formatter = ISO8601DateFormatter()
        var normalizedCount = 0
        var fallbackCount = 0

        let payloads = previews.compactMap { preview in
            let normalizedTitle = normalizedInstagramTitle(for: preview)
            if preview.caption?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                normalizedCount += 1
            } else {
                fallbackCount += 1
            }
            let date = preview.timestamp.flatMap { formatter.date(from: $0) } ?? .now
            let mappedViews = preview.views ?? preview.reach ?? 0
            let externalID = "ig:\(preview.mediaID)"
            let defaultClassification: SocialMetricClassification? =
                project.name.localizedCaseInsensitiveCompare("Raskyjack") == .orderedSame ? .music : nil

            return SocialMetricImportPayload(
                postID: nil,
                externalID: externalID,
                title: normalizedTitle,
                platform: "Instagram",
                date: date,
                views: mappedViews,
                likes: preview.likes ?? 0,
                comments: preview.comments ?? 0,
                saves: preview.saves ?? 0,
                shares: preview.shares ?? 0,
                mediaType: preview.mediaType,
                mediaProductType: preview.mediaProductType,
                mediaURL: preview.mediaURL,
                thumbnailURL: preview.thumbnailURL ?? preview.mediaURL,
                classification: defaultClassification
            )
        }

        debugGraphLog("title normalization applied", message: "normalized=\(normalizedCount) • fallback=\(fallbackCount)")
        return payloads
    }

    private func tikTokMetricImportPayloads(from videos: [TikTokVideoItem]) -> [SocialMetricImportPayload] {
        videos.map { video in
            let date = Date(timeIntervalSince1970: TimeInterval(video.createTime))
            return SocialMetricImportPayload(
                postID: nil,
                externalID: "tt:\(video.id)",
                title: normalizedTikTokTitle(for: video),
                platform: "TikTok",
                date: date,
                views: video.viewCount ?? 0,
                likes: video.likeCount ?? 0,
                comments: video.commentCount ?? 0,
                saves: 0,
                shares: video.shareCount ?? 0,
                mediaType: "VIDEO",
                mediaProductType: nil,
                mediaURL: nil,
                thumbnailURL: video.coverImageURL,
                classification: nil
            )
        }
    }

    private func normalizedInstagramTitle(for preview: InstagramGraphSyncPreview) -> String {
        if let caption = preview.caption {
            let firstLine = caption
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty })

            if let firstLine, !firstLine.isEmpty {
                return String(firstLine.prefix(48))
            }
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        let parsedDate = preview.timestamp.flatMap { ISO8601DateFormatter().date(from: $0) } ?? .now
        let typeLabel = preview.mediaProductType ?? preview.mediaType ?? "Post"
        return "Instagram \(typeLabel.capitalized) – \(formatter.string(from: parsedDate))"
    }

    private func normalizedTikTokTitle(for video: TikTokVideoItem) -> String {
        let candidate = [video.title, video.videoDescription]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })

        if let candidate {
            return candidate.count > 48 ? String(candidate.prefix(45)) + "..." : candidate
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return "TikTok Video – \(formatter.string(from: Date(timeIntervalSince1970: TimeInterval(video.createTime))))"
    }

    private func preferredTikTokDisplayName(from profile: TikTokUserInfo?) -> String? {
        if let displayName = profile?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !displayName.isEmpty {
            return displayName
        }
        if let username = profile?.username?.trimmingCharacters(in: .whitespacesAndNewlines), !username.isEmpty {
            return username.hasPrefix("@") ? username : "@\(username)"
        }
        return nil
    }

    private func preferredTikTokHandle(from profile: TikTokUserInfo?, fallback: String?) -> String? {
        if let username = profile?.username?.trimmingCharacters(in: .whitespacesAndNewlines), !username.isEmpty {
            return username.hasPrefix("@") ? username : "@\(username)"
        }
        if let fallback = fallback?.trimmingCharacters(in: .whitespacesAndNewlines), !fallback.isEmpty {
            return fallback
        }
        return profile?.openID
    }

    private func connectedAccount(for provider: SocialAccountProvider) -> SocialConnectedAccount? {
        connectedAccounts.first(where: { $0.provider == provider })
    }

    private func accountForSlot(_ slot: SocialCardSlot) -> SocialConnectedAccount? {
        switch slot {
        case .instagram:
            return connectedAccount(for: .instagram)
        case .tiktok:
            return connectedAccount(for: .tiktok)
        case .youtube:
            return nil
        }
    }

    private func connectedAccountSubtitle(for account: SocialConnectedAccount) -> String {
        if account.provider == .tiktok {
            if !account.displayName.isEmpty, account.handle == "@tiktok" || account.handle == "tiktok-user" || account.handle == account.displayName {
                return account.displayName
            }
            if !account.displayName.isEmpty, account.handle.contains("-") || account.handle.count > 24 {
                return account.displayName
            }
        }

        return account.displayName.isEmpty ? account.handle : "\(account.displayName) • \(account.handle)"
    }

    private func connectedAccountSymbol(for provider: SocialAccountProvider) -> String {
        switch provider {
        case .instagram:
            return "camera"
        case .tiktok:
            return "music.note"
        }
    }

    private func fetchFacebookPages(accessToken: String) async throws -> [FacebookPage] {
        var components = URLComponents(string: "https://graph.facebook.com/v19.0/me/accounts")
        components?.queryItems = [
            URLQueryItem(name: "access_token", value: accessToken)
        ]

        guard let url = components?.url else {
            throw InstagramOAuthError.invalidConfiguration
        }

        debugGraphLog("GET /me/accounts request", message: "access_token=\(maskedToken(accessToken))")

        let data = try await performGraphRequest(url: url, step: "GET /me/accounts")
        let decoded = try JSONDecoder().decode(FacebookPagesResponse.self, from: data)
        return decoded.data
    }

    private func fetchInstagramBusinessAccountID(pageID: String, pageAccessToken: String) async throws -> String? {
        var components = URLComponents(string: "https://graph.facebook.com/v19.0/\(pageID)")
        components?.queryItems = [
            URLQueryItem(name: "fields", value: "instagram_business_account,connected_instagram_account"),
            URLQueryItem(name: "access_token", value: pageAccessToken)
        ]

        guard let url = components?.url else {
            throw InstagramOAuthError.invalidConfiguration
        }

        debugGraphLog("page lookup token", message: "type=page • access_token=\(maskedToken(pageAccessToken))")
        debugGraphLog("page lookup request", message: url.absoluteString)

        let data = try await performGraphRequest(
            url: url,
            step: "GET /\(pageID)?fields=instagram_business_account,connected_instagram_account"
        )
        let decoded = try JSONDecoder().decode(FacebookInstagramBusinessAccountResponse.self, from: data)

        if let instagramBusinessAccountID = decoded.instagramBusinessAccount?.id {
            debugGraphLog("page lookup selected field", message: "field=instagram_business_account • id=\(instagramBusinessAccountID)")
            return instagramBusinessAccountID
        }

        if let connectedInstagramAccountID = decoded.connectedInstagramAccount?.id {
            debugGraphLog("page lookup selected field", message: "field=connected_instagram_account • id=\(connectedInstagramAccountID)")
            return connectedInstagramAccountID
        }

        debugGraphLog("page lookup selected field", message: "No usable Instagram account field found")
        return nil
    }

    private func fetchInstagramMedia(instagramUserID: String, accessToken: String) async throws -> [InstagramGraphMediaItem] {
        var components = URLComponents(string: "https://graph.facebook.com/v19.0/\(instagramUserID)/media")
        components?.queryItems = [
            URLQueryItem(name: "fields", value: "id,caption,media_type,media_product_type,media_url,thumbnail_url,permalink,timestamp,like_count,comments_count"),
            URLQueryItem(name: "access_token", value: accessToken)
        ]

        guard let url = components?.url else {
            throw InstagramOAuthError.invalidConfiguration
        }

        let data = try await performGraphRequest(url: url, step: "GET /\(instagramUserID)/media")
        let decoded = try JSONDecoder().decode(InstagramGraphMediaResponse.self, from: data)
        return decoded.data
    }

    private func fetchMediaInsights(mediaID: String, mediaType: String?, mediaProductType: String?, accessToken: String) async throws -> [InstagramGraphInsightMetric] {
        let metrics: String
        switch mediaProductType?.uppercased() {
        case "REELS":
            metrics = "reach,total_interactions,likes,comments,shares,saved,views"
        default:
            switch mediaType?.uppercased() {
            case "VIDEO":
                metrics = "impressions,reach,saved,video_views"
            case "IMAGE":
                metrics = "reach,saved,likes,comments"
            case "CAROUSEL_ALBUM":
                metrics = "reach,saved,likes,comments"
            default:
                metrics = "reach,total_interactions"
            }
        }
        var components = URLComponents(string: "https://graph.facebook.com/v19.0/\(mediaID)/insights")
        components?.queryItems = [
            URLQueryItem(name: "metric", value: metrics),
            URLQueryItem(name: "access_token", value: accessToken)
        ]

        guard let url = components?.url else {
            throw InstagramOAuthError.invalidConfiguration
        }

        debugGraphLog("insights request", message: "mediaId=\(mediaID) • mediaType=\(mediaType ?? "unknown") • mediaProductType=\(mediaProductType ?? "unknown") • metrics=\(metrics)")

        let data = try await performGraphRequest(url: url, step: "GET /\(mediaID)/insights")
        let decoded = try JSONDecoder().decode(InstagramGraphInsightsResponse.self, from: data)
        return decoded.data
    }

    private func performGraphRequest(url: URL, step: String) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstagramOAuthError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let message = oauthErrorMessage(from: data) ?? "\(step) failed."
            if step == "GET /me/accounts" {
                debugGraphLog("GET /me/accounts", message: "HTTP \(httpResponse.statusCode) • message=\(message)")
            } else if step.contains("?fields=instagram_business_account,connected_instagram_account") {
                debugGraphLog("page lookup", message: "HTTP \(httpResponse.statusCode) • message=\(message)")
            } else if step.contains("/media") {
                debugGraphLog("media fetch", message: "HTTP \(httpResponse.statusCode) • message=\(message)")
            } else if step.contains("/insights") {
                debugGraphLog("insights failed", message: "message=\(message)")
            } else {
                debugGraphLog(step, message: "HTTP \(httpResponse.statusCode) • message=\(message)")
            }
            throw InstagramOAuthError.exchangeFailed(message: message)
        }

        if step == "GET /me/accounts" {
            let count = (try? JSONDecoder().decode(FacebookPagesResponse.self, from: data).data.count) ?? 0
            debugGraphLog("GET /me/accounts", message: "HTTP \(httpResponse.statusCode) • pageCount=\(count)")
        } else if step.contains("?fields=instagram_business_account,connected_instagram_account") {
            debugGraphLog("page lookup", message: "HTTP \(httpResponse.statusCode)")
        } else if step.contains("/media") {
            let count = (try? JSONDecoder().decode(InstagramGraphMediaResponse.self, from: data).data.count) ?? 0
            debugGraphLog("media fetch", message: "HTTP \(httpResponse.statusCode) • count=\(count)")
        } else if step.contains("/insights") {
            debugGraphLog("insights HTTP status", message: "HTTP \(httpResponse.statusCode)")
        } else {
            debugGraphLog(step, message: "HTTP \(httpResponse.statusCode)")
        }

        return data
    }

    private func debugGraphLog(_ step: String, message: String? = nil, payload: Any? = nil) {
        guard Self.isGraphDebugLoggingEnabled else { return }
        var parts = ["[MotionDesk Graph]", step]
        if let message, !message.isEmpty {
            parts.append("• \(message)")
        }
        print(parts.joined(separator: " "))

        guard Self.isGraphVerboseLoggingEnabled, let payload else { return }

        if let string = payload as? String {
            print("[MotionDesk Graph] payload:", string)
            return
        }

        if JSONSerialization.isValidJSONObject(payload),
           let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]),
           let string = String(data: data, encoding: .utf8) {
            print("[MotionDesk Graph] payload:", string)
            return
        }

        print("[MotionDesk Graph] payload:", String(describing: payload))
    }

    private func socialAuthLog(_ step: String, detail: String? = nil) {
        var parts = ["[MotionDesk Auth]", step]
        if let detail, !detail.isEmpty {
            parts.append("• \(detail)")
        }
        print(parts.joined(separator: " "))
    }

    private func oauthErrorMessage(from data: Data) -> String? {
        if
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let message = object["error_message"] as? String
                ?? object["error"] as? String
                ?? (object["error"] as? [String: Any])?["message"] as? String
        {
            return message
        }

        let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return message.isEmpty ? nil : message
    }

    private func rawResponseBody(from data: Data) -> String {
        let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return message.isEmpty ? "<empty>" : message
    }

    private func maskedToken(_ token: String) -> String {
        guard token.count > 10 else { return "<short-token>" }
        return "\(token.prefix(6))...\(token.suffix(4))"
    }

    private func maskedSecret(_ secret: String) -> String {
        guard secret.count > 8 else { return "<short-secret>" }
        return "\(secret.prefix(4))...\(secret.suffix(4))"
    }

    private func maskedCode(_ code: String) -> String {
        guard code.count > 10 else { return "<short-code>" }
        return "\(code.prefix(6))...\(code.suffix(4))"
    }

    private func makePKCEVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return Data(bytes)
                .base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }

        let fallback = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<64).compactMap { _ in fallback.randomElement() })
    }

    private func makePKCEChallenge(from verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return Data(hash)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func makeTikTokPKCEVerifier() -> String {
        let allowed = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return String((0..<64).compactMap { _ in allowed.randomElement() })
    }

    private func makeTikTokPKCEChallenge(from verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    private func beginImportMetrics() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .json]

        guard panel.runModal() == .OK, let url = panel.url else { return }

        if let preview = makeMetricImportPreview(from: url) {
            metricImportPreview = preview
        }
    }

    private func confirmMetricImport(_ preview: SocialMetricImportPreview) {
        let result = store.importSocialMetrics(
            projectID: project.id,
            payloads: preview.validCandidates.map(\.payload)
        )

        metricImportPreview = nil

        if let firstImported = result.imported.first {
            selectedEntryID = entryKey(for: firstImported)
        }

        syncSelection(forceReload: true)
    }

    private func makeMetricImportPreview(from url: URL) -> SocialMetricImportPreview? {
        let rawRows: [SocialMetricImportRawRow]

        do {
            rawRows = try parseMetricImportRows(from: url)
        } catch {
            return SocialMetricImportPreview(
                fileName: url.lastPathComponent,
                validCandidates: [],
                invalidRows: [
                    SocialMetricImportIssue(
                        rowLabel: "File",
                        reason: "Unable to read or parse this file."
                    )
                ],
                duplicateRows: []
            )
        }

        var validCandidates: [SocialMetricImportCandidate] = []
        var invalidRows: [SocialMetricImportIssue] = []
        var duplicateRows: [SocialMetricImportIssue] = []
        var seenKeys = Set(existingImportDuplicateKeys())

        for rawRow in rawRows {
            switch buildImportCandidate(from: rawRow) {
            case let .success(candidate):
                if let duplicateKey = importDuplicateKey(for: candidate.payload) {
                    if seenKeys.contains(duplicateKey) {
                        duplicateRows.append(
                            SocialMetricImportIssue(
                                rowLabel: rawRow.rowLabel,
                                reason: "Duplicate metric for the same post/external ID, platform, and date."
                            )
                        )
                        continue
                    }
                    seenKeys.insert(duplicateKey)
                }
                validCandidates.append(candidate)
            case let .failure(reason):
                invalidRows.append(
                    SocialMetricImportIssue(
                        rowLabel: rawRow.rowLabel,
                        reason: reason
                    )
                )
            }
        }

        return SocialMetricImportPreview(
            fileName: url.lastPathComponent,
            validCandidates: validCandidates,
            invalidRows: invalidRows,
            duplicateRows: duplicateRows
        )
    }

    private func parseMetricImportRows(from url: URL) throws -> [SocialMetricImportRawRow] {
        let data = try Data(contentsOf: url)
        let lowercasedExtension = url.pathExtension.lowercased()

        if lowercasedExtension == "json" {
            return try parseJSONMetricImportRows(from: data)
        }

        let text = String(decoding: data, as: UTF8.self)
        return parseCSVMetricImportRows(from: text)
    }

    private func parseJSONMetricImportRows(from data: Data) throws -> [SocialMetricImportRawRow] {
        let object = try JSONSerialization.jsonObject(with: data)

        let rows: [Any]
        if let array = object as? [Any] {
            rows = array
        } else if
            let dictionary = object as? [String: Any],
            let metrics = dictionary["metrics"] as? [Any]
        {
            rows = metrics
        } else {
            rows = []
        }

        return rows.enumerated().compactMap { index, element in
            guard let dictionary = element as? [String: Any] else { return nil }
            let values = dictionary.reduce(into: [String: String]()) { partial, entry in
                partial[normalizedImportHeader(entry.key)] = stringifyImportValue(entry.value)
            }
            return SocialMetricImportRawRow(index: index + 2, values: values)
        }
    }

    private func parseCSVMetricImportRows(from text: String) -> [SocialMetricImportRawRow] {
        let rows = parseCSVRows(text)
        guard let headerRow = rows.first else { return [] }
        let headers = headerRow.map(normalizedImportHeader)

        return rows.dropFirst().enumerated().compactMap { index, row in
            guard row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                return nil
            }

            let values = Dictionary(uniqueKeysWithValues: zip(headers, row).map { ($0.0, $0.1) })
            return SocialMetricImportRawRow(index: index + 2, values: values)
        }
    }

    private func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let characters = Array(text)
        var index = 0

        while index < characters.count {
            let character = characters[index]

            if character == "\"" {
                if inQuotes, index + 1 < characters.count, characters[index + 1] == "\"" {
                    field.append("\"")
                    index += 1
                } else {
                    inQuotes.toggle()
                }
            } else if character == "," && !inQuotes {
                row.append(field)
                field = ""
            } else if (character == "\n" || character == "\r") && !inQuotes {
                if character == "\r", index + 1 < characters.count, characters[index + 1] == "\n" {
                    index += 1
                }
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(character)
            }

            index += 1
        }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }

        return rows
    }

    private func buildImportCandidate(from rawRow: SocialMetricImportRawRow) -> SocialMetricImportBuildResult {
        let values = rawRow.values
        let platform = canonicalPlatform(values["platform"] ?? "")
        guard !platform.isEmpty else {
            return .failure("Missing required platform.")
        }

        guard let date = parseImportedDate(values["date"]) else {
            return .failure("Missing or invalid date.")
        }

        guard let stats = parseMetricValues(values) else {
            return .failure("At least one metric value is required.")
        }

        let rawTitle = trimmedImportValue(values["title"])
        let rawExternalID = trimmedImportValue(values["externalid"] ?? values["externalid"])
        let importedPostID = parseImportedPostID(values["postid"])
        let matchedPost = resolveImportedPost(
            postID: importedPostID,
            title: rawTitle,
            platform: platform
        )

        let payload = SocialMetricImportPayload(
            postID: matchedPost?.id,
            externalID: matchedPost == nil ? (rawExternalID ?? "") : "",
            title: matchedPost == nil ? (rawTitle ?? "") : "",
            platform: platform,
            date: date,
            views: stats.views,
            likes: stats.likes,
            comments: stats.comments,
            saves: stats.saves,
            shares: stats.shares
        )

        let title = metricImportDisplayTitle(for: payload, matchedPost: matchedPost)
        let subtitle = matchedPost.map { _ in "\(platform) • Linked to Planner" } ?? "\(platform) • External"

        return .success(
            SocialMetricImportCandidate(
                payload: payload,
                rowLabel: rawRow.rowLabel,
                title: title,
                subtitle: subtitle
            )
        )
    }

    private func parseMetricValues(_ values: [String: String]) -> SocialMetricStats? {
        guard
            let views = parseMetricInteger(values["views"]),
            let likes = parseMetricInteger(values["likes"]),
            let comments = parseMetricInteger(values["comments"]),
            let saves = parseMetricInteger(values["saves"]),
            let shares = parseMetricInteger(values["shares"])
        else {
            return nil
        }

        let stats = SocialMetricStats(
            views: views,
            likes: likes,
            comments: comments,
            saves: saves,
            shares: shares
        )

        return stats.total > 0 ? stats : nil
    }

    private func parseMetricInteger(_ value: String?) -> Int? {
        guard let trimmed = trimmedImportValue(value) else { return 0 }
        return Int(trimmed.replacingOccurrences(of: ",", with: ""))
    }

    private func parseImportedDate(_ value: String?) -> Date? {
        guard let trimmed = trimmedImportValue(value) else { return nil }

        if let interval = TimeInterval(trimmed) {
            return Date(timeIntervalSince1970: interval)
        }

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFormatter.date(from: trimmed) {
            return date
        }

        let fallbackISOFormatter = ISO8601DateFormatter()
        if let date = fallbackISOFormatter.date(from: trimmed) {
            return date
        }

        let formatters = [
            "yyyy-MM-dd",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy/MM/dd",
            "yyyy/MM/dd HH:mm:ss",
            "yyyy/MM/dd HH:mm",
            "dd/MM/yyyy",
            "dd/MM/yyyy HH:mm",
            "dd/MM/yyyy h:mm a",
            "MM/dd/yyyy",
            "MM/dd/yyyy HH:mm",
            "MM/dd/yyyy h:mm a"
        ]

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone.current

        for format in formatters {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }

        return nil
    }

    private func parseImportedPostID(_ value: String?) -> UUID? {
        guard let trimmed = trimmedImportValue(value), let id = UUID(uuidString: trimmed) else {
            return nil
        }
        return id
    }

    private func resolveImportedPost(postID: UUID?, title: String?, platform: String) -> Post? {
        if let post = eligiblePostsByID[postID ?? UUID()] {
            return post
        }

        guard let title, !title.isEmpty else { return nil }

        let normalizedTitle = normalizedImportMatchValue(title)
        let matches = availableLinkedPosts.filter { post in
            guard post.platform.localizedCaseInsensitiveCompare(platform) == .orderedSame else {
                return false
            }

            let postCandidates = [
                postDisplayTitle(for: post),
                store.asset(withID: post.assetID)?.title ?? "",
                post.caption
            ]

            return postCandidates.contains { candidate in
                normalizedImportMatchValue(candidate) == normalizedTitle
            }
        }

        return matches.count == 1 ? matches.first : nil
    }

    private func existingImportDuplicateKeys() -> [String] {
        store.socialMetrics(for: project.id).compactMap { metric in
            importDuplicateKey(
                postID: metric.postID,
                externalID: metric.externalID,
                platform: metric.platform,
                date: metric.date
            )
        }
    }

    private func importDuplicateKey(for payload: SocialMetricImportPayload) -> String? {
        let externalID = normalizedImportedExternalID(
            payload.externalID,
            title: payload.title,
            postID: payload.postID
        )
        return importDuplicateKey(
            postID: payload.postID,
            externalID: externalID,
            platform: payload.platform,
            date: payload.date
        )
    }

    private func importDuplicateKey(postID: UUID?, externalID: String?, platform: String, date: Date) -> String? {
        let identifier: String
        if let postID {
            identifier = "post:\(postID.uuidString.lowercased())"
        } else if let externalID, !externalID.isEmpty {
            identifier = "external:\(externalID.lowercased())"
        } else {
            return nil
        }

        return [
            identifier,
            platform.lowercased(),
            String(Int(date.timeIntervalSince1970))
        ].joined(separator: "|")
    }

    private func normalizedImportedExternalID(_ rawValue: String, title: String, postID: UUID?) -> String? {
        guard postID == nil else { return nil }

        if let existing = trimmedImportValue(rawValue)?.lowercased() {
            let prefix = project.id.uuidString.lowercased() + ":"
            return existing.hasPrefix(prefix) ? existing : prefix + existing
        }

        return nil
    }

    private func metricImportDisplayTitle(for payload: SocialMetricImportPayload, matchedPost: Post?) -> String {
        if let matchedPost {
            return postDisplayTitle(for: matchedPost)
        }

        if let title = trimmedImportValue(payload.title) {
            return title
        }

        return "\(payload.platform) Post"
    }

    private func canonicalPlatform(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "tiktok":
            return "TikTok"
        case "instagram":
            return "Instagram"
        case "youtube":
            return "YouTube"
        default:
            return trimmed
        }
    }

    private func normalizedImportHeader(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "", options: .regularExpression)
    }

    private func stringifyImportValue(_ value: Any) -> String {
        switch value {
        case let string as String:
            return string
        case let number as NSNumber:
            return number.stringValue
        default:
            return "\(value)"
        }
    }

    private func trimmedImportValue(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private func normalizedImportMatchValue(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private func analyticsActionButton(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    )
            )
    }

    private func analyticsTextActionButton(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    )
            )
    }

    private func scheduleLabel(for entry: SocialAnalyticsEntry) -> String {
        if let post = entry.post {
            let date = post.postedAt ?? post.scheduledAt ?? entry.latestMetric.date
            return formattedDate(date)
        }
        return formattedDate(entry.latestMetric.date)
    }

    private func formattedDate(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            return "Today • \(formatter.string(from: date))"
        }

        if Calendar.current.isDateInTomorrow(date) {
            return "Tomorrow"
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func formatted(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }

    private func chartData(from metrics: [SocialPostMetric]) -> [AnalyticsChartPoint] {
        guard !metrics.isEmpty else { return [] }

        let calendar = Calendar.current

        if let dayCount = timeRangeFilter.dayCount {
            let today = calendar.startOfDay(for: .now)
            return (0..<dayCount).compactMap { offset in
                guard let date = calendar.date(byAdding: .day, value: -(dayCount - 1 - offset), to: today) else {
                    return nil
                }

                let views = metrics.reduce(into: 0) { partial, metric in
                    if calendar.isDate(metric.date, inSameDayAs: date) {
                        partial += metric.views
                    }
                }

                return AnalyticsChartPoint(date: date, views: views)
            }
        }

        let sortedMetrics = metrics.sorted { $0.date < $1.date }
        guard
            let firstDate = sortedMetrics.first?.date,
            let lastDate = sortedMetrics.last?.date
        else {
            return []
        }

        let startMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: firstDate)) ?? firstDate
        let endMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: lastDate)) ?? lastDate

        var buckets: [AnalyticsChartPoint] = []
        var cursor = startMonth

        while cursor <= endMonth {
            let views = metrics.reduce(into: 0) { partial, metric in
                if calendar.isDate(metric.date, equalTo: cursor, toGranularity: .month) {
                    partial += metric.views
                }
            }

            buckets.append(AnalyticsChartPoint(date: cursor, views: views))

            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = nextMonth
        }

        return buckets
    }
}

private struct SocialAnalyticsEntry: Identifiable {
    let id: String
    let post: Post?
    let externalID: String?
    let platform: String
    let title: String
    let subtitle: String?
    let asset: Asset?
    let previewURL: String?
    let mediaType: String?
    let mediaProductType: String?
    let classification: SocialMetricClassification?
    let latestMetric: SocialPostMetric
    let history: [SocialPostMetric]
}

private struct AnalyticsChartPoint: Identifiable {
    let date: Date
    let views: Int

    var id: Date { date }
}

private struct AnalyticsHeaderHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct SocialSummaryCard: View {
    let title: String
    let value: String
    var lineLimit: Int = 2
    var valueColor: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.62))

            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(valueColor)
                .lineLimit(lineLimit)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(16)
        .background(PanelBackground())
    }
}

private struct SocialEmptyState: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)

            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.58))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
        )
    }
}

private struct SocialInsightTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.54))

            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
        }
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.03))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
        )
    }
}

private struct SocialViewsChart: View {
    let data: [AnalyticsChartPoint]
    let timeRangeFilter: AnalyticsView.TimeRangeFilter

    var body: some View {
        Chart(data) { point in
            AreaMark(
                x: .value("Date", point.date),
                y: .value("Views", point.views)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(
                LinearGradient(
                    colors: [MotionDeskTheme.accent.opacity(0.20), MotionDeskTheme.accent.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            LineMark(
                x: .value("Date", point.date),
                y: .value("Views", point.views)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(MotionDeskTheme.accent)
            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))

            if point.views > 0 {
                PointMark(
                    x: .value("Date", point.date),
                    y: .value("Views", point.views)
                )
                .foregroundStyle(MotionDeskTheme.accent.opacity(0.92))
                .symbolSize(24)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .chartLegend(.hidden)
        .chartXAxis {
            if xAxisValues.isEmpty {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Color.white.opacity(0.02))
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(xAxisLabel(for: date))
                                .foregroundStyle(Color.white.opacity(0.44))
                        }
                    }
                }
            } else {
                AxisMarks(values: xAxisValues) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Color.white.opacity(0.02))
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(xAxisLabel(for: date))
                                .foregroundStyle(Color.white.opacity(0.44))
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Color.white.opacity(0.06))
                AxisValueLabel {
                    if let intValue = value.as(Int.self) {
                        Text(abbreviated(intValue))
                            .foregroundStyle(Color.white.opacity(0.44))
                    }
                }
            }
        }
        .chartPlotStyle { plotArea in
            plotArea.background(Color.clear)
        }
    }

    private var xAxisValues: [Date] {
        switch timeRangeFilter {
        case .sevenDays, .thirtyDays:
            return []
        case .allTime:
            return data.map(\.date)
        }
    }

    private func xAxisLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        switch timeRangeFilter {
        case .sevenDays, .thirtyDays:
            formatter.dateFormat = "d MMM"
        case .allTime:
            let currentYear = Calendar.current.component(.year, from: .now)
            let labelYear = Calendar.current.component(.year, from: date)
            formatter.dateFormat = labelYear < currentYear ? "MMM yy" : "MMM"
        }
        return formatter.string(from: date)
    }

    private func abbreviated(_ value: Int) -> String {
        switch value {
        case 1_000_000...:
            return String(format: "%.1fM", Double(value) / 1_000_000).replacingOccurrences(of: ".0", with: "")
        case 1_000...:
            return String(format: "%.1fK", Double(value) / 1_000).replacingOccurrences(of: ".0", with: "")
        default:
            return "\(value)"
        }
    }
}

private struct SocialMiniTrend: View {
    let data: [AnalyticsChartPoint]

    var body: some View {
        Chart(data) { point in
            LineMark(
                x: .value("Date", point.date),
                y: .value("Views", point.views)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(MotionDeskTheme.accent)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartPlotStyle { plotArea in
            plotArea.background(Color.clear)
        }
    }
}

private struct AnalyticsAssetPreview: View {
    let asset: Asset?
    var remotePreviewURL: String? = nil
    var remoteMediaType: String? = nil
    var remoteMediaProductType: String? = nil
    var cornerRadius: CGFloat = 14

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(backgroundGradient)

                if let asset {
                    previewContent(for: asset, size: geometry.size)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else if let remoteURL = remotePreviewURL.flatMap(URL.init(string:)) {
                    remotePreviewContent(for: remoteURL, size: geometry.size)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    fallbackIcon(asset == nil ? "square.stack.3d.up" : "sparkles.rectangle.stack")
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var backgroundGradient: LinearGradient {
        if let asset {
            switch asset.type {
            case .video:
                return LinearGradient(
                    colors: [Color(red: 0.06, green: 0.24, blue: 0.35), Color(red: 0.04, green: 0.10, blue: 0.16)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .image:
                return LinearGradient(
                    colors: [Color(red: 0.18, green: 0.30, blue: 0.44), Color(red: 0.07, green: 0.13, blue: 0.20)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .audio:
                return LinearGradient(
                    colors: [Color(red: 0.08, green: 0.18, blue: 0.16), Color(red: 0.05, green: 0.09, blue: 0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }

        return LinearGradient(
            colors: [Color.white.opacity(0.08), Color.white.opacity(0.04)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @ViewBuilder
    private func previewContent(for asset: Asset, size: CGSize) -> some View {
        let url = URL(fileURLWithPath: asset.localFilePath)

        switch asset.type {
        case .image:
            if let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
            } else {
                fallbackIcon("photo")
            }
        case .video:
            AnalyticsVideoThumbnail(url: url)
        case .audio:
            VStack(spacing: size.height < 72 ? 6 : 10) {
                Image(systemName: "waveform")
                    .font(.system(size: size.height < 72 ? 16 : 24, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))

                HStack(spacing: size.width < 72 ? 2 : 4) {
                    ForEach(0..<waveformBarCount(for: size.width), id: \.self) { index in
                        Capsule()
                            .fill(Color.white.opacity(0.34))
                            .frame(
                                width: size.width < 72 ? 3 : 4,
                                height: waveformBarHeight(index: index, size: size)
                            )
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .padding(size.width < 72 ? 6 : 10)
        }
    }

    private func waveformBarCount(for width: CGFloat) -> Int {
        width < 72 ? 8 : 12
    }

    private func waveformBarHeight(index: Int, size: CGSize) -> CGFloat {
        let base = size.height < 72 ? 8.0 : 10.0
        let step = size.height < 72 ? 4.0 : 6.0
        return CGFloat(base + Double(index % 5) * step)
    }

    private func fallbackIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.white.opacity(0.82))
    }

    @ViewBuilder
    private func remotePreviewContent(for url: URL, size: CGSize) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case let .success(image):
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
            case .failure:
                fallbackIcon(remoteFallbackIconName)
                    .frame(width: size.width, height: size.height)
            case .empty:
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(Color.white.opacity(0.7))
                    .frame(width: size.width, height: size.height)
            @unknown default:
                fallbackIcon(remoteFallbackIconName)
                    .frame(width: size.width, height: size.height)
            }
        }
    }

    private var remoteFallbackIconName: String {
        if remoteMediaProductType?.uppercased() == "REELS" || remoteMediaType?.uppercased() == "VIDEO" {
            return "play.rectangle.fill"
        }
        if remoteMediaType?.uppercased() == "IMAGE" || remoteMediaType?.uppercased() == "CAROUSEL_ALBUM" {
            return "photo"
        }
        return "square.stack.3d.up"
    }
}

private struct AnalyticsVideoThumbnail: View {
    let url: URL

    @State private var thumbnail: NSImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                LinearGradient(
                    colors: [Color.white.opacity(0.05), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Image(systemName: "play.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(10)
                .background(Circle().fill(Color.black.opacity(0.34)))
                .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task(id: url) {
            thumbnail = generateThumbnail(for: url)
        }
    }

    private func generateThumbnail(for url: URL) -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 360)

        do {
            let cgImage = try generator.copyCGImage(at: .zero, actualTime: nil)
            return NSImage(cgImage: cgImage, size: .zero)
        } catch {
            return nil
        }
    }
}

private struct SocialMetricEditorSheet: View {
    @Binding var values: SocialMetricEditorValues
    @State private var attachToPlannerPost: Bool

    let availablePosts: [Post]
    let onSave: () -> Void
    let onCancel: () -> Void
    let projectName: String
    let title: String

    init(
        values: Binding<SocialMetricEditorValues>,
        availablePosts: [Post],
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        projectName: String,
        title: String
    ) {
        _values = values
        _attachToPlannerPost = State(initialValue: values.wrappedValue.postID != nil)
        self.availablePosts = availablePosts
        self.onSave = onSave
        self.onCancel = onCancel
        self.projectName = projectName
        self.title = title
    }

    private var linkedPostSelection: Binding<UUID> {
        Binding(
            get: { values.postID ?? availablePosts.first?.id ?? UUID() },
            set: { newValue in
                values.postID = newValue
                if let post = availablePosts.first(where: { $0.id == newValue }) {
                    values.platform = post.platform
                }
            }
        )
    }

    private var canSave: Bool {
        !attachToPlannerPost || values.postID != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)

                    Toggle("Attach to Planner Post", isOn: $attachToPlannerPost)
                        .toggleStyle(.switch)
                        .onChange(of: attachToPlannerPost) { _, isLinked in
                            if isLinked {
                                values.postID = values.postID ?? availablePosts.first?.id
                                if let post = values.postID.flatMap({ id in availablePosts.first(where: { $0.id == id }) }) {
                                    values.platform = post.platform
                                }
                            } else {
                                values.postID = nil
                            }
                        }

                    if attachToPlannerPost {
                        if availablePosts.isEmpty {
                            Text("No Planner posts are available for this project yet. Turn this off to save an external metric.")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.white.opacity(0.56))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.white.opacity(0.04))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(Color.white.opacity(0.05), lineWidth: 1)
                                        )
                                )
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                fieldLabel("Linked Post")

                                Picker("", selection: linkedPostSelection) {
                                    ForEach(availablePosts) { post in
                                        Text(post.platform + " • " + displayTitle(for: post))
                                            .tag(post.id)
                                    }
                                }
                                .labelsHidden()
                            }
                        }
                    } else {
                        HStack(spacing: 14) {
                            editorField("Title", text: $values.title)
                            editorField("External ID", text: $values.externalID)
                        }
                    }

                    HStack(spacing: 14) {
                        platformPicker
                        datePicker
                    }

                    HStack(spacing: 14) {
                        numberField("Views", value: binding(for: \.views))
                        numberField("Likes", value: binding(for: \.likes))
                        numberField("Comments", value: binding(for: \.comments))
                    }

                    HStack(spacing: 14) {
                        numberField("Saves", value: binding(for: \.saves))
                        numberField("Shares", value: binding(for: \.shares))
                        Spacer()
                    }
                }
                .padding(24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack(spacing: 10) {
                Spacer()

                Button("Cancel") {
                    onCancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.82))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.06), lineWidth: 1)
                        )
                )

                Button("Save") {
                    onSave()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .disabled(!canSave)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(canSave ? MotionDeskTheme.accent : Color.white.opacity(0.08))
                )
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .background(Color.black.opacity(0.16))
        }
        .frame(width: 640, height: 560, alignment: .topLeading)
        .background(MotionDeskTheme.detailGradient)
    }

    private var platformPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Platform")

            Picker("", selection: $values.platform) {
                Text("TikTok").tag("TikTok")
                Text("Instagram").tag("Instagram")
                Text("YouTube").tag("YouTube")
                Text("Other").tag("Other")
            }
            .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var datePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Date")

            DatePicker(
                "",
                selection: $values.date,
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func editorField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel(label)

            TextField(label, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func numberField(_ label: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel(label)

            TextField(label, value: value, format: .number)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fieldLabel(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.58))
    }

    private func displayTitle(for post: Post) -> String {
        let trimmed = post.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? projectName + " Post" : String(trimmed.prefix(28))
    }

    private func binding(for keyPath: WritableKeyPath<SocialMetricEditorValues, Int>) -> Binding<Int> {
        Binding(
            get: { values[keyPath: keyPath] },
            set: { values[keyPath: keyPath] = max(0, $0) }
        )
    }
}

private struct SocialMetricImportPreview: Identifiable {
    let id = UUID()
    let fileName: String
    let validCandidates: [SocialMetricImportCandidate]
    let invalidRows: [SocialMetricImportIssue]
    let duplicateRows: [SocialMetricImportIssue]
}

private struct SocialMetricImportCandidate: Identifiable {
    let id = UUID()
    let payload: SocialMetricImportPayload
    let rowLabel: String
    let title: String
    let subtitle: String
}

private struct SocialMetricImportIssue: Identifiable {
    let id = UUID()
    let rowLabel: String
    let reason: String
}

private struct SocialMetricImportRawRow {
    let index: Int
    let values: [String: String]

    var rowLabel: String {
        "Row \(index)"
    }
}

private struct SocialMetricStats {
    let views: Int
    let likes: Int
    let comments: Int
    let saves: Int
    let shares: Int

    var total: Int {
        views + likes + comments + saves + shares
    }
}

private enum SocialMetricImportBuildResult {
    case success(SocialMetricImportCandidate)
    case failure(String)
}

private struct SocialAccountConnectSheet: View {
    let instagramAccount: SocialConnectedAccount?
    let tikTokAccount: SocialConnectedAccount?
    let instagramSubtitle: String
    let tikTokSubtitle: String
    let onConnectInstagram: () -> Void
    let onConnectTikTok: () -> Void
    let onRefreshInstagram: () -> Void
    let onRefreshTikTok: () -> Void
    let onDisconnectInstagram: () -> Void
    let onDisconnectTikTok: () -> Void
    let onClose: () -> Void

    private let placeholderPlatforms: [(title: String, subtitle: String, systemImage: String)] = [
        ("YouTube", "Coming Soon", "play.rectangle")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Connect Social Account")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)

                Text("Choose a platform to connect")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.62))
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            VStack(spacing: 12) {
                connectPlatformRow(
                    title: "Instagram",
                    subtitle: instagramSubtitle,
                    systemImage: "camera",
                    account: instagramAccount,
                    onConnect: onConnectInstagram,
                    onRefresh: onRefreshInstagram,
                    onDisconnect: onDisconnectInstagram
                )

                connectPlatformRow(
                    title: "TikTok",
                    subtitle: tikTokSubtitle,
                    systemImage: "music.note",
                    account: tikTokAccount,
                    onConnect: onConnectTikTok,
                    onRefresh: onRefreshTikTok,
                    onDisconnect: onDisconnectTikTok
                )

                ForEach(placeholderPlatforms, id: \.title) { platform in
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                                .frame(width: 46, height: 46)

                            Image(systemName: platform.systemImage)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.7))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(platform.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)

                            Text(platform.subtitle)
                                .font(.system(size: 12))
                                .foregroundStyle(Color.white.opacity(0.62))
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.03))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
                            )
                    )
                    .opacity(0.72)
                }
            }
            .padding(24)

            HStack {
                Spacer()

                Button("Close") {
                    onClose()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.82))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.06), lineWidth: 1)
                        )
                )
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .padding(.top, 4)
        }
        .frame(width: 520)
        .background(PanelBackground())
    }

    @ViewBuilder
    private func connectPlatformRow(
        title: String,
        subtitle: String,
        systemImage: String,
        account: SocialConnectedAccount?,
        onConnect: @escaping () -> Void,
        onRefresh: @escaping () -> Void,
        onDisconnect: @escaping () -> Void
    ) -> some View {
        let rowContent = HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(MotionDeskTheme.accent.opacity(0.18))
                    .frame(width: 46, height: 46)

                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)

                    Text(account == nil ? "Disconnected" : "Connected")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(account == nil ? Color.red.opacity(0.9) : MotionDeskTheme.success)
                }

                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if account != nil {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.82))
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)

                Button(action: onDisconnect) {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.9))
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                )
        )

        if account == nil {
            Button(action: onConnect) {
                rowContent
            }
            .buttonStyle(.plain)
        } else {
            rowContent
        }
    }
}

private struct SocialMetricImportPreviewSheet: View {
    let preview: SocialMetricImportPreview
    let onCancel: () -> Void
    let onImport: () -> Void

    private var hasImportableRows: Bool {
        !preview.validCandidates.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Import Metrics")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)

                        Text(preview.fileName)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.58))
                    }

                    HStack(spacing: 12) {
                        importSummaryTile(title: "Valid", value: "\(preview.validCandidates.count)")
                        importSummaryTile(title: "Invalid", value: "\(preview.invalidRows.count)")
                        importSummaryTile(title: "Duplicates", value: "\(preview.duplicateRows.count)")
                    }

                    if !preview.validCandidates.isEmpty {
                        importSection(title: "Ready to Import") {
                            VStack(spacing: 10) {
                                ForEach(preview.validCandidates.prefix(16)) { candidate in
                                    HStack(spacing: 12) {
                                        Text(candidate.rowLabel)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.5))
                                            .frame(width: 54, alignment: .leading)

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(candidate.title)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)

                                            Text(candidate.subtitle)
                                                .font(.system(size: 12))
                                                .foregroundStyle(Color.white.opacity(0.6))
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 0)

                                        Text(candidate.payload.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(Color.white.opacity(0.5))
                                    }
                                    .padding(14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.white.opacity(0.04))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
                                            )
                                    )
                                }
                            }
                        }
                    }

                    if !preview.invalidRows.isEmpty {
                        importSection(title: "Skipped Invalid") {
                            issueList(preview.invalidRows.prefix(12).map { $0 })
                        }
                    }

                    if !preview.duplicateRows.isEmpty {
                        importSection(title: "Skipped Duplicates") {
                            issueList(preview.duplicateRows.prefix(12).map { $0 })
                        }
                    }
                }
                .padding(24)
            }

            HStack(spacing: 10) {
                Spacer()

                Button("Cancel") {
                    onCancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.82))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.06), lineWidth: 1)
                        )
                )

                Button("Import") {
                    onImport()
                }
                .buttonStyle(.plain)
                .disabled(!hasImportableRows)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(hasImportableRows ? MotionDeskTheme.accent : Color.white.opacity(0.08))
                )
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .background(Color.black.opacity(0.16))
        }
        .frame(width: 720, height: 620, alignment: .topLeading)
        .background(MotionDeskTheme.detailGradient)
    }

    private func importSummaryTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.58))

            Text(value)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .padding(16)
        .background(PanelBackground())
    }

    private func importSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)

            content()
        }
    }

    private func issueList(_ issues: [SocialMetricImportIssue]) -> some View {
        VStack(spacing: 10) {
            ForEach(issues) { issue in
                HStack(alignment: .top, spacing: 12) {
                    Text(issue.rowLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .frame(width: 54, alignment: .leading)

                    Text(issue.reason)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.04))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.05), lineWidth: 1)
                        )
                )
            }
        }
    }
}

private struct InstagramOAuthConfig {
    let clientID: String
    let clientSecret: String
    let redirectURI: String
    let callbackHost: String
    let callbackPort: UInt16

    static func load() -> InstagramOAuthConfig? {
        let environment = ProcessInfo.processInfo.environment
        let clientID = trimmed(environment["MOTION_DESK_INSTAGRAM_CLIENT_ID"])
        let clientSecret = trimmed(environment["MOTION_DESK_INSTAGRAM_CLIENT_SECRET"])

        guard
            let clientID,
            let clientSecret
        else {
            return nil
        }

        let redirectURI = trimmed(environment["MOTION_DESK_INSTAGRAM_REDIRECT_URI"]) ?? "https://127.0.0.1:8787/"
        guard
            let url = URL(string: redirectURI),
            let host = url.host
        else {
            return nil
        }
        let port = UInt16(url.port ?? 443)

        return InstagramOAuthConfig(
            clientID: clientID,
            clientSecret: clientSecret,
            redirectURI: redirectURI,
            callbackHost: host,
            callbackPort: port
        )
    }

    private static func trimmed(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct TikTokOAuthConfig {
    let clientKey: String
    let clientSecret: String
    let redirectURI: String
    let callbackHost: String
    let callbackPort: UInt16

    static func load() -> TikTokOAuthConfig? {
        let environment = ProcessInfo.processInfo.environment
        let clientKey = trimmed(environment["MOTION_DESK_TIKTOK_CLIENT_KEY"])
        let clientSecret = trimmed(environment["MOTION_DESK_TIKTOK_CLIENT_SECRET"])

        guard
            let clientKey,
            let clientSecret
        else {
            return nil
        }

        let redirectURI = trimmed(environment["MOTION_DESK_TIKTOK_REDIRECT_URI"]) ?? "https://127.0.0.1:8787/"
        guard
            let url = URL(string: redirectURI),
            let host = url.host
        else {
            return nil
        }
        let port = UInt16(url.port ?? 443)

        return TikTokOAuthConfig(
            clientKey: clientKey,
            clientSecret: clientSecret,
            redirectURI: redirectURI,
            callbackHost: host,
            callbackPort: port
        )
    }

    private static func trimmed(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct TikTokPendingAuthSession {
    let state: String
    let verifier: String
    let redirectURI: String
}

private struct InstagramAccessTokenResponse: Decodable {
    let accessToken: String

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

private struct TikTokAccessTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let openID: String?

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case openID = "open_id"
    }
}

private struct TikTokAccessTokenEnvelope: Decodable {
    let accessToken: String?
    let refreshToken: String?
    let openID: String?
    let error: String?
    let errorDescription: String?
    let data: TikTokAccessTokenData?

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case openID = "open_id"
        case error
        case errorDescription = "error_description"
        case data
    }
}

private struct TikTokAccessTokenData: Decodable {
    let accessToken: String?
    let refreshToken: String?
    let openID: String?

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case openID = "open_id"
    }
}

private struct InstagramUserResponse: Decodable {
    let id: String
    let username: String
}

private struct TikTokUserInfoResponse: Decodable {
    let data: TikTokUserInfoData
}

private struct TikTokUserInfoData: Decodable {
    let user: TikTokUserInfo
}

private struct TikTokUserInfo: Decodable {
    let openID: String
    let displayName: String?
    let username: String?

    private enum CodingKeys: String, CodingKey {
        case openID = "open_id"
        case displayName = "display_name"
        case username
    }
}

private struct TikTokVideoListRequestBody: Encodable {
    let cursor: Int?
    let maxCount: Int

    private enum CodingKeys: String, CodingKey {
        case cursor
        case maxCount = "max_count"
    }
}

private struct TikTokVideoListResponse: Decodable {
    let data: TikTokVideoListData
}

private struct TikTokVideoListData: Decodable {
    let videos: [TikTokVideoItem]
    let cursor: Int?
    let hasMore: Bool

    private enum CodingKeys: String, CodingKey {
        case videos
        case cursor
        case hasMore = "has_more"
    }
}

private struct TikTokVideoItem: Decodable {
    let id: String
    let title: String?
    let videoDescription: String?
    let createTime: Int
    let coverImageURL: String?
    let shareURL: String?
    let viewCount: Int?
    let likeCount: Int?
    let commentCount: Int?
    let shareCount: Int?

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case videoDescription = "video_description"
        case createTime = "create_time"
        case coverImageURL = "cover_image_url"
        case shareURL = "share_url"
        case viewCount = "view_count"
        case likeCount = "like_count"
        case commentCount = "comment_count"
        case shareCount = "share_count"
    }
}

private struct FacebookPagesResponse: Decodable {
    let data: [FacebookPage]
}

private struct FacebookPage: Decodable {
    let id: String
    let name: String
    let accessToken: String

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case accessToken = "access_token"
    }
}

private struct FacebookInstagramBusinessAccountResponse: Decodable {
    let instagramBusinessAccount: GraphNodeID?
    let connectedInstagramAccount: GraphNodeID?

    private enum CodingKeys: String, CodingKey {
        case instagramBusinessAccount = "instagram_business_account"
        case connectedInstagramAccount = "connected_instagram_account"
    }
}

private struct GraphNodeID: Decodable {
    let id: String
}

private struct InstagramGraphMediaResponse: Decodable {
    let data: [InstagramGraphMediaItem]
}

private struct InstagramGraphMediaItem: Decodable {
    let id: String
    let caption: String?
    let mediaType: String?
    let mediaProductType: String?
    let mediaURL: String?
    let thumbnailURL: String?
    let permalink: String?
    let timestamp: String?
    let likeCount: Int?
    let commentsCount: Int?

    private enum CodingKeys: String, CodingKey {
        case id
        case caption
        case mediaType = "media_type"
        case mediaProductType = "media_product_type"
        case mediaURL = "media_url"
        case thumbnailURL = "thumbnail_url"
        case permalink
        case timestamp
        case likeCount = "like_count"
        case commentsCount = "comments_count"
    }
}

private struct InstagramGraphInsightsResponse: Decodable {
    let data: [InstagramGraphInsightMetric]
}

private struct InstagramGraphInsightMetric: Decodable {
    let name: String
    let values: [InstagramGraphInsightValue]
}

private struct InstagramGraphInsightValue: Decodable {
    let value: JSONValue
}

private struct InstagramGraphSyncPreview: Identifiable {
    let instagramAccountID: String
    let mediaID: String
    let caption: String?
    let mediaType: String?
    let mediaProductType: String?
    let mediaURL: String?
    let thumbnailURL: String?
    let permalink: String?
    let timestamp: String?
    let likes: Int?
    let comments: Int?
    let reach: Int?
    let saves: Int?
    let shares: Int?
    let views: Int?
    let totalInteractions: Int?

    var id: String { mediaID }
}

private struct InstagramGraphSyncOutcome {
    let instagramAccountID: String
    let importedCount: Int
    let duplicateCount: Int
}

private enum JSONValue: Decodable, CustomStringConvertible {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.typeMismatch(
                JSONValue.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported JSON value")
            )
        }
    }

    var description: String {
        switch self {
        case let .string(value): return value
        case let .int(value): return String(value)
        case let .double(value): return String(value)
        case let .bool(value): return String(value)
        case let .object(value): return String(describing: value)
        case let .array(value): return String(describing: value)
        case .null: return "null"
        }
    }
}

private extension JSONValue {
    var intValue: Int? {
        switch self {
        case let .int(value):
            return value
        case let .double(value):
            return Int(value)
        case let .string(value):
            return Int(value)
        default:
            return nil
        }
    }
}

private extension Array where Element == InstagramGraphInsightMetric {
    func metricValue(named name: String) -> Int? {
        first { $0.name == name }?.values.first?.value.intValue
    }
}

private enum InstagramOAuthError: LocalizedError {
    case invalidConfiguration
    case invalidResponse
    case exchangeFailed(message: String)
    case callbackListenerFailed(message: String)
    case callbackTimedOut

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "Instagram connection is not configured correctly."
        case .invalidResponse:
            return "Instagram returned an invalid response."
        case let .exchangeFailed(message):
            return message
        case let .callbackListenerFailed(message):
            return message
        case .callbackTimedOut:
            return "The local callback did not arrive. Make sure Meta is using https://127.0.0.1:8787/ and try again."
        }
    }
}

private enum TikTokOAuthError: LocalizedError {
    case invalidConfiguration
    case invalidResponse
    case exchangeFailed(message: String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "TikTok connection is not configured correctly."
        case .invalidResponse:
            return "TikTok returned an invalid response."
        case let .exchangeFailed(message):
            return message
        }
    }
}

private final class InstagramOAuthCallbackServer {
    private static let localhostIdentityPassword = ProcessInfo.processInfo.environment["MOTION_DESK_LOCALHOST_IDENTITY_PASSWORD"] ?? ""
    private static let localhostIdentityPKCS12 = ProcessInfo.processInfo.environment["MOTION_DESK_LOCALHOST_IDENTITY_PKCS12"] ?? ""
    private let listener: NWListener
    private let host: String
    private let platformName: String
    private var continuation: CheckedContinuation<URL, Error>?
    private var hasCompleted = false

    init(config: InstagramOAuthConfig) throws {
        host = config.callbackHost
        platformName = "Instagram"
        let parameters = try Self.makeTLSParameters(platformName: "Instagram")

        do {
            listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: config.callbackPort) ?? 8787)
        } catch {
            Self.log("NWListener init failed on \(config.callbackHost):\(config.callbackPort): \(error.localizedDescription)")
            throw InstagramOAuthError.callbackListenerFailed(
                message: "Motion Desk couldn’t start the local callback listener on \(config.callbackHost):\(config.callbackPort). \(error.localizedDescription)"
            )
        }
    }

    init(host: String, port: UInt16, platformName: String) throws {
        self.host = host
        self.platformName = platformName
        let parameters = try Self.makeTLSParameters(platformName: platformName)

        do {
            listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port) ?? 8787)
        } catch {
            Self.log("NWListener init failed on \(host):\(port): \(error.localizedDescription)")
            throw InstagramOAuthError.callbackListenerFailed(
                message: "Motion Desk couldn’t start the local callback listener on \(host):\(port). \(error.localizedDescription)"
            )
        }
    }

    func waitForCallback() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }

                switch state {
                case .ready:
                    break
                case let .failed(error):
                    Task { @MainActor in
                        self.finish(
                            with: .failure(
                                InstagramOAuthError.callbackListenerFailed(
                                    message: "Motion Desk couldn’t receive the \(self.platformName) callback: \(error.localizedDescription)"
                                )
                            )
                        )
                    }
                case .cancelled:
                    Task { @MainActor in
                        if !self.hasCompleted {
                            self.finish(with: .failure(InstagramOAuthError.callbackTimedOut))
                        }
                    }
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    self?.handle(connection: connection)
                }
            }

            listener.start(queue: .main)
        }
    }

    func cancel() {
        listener.cancel()
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: .main)
        receiveCallbackRequest(on: connection, accumulated: Data())
    }

    private func receiveCallbackRequest(on connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { return }

            if let error {
                Self.log("Ignoring callback connection error before request was parsed: \(error.localizedDescription)")
                connection.cancel()
                return
            }

            let combinedData = accumulated + (data ?? Data())
            let request = String(data: combinedData, encoding: .utf8) ?? ""

            if let requestLine = request.components(separatedBy: "\r\n").first, requestLine.contains(" HTTP/") {
                let path = requestLine.split(separator: " ").dropFirst().first.map(String.init) ?? "/"

                guard let url = URL(string: "https://\(host)\(path)") else {
                    self.respond(on: connection, status: "400 Bad Request", body: "Invalid callback.")
                    self.finish(
                        with: .failure(
                            InstagramOAuthError.callbackListenerFailed(
                                message: "Motion Desk received an invalid callback URL."
                            )
                        )
                    )
                    return
                }

                self.respond(
                    on: connection,
                    status: "200 OK",
                    body: "\(platformName) connected. You can return to Motion Desk."
                )
                self.finish(with: .success(url))
                return
            }

            if isComplete {
                Self.log("Ignoring callback connection that closed before sending a full request line.")
                connection.cancel()
                return
            }

            self.receiveCallbackRequest(on: connection, accumulated: combinedData)
        }
    }

    private func respond(on connection: NWConnection, status: String, body: String) {
        let response = """
        HTTP/1.1 \(status)\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Length: \(body.utf8.count)\r
        Connection: close\r
        \r
        \(body)
        """

        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func finish(with result: Result<URL, Error>) {
        guard !hasCompleted else { return }
        hasCompleted = true
        listener.cancel()
        continuation?.resume(with: result)
        continuation = nil
    }

    private static func makeTLSParameters(platformName: String) throws -> NWParameters {
        guard let identity = makeTLSIdentity() else {
            throw InstagramOAuthError.callbackListenerFailed(
                message: "Motion Desk couldn’t create the local HTTPS identity for \(platformName) sign-in."
            )
        }

        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, identity)
        sec_protocol_options_set_min_tls_protocol_version(tlsOptions.securityProtocolOptions, .TLSv12)

        let parameters = NWParameters(tls: tlsOptions)
        parameters.allowLocalEndpointReuse = true
        return parameters
    }

    private static func makeTLSIdentity() -> sec_identity_t? {
        guard let data = Data(base64Encoded: localhostIdentityPKCS12) else {
            log("Failed to decode embedded PKCS#12 data for motiondesk.local.")
            return nil
        }

        let options = [kSecImportExportPassphrase as String: localhostIdentityPassword] as CFDictionary
        var importedItems: CFArray?
        let status = SecPKCS12Import(data as CFData, options, &importedItems)
        guard status == errSecSuccess else {
            log("SecPKCS12Import failed: \(securityMessage(for: status)) [\(status)]")
            return nil
        }

        guard
            let items = importedItems as? [[String: Any]],
            let identity = items.first?[kSecImportItemIdentity as String] as! SecIdentity?
        else {
            log("SecPKCS12Import succeeded but did not return a SecIdentity for motiondesk.local.")
            return nil
        }

        guard let localIdentity = sec_identity_create(identity) else {
            log("sec_identity_create returned nil for motiondesk.local.")
            return nil
        }

        return localIdentity
    }

    private static func securityMessage(for status: OSStatus) -> String {
        if let message = SecCopyErrorMessageString(status, nil) as String? {
            return message
        }

        return "OSStatus \(status)"
    }

    private static func log(_ message: String) {
        NSLog("[MotionDesk OAuth] %@", message)
    }
}

struct MusicAnalyticsPlaceholderView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Music Analytics")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)

                Text("This section is ready for release performance, track-level metrics, and listening trends.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.62))
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Coming Next")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Text("Music analytics will live here once that view is ready to be built out.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.58))
            }
            .padding(20)
            .background(PanelBackground())
        }
    }
}

struct InsightsAnalyticsPlaceholderView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Insights")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)

                Text("This section is reserved for higher-level patterns, summaries, and creative takeaways.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.62))
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Coming Next")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Text("Insights will stay lightweight for now and can be expanded later without changing the navigation.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.58))
            }
            .padding(20)
            .background(PanelBackground())
        }
    }
}
