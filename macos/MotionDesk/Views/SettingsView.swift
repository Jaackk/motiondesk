import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: MotionDeskStore

    let project: Project
    @State private var pendingRemoval: MotionDeskRemovalRequest?
    @State private var showRemoveCollectionsPrompt = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 10) {
                Text("Local-first shell")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Text("Motion Desk is currently storing local seed data and project state on this Mac only. This panel is ready for future preferences once the core workflow is fully wired.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.58))

                Text("Current project: \(project.name)")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.62))

                Button {
                    pendingRemoval = MotionDeskRemovalRequest(name: "all assets") {
                        showRemoveCollectionsPrompt = true
                    }
                } label: {
                    Text("Delete ALL Assets")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.red.opacity(0.22))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Color.red.opacity(0.28), lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PanelBackground())
        }
        .overlay {
            if let pendingRemoval {
                MotionDeskRemovalConfirmationDialog(
                    name: pendingRemoval.name,
                    onConfirm: {
                        let action = pendingRemoval.onConfirm
                        self.pendingRemoval = nil
                        action()
                    },
                    onCancel: {
                        self.pendingRemoval = nil
                    }
                )
            }

            if showRemoveCollectionsPrompt {
                MotionDeskSecondaryConfirmationDialog(
                    message: "Would you also like to remove all collections?",
                    primaryTitle: "Yes",
                    secondaryTitle: "No",
                    onPrimary: {
                        showRemoveCollectionsPrompt = false
                        store.deleteAllAssets(removeCollections: true)
                    },
                    onSecondary: {
                        showRemoveCollectionsPrompt = false
                        store.deleteAllAssets(removeCollections: false)
                    },
                    onCancel: {
                        showRemoveCollectionsPrompt = false
                    }
                )
            }
        }
    }
}

private struct MotionDeskSecondaryConfirmationDialog: View {
    let message: String
    let primaryTitle: String
    let secondaryTitle: String
    let onPrimary: () -> Void
    let onSecondary: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .onTapGesture {
                    onCancel()
                }

            VStack(alignment: .leading, spacing: 18) {
                Text(message)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Spacer()

                    Button(secondaryTitle) {
                        onSecondary()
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
                    .keyboardShortcut(.cancelAction)

                    Button(primaryTitle) {
                        onPrimary()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(MotionDeskTheme.accent)
                    )
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
            .frame(maxWidth: 420)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(MotionDeskTheme.panelFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    )
            )
            .shadow(color: Color.black.opacity(0.32), radius: 24, y: 16)
        }
    }
}
