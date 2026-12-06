import SwiftUI

enum MotionDeskTheme {
    static let accent = Color(red: 0.16, green: 0.39, blue: 0.94)
    static let success = Color(red: 0.18, green: 0.72, blue: 0.56)
    static let panelFill = Color(red: 0.08, green: 0.10, blue: 0.15)
    static let detailGradient = LinearGradient(
        colors: [
            Color(red: 0.04, green: 0.05, blue: 0.09),
            Color(red: 0.03, green: 0.04, blue: 0.08)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let sidebarGradient = LinearGradient(
        colors: [
            Color(red: 0.06, green: 0.09, blue: 0.18),
            Color(red: 0.04, green: 0.06, blue: 0.12)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    enum HoverWeight {
        case full
        case soft
        case minimal
    }

    static func hoverFill(_ weight: HoverWeight) -> Color {
        switch weight {
        case .full:
            return Color(red: 0.10, green: 0.12, blue: 0.18)
        case .soft:
            return Color(red: 0.09, green: 0.11, blue: 0.16)
        case .minimal:
            return Color.white.opacity(0.05)
        }
    }

    static func hoverBorder(_ weight: HoverWeight) -> Color {
        switch weight {
        case .full:
            return Color.white.opacity(0.14)
        case .soft:
            return Color.white.opacity(0.11)
        case .minimal:
            return Color.white.opacity(0.08)
        }
    }

    static func hoverHighlightOpacity(_ weight: HoverWeight) -> Double {
        switch weight {
        case .full:
            return 0.06
        case .soft:
            return 0.045
        case .minimal:
            return 0.035
        }
    }

    static func hoverShadow(_ weight: HoverWeight) -> Double {
        switch weight {
        case .full:
            return 0.22
        case .soft:
            return 0.18
        case .minimal:
            return 0.12
        }
    }
}

struct PanelBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(MotionDeskTheme.panelFill)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
    }
}

struct StatCard: View {
    let title: String
    let value: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.68))

            Text(value)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)

            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.56))
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .padding(18)
        .background(PanelBackground())
    }
}

struct FilterChip: View {
    let title: String
    var active: Bool = false

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(active ? .white : Color.white.opacity(0.75))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? MotionDeskTheme.accent : Color.white.opacity(0.06))
            )
    }
}

struct TagChip: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.75))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.05), lineWidth: 1)
                    )
            )
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(color.opacity(0.92)))
    }
}

struct MotionDeskRemovalRequest: Identifiable {
    let id = UUID()
    let name: String
    let onConfirm: () -> Void
}

struct MotionDeskRemovalConfirmationDialog: View {
    let name: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .onTapGesture {
                    onCancel()
                }

            VStack(alignment: .leading, spacing: 18) {
                Text("Are you sure you want to remove \"\(name)\"?")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Spacer()

                    Button("No") {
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
                    .keyboardShortcut(.cancelAction)

                    Button("Yes") {
                        onConfirm()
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
            .padding(22)
            .frame(width: 420, alignment: .topLeading)
            .background(PanelBackground())
        }
    }
}
