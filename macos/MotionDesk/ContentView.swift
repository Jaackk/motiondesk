import SwiftUI
import UniformTypeIdentifiers

enum AnalyticsDestination: String, CaseIterable, Identifiable, Hashable {
    case socialMedia = "Social Media"
    case music = "Music"
    case insights = "Insights"

    var id: String { rawValue }
}

enum SidebarItem: Hashable {
    case dashboard
    case library
    case planner
    case analytics(AnalyticsDestination)
    case notes
    case settings

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .library: "Library"
        case .planner: "Planner"
        case .analytics(let destination): destination.rawValue
        case .notes: "Notes"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .library: "photo.on.rectangle"
        case .planner: "calendar"
        case .analytics(.socialMedia): "chart.line.uptrend.xyaxis"
        case .analytics(.music): "music.note"
        case .analytics(.insights): "sparkles"
        case .notes: "note.text"
        case .settings: "gearshape"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: MotionDeskStore
    let miniPlayer: LibraryMiniPlayerController
    @State private var selection: SidebarItem? = .dashboard
    @State private var isTargetingDrop = false
    @State private var hoveredSidebarItem: SidebarItem?
    @State private var isHoveringAnalyticsLabel = false

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            DetailView(selection: selection, miniPlayer: miniPlayer)
        }
        .preferredColorScheme(.dark)
        .onDrop(of: [.fileURL], isTargeted: $isTargetingDrop) { providers in
            handleGlobalDrop(providers: providers)
        }
    }

    private var sidebar: some View {
        ZStack {
            MotionDeskTheme.sidebarGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text("Motion Desk")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)

                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Divider()
                    .overlay(Color.white.opacity(0.08))

                VStack(alignment: .leading, spacing: 10) {
                    Text("Project")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))

                    Picker("Project", selection: $store.selectedProjectID) {
                        ForEach(store.projects) { project in
                            Text(project.name).tag(project.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                            )
                    )
                }
                .padding(18)

                VStack(spacing: 6) {
                    sidebarRow(.dashboard)
                    sidebarRow(.library)
                    sidebarRow(.planner)
                    analyticsSection
                    sidebarRow(.notes)
                    sidebarRow(.settings)
                }
                .padding(.horizontal, 10)

                Spacer()
            }
        }
        .navigationSplitViewColumnWidth(min: 230, ideal: 250)
    }

    private func sidebarRow(_ item: SidebarItem) -> some View {
        let isSelected = selection == item
        let isHovered = hoveredSidebarItem == item

        return Button {
            selection = item
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)

                Text(item.title)
                    .font(.system(size: 13, weight: .medium))

                Spacer()
            }
            .foregroundStyle(isSelected ? .white : Color.white.opacity(0.78))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? MotionDeskTheme.accent : (isHovered ? MotionDeskTheme.hoverFill(.minimal) : .clear))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isHovered && !isSelected ? MotionDeskTheme.hoverBorder(.minimal) : .clear, lineWidth: 1)
                    )
                    .overlay(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(isHovered && !isSelected ? MotionDeskTheme.hoverHighlightOpacity(.minimal) : 0),
                                        Color.clear
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredSidebarItem = hovering ? item : (hoveredSidebarItem == item ? nil : hoveredSidebarItem)
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }

    private var analyticsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                selection = .analytics(.socialMedia)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 18)

                    Text("Analytics")
                        .font(.system(size: 13, weight: .medium))

                    Spacer()
                }
                .foregroundStyle(Color.white.opacity(0.78))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isHoveringAnalyticsLabel ? MotionDeskTheme.hoverFill(.minimal) : .clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isHoveringAnalyticsLabel ? MotionDeskTheme.hoverBorder(.minimal) : .clear, lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHoveringAnalyticsLabel = hovering
            }
            .animation(.easeOut(duration: 0.14), value: isHoveringAnalyticsLabel)

            VStack(spacing: 4) {
                analyticsChildRow(.socialMedia)
                analyticsChildRow(.music)
                analyticsChildRow(.insights)
            }
            .padding(.leading, 18)
        }
    }

    private func analyticsChildRow(_ destination: AnalyticsDestination) -> some View {
        let item = SidebarItem.analytics(destination)
        let isSelected = selection == item
        let isHovered = hoveredSidebarItem == item

        return Button {
            selection = item
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)

                Text(destination.rawValue)
                    .font(.system(size: 12, weight: .medium))

                Spacer()
            }
            .foregroundStyle(isSelected ? .white : Color.white.opacity(0.68))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? MotionDeskTheme.accent : (isHovered ? MotionDeskTheme.hoverFill(.minimal) : .clear))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isHovered && !isSelected ? MotionDeskTheme.hoverBorder(.minimal) : .clear, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredSidebarItem = hovering ? item : (hoveredSidebarItem == item ? nil : hoveredSidebarItem)
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }
}

private extension ContentView {
    func handleGlobalDrop(providers: [NSItemProvider]) -> Bool {
        guard let project = store.selectedProject else { return false }

        let matchingProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !matchingProviders.isEmpty else { return false }

        for provider in matchingProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else {
                    return
                }

                Task { @MainActor in
                    store.importDroppedItems(from: [url], into: project.id)
                }
            }
        }

        return true
    }
}

#Preview {
    ContentView(miniPlayer: LibraryMiniPlayerController())
        .environmentObject(MotionDeskStore.preview)
        .frame(width: 1280, height: 780)
}
