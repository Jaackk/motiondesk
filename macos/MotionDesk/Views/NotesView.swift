import SwiftUI

struct NotesView: View {
    @EnvironmentObject private var store: MotionDeskStore

    let project: Project

    @State private var draftContent = ""
    @State private var showSavedMessage = false
    @FocusState private var isFocused: Bool

    private var savedContent: String {
        store.primaryNote(for: project.id)?.content ?? ""
    }

    private var hasUnsavedChanges: Bool {
        draftContent != savedContent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Project Notes")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $draftContent)
                    .scrollContentBackground(.hidden)
                    .focused($isFocused)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .frame(minHeight: 260)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
                            )
                    )

                HStack {
                    Text("Tone, vibe, caption ideas, and project rules live here.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.55))

                    Spacer()

                    Button {
                        store.updateNote(projectID: project.id, content: draftContent)
                        isFocused = false
                        showSavedMessage = true

                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                            showSavedMessage = false
                        }
                    } label: {
                        Text(showSavedMessage ? "Saved" : "Save Notes")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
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
                }
            }
            .padding(18)
            .background(PanelBackground())
        }
        .onAppear {
            draftContent = savedContent
        }
        .onChange(of: project.id) { _, _ in
            draftContent = savedContent
            showSavedMessage = false
        }
    }
}
