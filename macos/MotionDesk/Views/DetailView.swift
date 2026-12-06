import SwiftUI

struct DetailView: View {
    @EnvironmentObject private var store: MotionDeskStore

    let selection: SidebarItem?
    let miniPlayer: LibraryMiniPlayerController

    var body: some View {
        ZStack {
            MotionDeskTheme.detailGradient
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                if usesFixedHeightContent {
                    VStack(alignment: .leading, spacing: 24) {
                        header

                        if let project = store.selectedProject {
                            fixedHeightContent(project: project)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        } else {
                            Text("Select a project to get started.")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.white.opacity(0.62))
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    GeometryReader { contentGeometry in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 24) {
                                header

                                if let project = store.selectedProject {
                                    switch selection {
                                    case .dashboard, nil:
                                        DashboardView(project: project)
                                    case .library:
                                        LibraryView(project: project, miniPlayer: miniPlayer)
                                    case .planner:
                                        PlannerView(project: project)
                                    case .analytics(.socialMedia):
                                        AnalyticsView(
                                            project: project,
                                            availableHeight: max(contentGeometry.size.height - 96, 720)
                                        )
                                    case .analytics(.music):
                                        MusicAnalyticsPlaceholderView()
                                    case .analytics(.insights):
                                        InsightsAnalyticsPlaceholderView()
                                    case .notes:
                                        NotesView(project: project)
                                    case .settings:
                                        SettingsView(project: project)
                                    }
                                } else {
                                    Text("Select a project to get started.")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Color.white.opacity(0.62))
                                }
                            }
                            .padding(28)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                }

                MiniPlayerBarContainer(miniPlayer: miniPlayer)
            }
        }
        .background(
            GlobalPlaybackKeyboardMonitor(
                canHandle: canHandleGlobalPlaybackShortcut,
                onPlayPause: {
                    miniPlayer.toggleCurrentPlayback()
                }
            )
        )
    }

    @ViewBuilder
    private func fixedHeightContent(project: Project) -> some View {
        switch selection {
        case .library:
            LibraryView(project: project, miniPlayer: miniPlayer)
        default:
            EmptyView()
        }
    }

    private var usesFixedHeightContent: Bool {
        switch selection {
        case .library:
            return true
        default:
            return false
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(headerTitle)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)

            Text("\(store.selectedProject?.name ?? "No Project") Overview")
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.62))

            Divider()
                .overlay(Color.white.opacity(0.08))
                .padding(.top, 6)
        }
    }

    private func canHandleGlobalPlaybackShortcut() -> Bool {
        guard miniPlayer.canTogglePlayback else { return false }
        if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
            return false
        }
        return true
    }

    private var headerTitle: String {
        switch selection {
        case .dashboard, nil:
            return "Dashboard"
        case .library:
            return "Library"
        case .planner:
            return "Planner"
        case .analytics(.socialMedia):
            return "Social Media"
        case .analytics(.music):
            return "Music"
        case .analytics(.insights):
            return "Insights"
        case .notes:
            return "Notes"
        case .settings:
            return "Settings"
        }
    }
}

private struct MiniPlayerBarContainer: View {
    @ObservedObject var miniPlayer: LibraryMiniPlayerController

    var body: some View {
        if miniPlayer.asset != nil {
            LibraryMiniPlayerBar(miniPlayer: miniPlayer)
        }
    }
}

private struct GlobalPlaybackKeyboardMonitor: NSViewRepresentable {
    let canHandle: () -> Bool
    let onPlayPause: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(canHandle: canHandle, onPlayPause: onPlayPause)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.start()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.canHandle = canHandle
        context.coordinator.onPlayPause = onPlayPause
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        var canHandle: () -> Bool
        var onPlayPause: () -> Void
        private var monitor: Any?

        init(canHandle: @escaping () -> Bool, onPlayPause: @escaping () -> Void) {
            self.canHandle = canHandle
            self.onPlayPause = onPlayPause
        }

        func start() {
            stop()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.canHandle() else { return event }
                guard event.keyCode == 49 else { return event }
                self.onPlayPause()
                return nil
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
