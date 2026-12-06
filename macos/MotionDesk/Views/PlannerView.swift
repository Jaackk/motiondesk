import AVFoundation
import AVKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PlannerView: View {
    private enum PostFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case idea = "Idea"
        case ready = "Ready"
        case repeatPost = "Repeat"

        var id: String { rawValue }

        var status: PostStatus? {
            switch self {
            case .all:
                return nil
            case .idea:
                return .idea
            case .ready:
                return .ready
            case .repeatPost:
                return .repeat
            }
        }
    }

    private enum PlatformOption: String, CaseIterable, Identifiable {
        case tiktok = "TikTok"
        case instagram = "Instagram"
        case youtube = "YouTube"
        case other = "Other"

        var id: String { rawValue }
    }

    private enum PlannerField: Hashable {
        case caption
        case hashtags
        case customPlatform
    }

    @EnvironmentObject private var store: MotionDeskStore

    let project: Project

    @State private var selectedPostID: UUID?
    @State private var draftCaption: String = ""
    @State private var draftHashtags: String = ""
    @State private var draftPlatformOption: PlatformOption = .tiktok
    @State private var draftCustomPlatform: String = ""
    @State private var draftAssetID: UUID?
    @State private var draftIsScheduled = false
    @State private var draftScheduledDate = Date.now
    @State private var draftScheduledTime = Date.now
    @State private var isShowingAssetPicker = false
    @State private var isShowingAssetPreview = false
    @State private var isShowingDatePopover = false
    @State private var isShowingFileImporter = false
    @State private var importErrorMessage: String?
    @State private var timeFieldResetToken = UUID()
    @State private var showSavedMessage = false
    @State private var pendingRemoval: MotionDeskRemovalRequest?
    @State private var postFilter: PostFilter = .all
    @State private var draftStatus: PostStatus = .idea
    @State private var hoveredPostID: UUID?
    @FocusState private var focusedField: PlannerField?

    private var posts: [Post] {
        store.posts(for: project.id)
    }

    private var approvedAssets: [Asset] {
        store.assets(for: project.id)
            .filter { $0.labels.contains(.best) }
    }

    private var visiblePosts: [Post] {
        guard let status = postFilter.status else { return posts }
        return posts.filter { $0.status == status }
    }

    private var selectedPost: Post? {
        store.post(withID: selectedPostID) ?? posts.first
    }

    private var draftAsset: Asset? {
        store.asset(withID: draftAssetID)
    }

    private var hasUnsavedChanges: Bool {
        draftCaption != (selectedPost?.caption ?? "") ||
        draftHashtags != (selectedPost?.hashtags ?? "") ||
        draftPlatformValue != (selectedPost?.platform ?? "") ||
        draftScheduledValue != selectedPost?.scheduledAt ||
        draftAssetID != selectedPost?.assetID ||
        draftStatus != (selectedPost?.status ?? .idea)
    }

    private var draftPlatformValue: String {
        switch draftPlatformOption {
        case .other:
            let trimmed = draftCustomPlatform.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? PlatformOption.other.rawValue : trimmed
        default:
            return draftPlatformOption.rawValue
        }
    }

    private var draftScheduledValue: Date? {
        guard draftIsScheduled else { return nil }
        return mergedScheduleDate(date: draftScheduledDate, time: draftScheduledTime)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            plannerPostsPanel
            plannerEditorPanel
        }
        .contentShape(Rectangle())
        .onTapGesture {
            dismissActiveEditing()
        }
        .onAppear {
            syncSelection()
        }
        .onChange(of: project.id) { _, _ in
            syncSelection(forceReload: true)
        }
        .onChange(of: posts.map(\.id)) { _, _ in
            syncSelection()
        }
        .onChange(of: postFilter) { _, _ in
            syncSelection(forceReload: true)
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: [.image, .movie, .video, .audio],
            allowsMultipleSelection: false
        ) { result in
            handleAssetImport(result)
        }
        .alert("Import Failed", isPresented: importErrorIsPresented) {
            Button("OK", role: .cancel) {
                importErrorMessage = nil
            }
        } message: {
            Text(importErrorMessage ?? "Motion Desk couldn't import that file.")
        }
        .sheet(isPresented: $isShowingAssetPreview) {
            if let draftAsset {
                AssetPreviewSheet(asset: draftAsset)
            }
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
    }

    private var plannerPostsPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Upcoming Posts")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer()

                Button {
                    createPost()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(0.06))
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)

                Button {
                    guard let post = selectedPost else { return }
                    confirmPostRemoval(post)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selectedPost == nil ? Color.white.opacity(0.24) : .white)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(selectedPost == nil ? 0.03 : 0.06))
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(selectedPost == nil ? 0.03 : 0.06), lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .disabled(selectedPost == nil)

                Text("\(posts.count)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PostFilter.allCases) { filter in
                        Button {
                            postFilter = filter
                        } label: {
                            FilterChip(title: filter.rawValue, active: postFilter == filter)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(spacing: 12) {
                ForEach(visiblePosts) { post in
                    plannerPostCard(post)
                }
            }

            approvedAssetsSection

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(20)
        .background(PanelBackground())
    }

    private var approvedAssetsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Approved Assets")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Text("\(approvedAssets.count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.56))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.06)))

                Spacer()
            }

            if approvedAssets.isEmpty {
                Text("Assets marked Ready to Post will appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.56))
            } else {
                VStack(spacing: 10) {
                    ForEach(approvedAssets) { asset in
                        approvedAssetRow(asset)
                    }
                }
            }
        }
    }

    private func approvedAssetRow(_ asset: Asset) -> some View {
        HStack(spacing: 12) {
            AssetAttachmentThumbnail(asset: asset)

            VStack(alignment: .leading, spacing: 4) {
                Text(asset.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(asset.type.title)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.58))
            }

            Spacer()

            Text("Ready")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(MotionDeskTheme.accent.opacity(0.92))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(MotionDeskTheme.accent.opacity(0.14)))
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                )
        )
    }

    private var plannerEditorPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Post Editor")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)

            editorAssetPreview

            if let post = selectedPost {
                VStack(alignment: .leading, spacing: 4) {
                    Text(draftAsset?.title ?? postTitle(for: post))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)

                    Text(postSubtitle(for: post))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.6))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Caption")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))

                    TextField("", text: $draftCaption)
                        .focused($focusedField, equals: .caption)
                        .onSubmit {
                            saveSelectedPost()
                        }
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(fieldBackground)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Hashtags")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))

                    TextField("", text: $draftHashtags)
                        .focused($focusedField, equals: .hashtags)
                        .onSubmit {
                            saveSelectedPost()
                        }
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(fieldBackground)
                }
                platformEditor
                statusEditor
                scheduleEditor
                assetEditor

                Button {
                    saveSelectedPost()
                } label: {
                    Text(showSavedMessage ? "Saved" : "Save Post")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    showSavedMessage
                                    ? MotionDeskTheme.success
                                    : hasUnsavedChanges
                                        ? MotionDeskTheme.accent
                                        : Color.white.opacity(0.08)
                                )
                        )
                }
                .buttonStyle(.plain)
                .disabled(!hasUnsavedChanges)
                .animation(.easeInOut(duration: 0.15), value: showSavedMessage)
            } else {
                Text("No posts yet for this project.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.58))
            }

            Spacer()
        }
        .frame(width: 320, alignment: .topLeading)
        .padding(20)
        .background(PanelBackground())
    }

    private func plannerPostCard(_ post: Post) -> some View {
        let isSelected = selectedPostID == post.id
        let isHovered = hoveredPostID == post.id

        return Button {
            dismissActiveEditing()
            selectedPostID = post.id
            draftCaption = post.caption
            draftHashtags = post.hashtags
            draftAssetID = post.assetID
            draftStatus = post.status
            loadPlatformDraft(from: post.platform)
            loadScheduleDraft(from: post.scheduledAt)
            showSavedMessage = false
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(statusColor(for: post.status))
                    .frame(width: 12, height: 44)

                VStack(alignment: .leading, spacing: 4) {
                    Text(postTitle(for: post))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(postSubtitle(for: post))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .lineLimit(1)
                }

                Spacer()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.08) : (isHovered ? MotionDeskTheme.hoverFill(.full) : Color.white.opacity(0.04)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(
                                isSelected ? Color.white.opacity(0.12) : (isHovered ? MotionDeskTheme.hoverBorder(.full) : Color.white.opacity(0.05)),
                                lineWidth: 1
                            )
                    )
                    .overlay(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(isHovered ? MotionDeskTheme.hoverHighlightOpacity(.full) : 0.02),
                                        Color.clear
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
            )
            .shadow(color: Color.black.opacity(isHovered ? MotionDeskTheme.hoverShadow(.full) : 0.12), radius: isHovered ? 10 : 6, y: 4)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredPostID = hovering ? post.id : (hoveredPostID == post.id ? nil : hoveredPostID)
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .contextMenu {
            Button("Remove") {
                confirmPostRemoval(post)
            }
        }
    }

    private func plannerField(label: String, value: String) -> some View {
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
                .background(fieldBackground)
        }
    }

    private var editorAssetPreview: some View {
        Button {
            guard draftAsset != nil else { return }
            dismissSchedulePopover()
            focusedField = nil
            isShowingAssetPreview = true
        } label: {
            AssetPreviewSurface(asset: draftAsset)
                .frame(height: 150)
        }
        .buttonStyle(.plain)
        .disabled(draftAsset == nil)
    }

    private var assetEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Asset")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.6))

                Spacer()

                Menu {
                    Button("Select from Library") {
                        dismissSchedulePopover()
                        focusedField = nil
                        isShowingAssetPicker = true
                    }

                    Button("Browse this Computer") {
                        dismissSchedulePopover()
                        focusedField = nil
                        isShowingFileImporter = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Attach")
                            .font(.system(size: 11, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.78))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.06))
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
                            )
                    )
                }
                .menuStyle(.borderlessButton)
                .buttonStyle(.plain)
            }

            Button {
                dismissSchedulePopover()
                focusedField = nil
                isShowingAssetPicker = true
            } label: {
                HStack(spacing: 12) {
                    AssetAttachmentThumbnail(asset: draftAsset)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(draftAsset?.title ?? "No asset attached")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(draftAsset?.type.title ?? "Select from Library or browse this Computer")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.58))
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.38))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(fieldBackground)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isShowingAssetPicker, arrowEdge: .bottom) {
                assetLibraryPopover
            }
        }
    }

    private var assetLibraryPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Select from Library")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)

            ScrollView {
                VStack(spacing: 10) {
                    Button {
                        draftAssetID = nil
                        isShowingAssetPicker = false
                    } label: {
                        HStack(spacing: 12) {
                            AssetAttachmentThumbnail(asset: nil)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("No asset")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.white)
                                Text("Detach the current asset for this draft")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.white.opacity(0.56))
                            }

                            Spacer()

                            if draftAssetID == nil {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(MotionDeskTheme.accent)
                            }
                        }
                        .padding(12)
                        .background(assetRowBackground(isSelected: draftAssetID == nil))
                    }
                    .buttonStyle(.plain)

                    ForEach(store.assets(for: project.id)) { asset in
                        Button {
                            draftAssetID = asset.id
                            isShowingAssetPicker = false
                        } label: {
                            HStack(spacing: 12) {
                                AssetAttachmentThumbnail(asset: asset)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(asset.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)

                                    Text(asset.type.title)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color.white.opacity(0.56))
                                }

                                Spacer()

                                if draftAssetID == asset.id {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(MotionDeskTheme.accent)
                                }
                            }
                            .padding(12)
                            .background(assetRowBackground(isSelected: draftAssetID == asset.id))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 320, height: 340, alignment: .topLeading)
        .background(MotionDeskTheme.panelFill)
    }

    private func assetRowBackground(isSelected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(isSelected ? MotionDeskTheme.accent.opacity(0.14) : Color.white.opacity(0.04))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? MotionDeskTheme.accent.opacity(0.34) : Color.white.opacity(0.05),
                        lineWidth: 1
                    )
            )
    }

    private var platformEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Platform")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.6))

            Picker("Platform", selection: $draftPlatformOption) {
                ForEach(PlatformOption.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(fieldBackground)
            .tint(.white)

            if draftPlatformOption == .other {
                TextField("", text: $draftCustomPlatform)
                    .focused($focusedField, equals: .customPlatform)
                    .onSubmit {
                        saveSelectedPost()
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(fieldBackground)
            }
        }
    }

    private var statusEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Status")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.6))

            HStack(spacing: 10) {
                ForEach(PostStatus.allCases) { status in
                    Button {
                        draftStatus = status
                    } label: {
                        FilterChip(title: status.title, active: draftStatus == status)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var scheduleEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Scheduled")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.6))

                Spacer()

                Button {
                    dismissSchedulePopover()
                    if draftIsScheduled {
                        draftIsScheduled = false
                    } else {
                        applyDefaultScheduleIfNeeded()
                        draftIsScheduled = true
                    }
                } label: {
                    Text(draftIsScheduled ? "Clear" : "Set")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(draftIsScheduled ? MotionDeskTheme.accent : Color.white.opacity(0.72))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.06))
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
            }

            if draftIsScheduled {
                HStack(spacing: 10) {
                    schedulePickerButton(
                        title: "Date",
                        value: scheduledDateLabel,
                        systemImage: "calendar",
                        isActive: isShowingDatePopover
                    ) {
                        focusedField = nil
                        isShowingDatePopover.toggle()
                    }
                    .popover(isPresented: $isShowingDatePopover, arrowEdge: .bottom) {
                        scheduleDatePopover
                    }

                    inlineTimeEditor
                }
            } else {
                Text("Not scheduled")
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(fieldBackground)
            }
        }
    }

    private var inlineTimeEditor: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.72))
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text("Time")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.46))

                DatePicker(
                    "",
                    selection: $draftScheduledTime,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.compact)
                .labelsHidden()
                .tint(.white)
                .colorScheme(.dark)
                .id(timeFieldResetToken)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fieldBackground)
    }

    private func schedulePickerButton(
        title: String,
        value: String,
        systemImage: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .frame(width: 16)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.46))

                    Text(value)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.42))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? Color.white.opacity(0.09) : Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(
                                isActive ? MotionDeskTheme.accent.opacity(0.28) : Color.white.opacity(0.05),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var scheduleDatePopover: some View {
        ZStack {
            MotionDeskTheme.panelFill

            DatePicker(
                "",
                selection: $draftScheduledDate,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .controlSize(.large)
            .tint(MotionDeskTheme.accent)
            .scaleEffect(1.28)
            .fixedSize()
            .frame(width: 232, height: 206, alignment: .center)
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(width: 232, height: 206)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
            )
    }

    private func postTitle(for post: Post) -> String {
        store.asset(withID: post.assetID)?.title ?? preview(for: post.caption)
    }

    private func postSubtitle(for post: Post) -> String {
        "\(post.status.title) • \(post.platform) • \(scheduleLabel(for: post))"
    }

    private func scheduleLabel(for post: Post) -> String {
        guard let scheduledAt = post.scheduledAt else { return "Not scheduled" }
        if Calendar.current.isDateInToday(scheduledAt) {
            let timeFormatter = DateFormatter()
            timeFormatter.dateFormat = "h:mm a"
            return "Today • \(timeFormatter.string(from: scheduledAt))"
        }

        if Calendar.current.isDateInTomorrow(scheduledAt) {
            return "Tomorrow"
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        return dateFormatter.string(from: scheduledAt)
    }

    private var scheduledDateLabel: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: draftScheduledDate)
    }

    private var scheduledTimeLabel: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: draftScheduledTime)
    }

    private func statusColor(for status: PostStatus) -> Color {
        switch status {
        case .ready: MotionDeskTheme.success
        case .idea: Color(red: 0.91, green: 0.39, blue: 0.35)
        case .repeat: Color(red: 0.23, green: 0.49, blue: 0.96)
        }
    }

    private func preview(for text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled Post" : String(trimmed.prefix(22))
    }

    private func syncSelection(forceReload: Bool = false) {
        guard let firstPost = visiblePosts.first ?? posts.first else {
            selectedPostID = nil
            draftCaption = ""
            draftHashtags = ""
            draftAssetID = nil
            draftStatus = .idea
            draftPlatformOption = .tiktok
            draftCustomPlatform = ""
            draftIsScheduled = false
            draftScheduledDate = roundedNow()
            draftScheduledTime = roundedNow()
            return
        }

        let previousSelection = selectedPostID
        let targetID: UUID
        if let selectedPostID, visiblePosts.contains(where: { $0.id == selectedPostID }) {
            targetID = selectedPostID
        } else {
            targetID = firstPost.id
        }

        selectedPostID = targetID

        let selectionChanged = previousSelection != targetID
        if forceReload || selectionChanged || !hasUnsavedChanges {
            let savedPost = store.post(withID: targetID)
            draftCaption = savedPost?.caption ?? ""
            draftHashtags = savedPost?.hashtags ?? ""
            draftAssetID = savedPost?.assetID
            draftStatus = savedPost?.status ?? .idea
            loadPlatformDraft(from: savedPost?.platform ?? PlatformOption.tiktok.rawValue)
            loadScheduleDraft(from: savedPost?.scheduledAt)
        }
    }

    private func saveSelectedPost() {
        guard let selectedPost, hasUnsavedChanges else { return }
        store.updatePost(
            postID: selectedPost.id,
            caption: draftCaption,
            hashtags: draftHashtags,
            platform: draftPlatformValue,
            scheduledAt: draftScheduledValue,
            assetID: draftAssetID,
            status: draftStatus
        )
        dismissActiveEditing()
        showSavedMessage = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            showSavedMessage = false
        }
    }

    private func loadPlatformDraft(from savedPlatform: String) {
        if let matchedOption = PlatformOption.allCases.first(where: { $0 != .other && $0.rawValue == savedPlatform }) {
            draftPlatformOption = matchedOption
            draftCustomPlatform = ""
        } else {
            draftPlatformOption = .other
            draftCustomPlatform = savedPlatform
        }
    }

    private func loadScheduleDraft(from savedDate: Date?) {
        dismissSchedulePopover()
        if let savedDate {
            draftIsScheduled = true
            draftScheduledDate = savedDate
            draftScheduledTime = savedDate
        } else {
            let fallback = roundedNow()
            draftIsScheduled = false
            draftScheduledDate = fallback
            draftScheduledTime = fallback
        }
    }

    private func applyDefaultScheduleIfNeeded() {
        guard !draftIsScheduled else { return }
        if draftScheduledValue == nil {
            let fallback = roundedNow()
            draftScheduledDate = fallback
            draftScheduledTime = fallback
        }
    }

    private func mergedScheduleDate(date: Date, time: Date) -> Date {
        let calendar = Calendar.current
        let dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(
            from: DateComponents(
                year: dateComponents.year,
                month: dateComponents.month,
                day: dateComponents.day,
                hour: timeComponents.hour,
                minute: timeComponents.minute
            )
        ) ?? date
    }

    private func roundedNow() -> Date {
        let calendar = Calendar.current
        let now = Date.now
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let roundedMinute = ((components.minute ?? 0) / 15) * 15
        return calendar.date(
            from: DateComponents(
                year: components.year,
                month: components.month,
                day: components.day,
                hour: components.hour,
                minute: roundedMinute
            )
        ) ?? now
    }

    private func dismissSchedulePopover() {
        isShowingDatePopover = false
    }

    private func createPost() {
        dismissActiveEditing()
        let post = store.createPost(projectID: project.id)
        selectedPostID = post.id
        draftCaption = post.caption
        draftHashtags = post.hashtags
        draftAssetID = post.assetID
        draftStatus = post.status
        loadPlatformDraft(from: post.platform)
        loadScheduleDraft(from: post.scheduledAt)
        showSavedMessage = false
    }

    private func confirmPostRemoval(_ post: Post) {
        pendingRemoval = MotionDeskRemovalRequest(name: postTitle(for: post)) {
            removePost(post)
        }
    }

    private func removePost(_ post: Post) {
        dismissActiveEditing()
        store.removePost(post.id)
        if selectedPostID == post.id {
            selectedPostID = nil
        }
    }

    private func dismissActiveEditing() {
        focusedField = nil
        isShowingAssetPicker = false
        isShowingAssetPreview = false
        dismissSchedulePopover()
        timeFieldResetToken = UUID()
    }

    private var importErrorIsPresented: Binding<Bool> {
        Binding(
            get: { importErrorMessage != nil },
            set: { shouldShow in
                if !shouldShow {
                    importErrorMessage = nil
                }
            }
        )
    }

    private func handleAssetImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let imported = try store.importAsset(from: url, into: project.id)
                draftAssetID = imported.id
            } catch {
                importErrorMessage = error.localizedDescription
            }
        case .failure(let error):
            importErrorMessage = error.localizedDescription
        }
    }
}

private struct AssetPreviewSurface: View {
    let asset: Asset?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(previewGradient)

                Group {
                    if let asset {
                        assetPreview(for: asset, size: geometry.size)
                    } else {
                        placeholderPreview
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private var previewGradient: LinearGradient {
        if let asset {
            switch asset.type {
            case .video:
                return LinearGradient(
                    colors: [Color(red: 0.06, green: 0.22, blue: 0.34), Color(red: 0.12, green: 0.36, blue: 0.52)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .image:
                return LinearGradient(
                    colors: [Color(red: 0.20, green: 0.30, blue: 0.42), Color(red: 0.08, green: 0.12, blue: 0.20)],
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
            colors: [Color(red: 0.06, green: 0.22, blue: 0.34), Color(red: 0.12, green: 0.36, blue: 0.52)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @ViewBuilder
    private func assetPreview(for asset: Asset, size: CGSize) -> some View {
        let url = URL(fileURLWithPath: asset.localFilePath)

        switch asset.type {
        case .image:
            if let nsImage = NSImage(contentsOf: url) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                placeholderPreview
            }
        case .video:
            VideoThumbnailPreview(url: url)
                .frame(width: size.width, height: size.height)
        case .audio:
            audioPreview
        }
    }

    private var placeholderPreview: some View {
        VStack(alignment: .leading) {
            Spacer()

            HStack {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(Circle().fill(Color.black.opacity(0.35)))
                Spacer()
            }
        }
        .padding(12)
    }

    private var audioPreview: some View {
        ZStack {
            LinearGradient(
                colors: [Color.white.opacity(0.05), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 16) {
                Image(systemName: "waveform")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))

                HStack(spacing: 6) {
                    ForEach(0..<18, id: \.self) { index in
                        Capsule()
                            .fill(Color.white.opacity(0.34))
                            .frame(width: 4, height: CGFloat(18 + (index % 5) * 10))
                    }
                }
            }
        }
    }
}

private struct AssetPreviewSheet: View {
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

                    Text(asset.type.title)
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

            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(MotionDeskTheme.panelFill)

                switch asset.type {
                case .image:
                    if let nsImage = NSImage(contentsOf: assetURL) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(20)
                    } else {
                        AssetPreviewSurface(asset: asset)
                            .padding(20)
                    }
                case .video:
                    VideoPlayer(player: AVPlayer(url: assetURL))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                case .audio:
                    VStack(spacing: 24) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 62, weight: .regular))
                            .foregroundStyle(MotionDeskTheme.accent)

                        Text(asset.title)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white)

                        VideoPlayer(player: AVPlayer(url: assetURL))
                            .frame(height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
        }
        .padding(24)
        .frame(minWidth: 720, minHeight: 520, alignment: .topLeading)
        .background(MotionDeskTheme.detailGradient.ignoresSafeArea())
    }
}

private struct AssetAttachmentThumbnail: View {
    let asset: Asset?

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(backgroundGradient)
            .frame(width: 48, height: 48)
            .overlay {
                if let asset {
                    switch asset.type {
                    case .image:
                        let url = URL(fileURLWithPath: asset.localFilePath)
                        if let nsImage = NSImage(contentsOf: url) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
                            assetIcon(name: "photo")
                        }
                    case .video:
                        assetIcon(name: "play.fill")
                    case .audio:
                        assetIcon(name: "waveform")
                    }
                } else {
                    assetIcon(name: "paperclip")
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
    }

    private var backgroundGradient: LinearGradient {
        if let asset {
            switch asset.type {
            case .video:
                return LinearGradient(colors: [Color(red: 0.05, green: 0.30, blue: 0.44), Color(red: 0.04, green: 0.10, blue: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .image:
                return LinearGradient(colors: [Color(red: 0.22, green: 0.38, blue: 0.52), Color(red: 0.07, green: 0.13, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .audio:
                return LinearGradient(colors: [Color(red: 0.09, green: 0.18, blue: 0.15), Color(red: 0.05, green: 0.09, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }

        return LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func assetIcon(name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white.opacity(0.82))
    }
}

private struct VideoThumbnailPreview: View {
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
                        colors: [Color.white.opacity(0.04), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 34, weight: .medium))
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
