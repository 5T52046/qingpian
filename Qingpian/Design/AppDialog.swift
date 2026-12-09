import SwiftUI

struct AppDialogAction: Identifiable {
    enum Kind {
        case normal
        case destructive
        case cancel
    }

    let id = UUID()
    let title: String
    let kind: Kind
    let handler: () -> Void

    init(title: String, kind: Kind = .normal, handler: @escaping () -> Void) {
        self.title = title
        self.kind = kind
        self.handler = handler
    }
}

/// Centered app dialog with a fixed 300 pt width and content-driven height.
struct AppDialog: View {
    let title: String
    let message: String?
    let actions: [AppDialogAction]

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    if let message, !message.isEmpty {
                        Text(message)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(AppColor.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 20)

                Divider()
                    .overlay(AppColor.divider)

                ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                    if index > 0 {
                        Divider()
                            .overlay(AppColor.divider)
                    }

                    Button(action: action.handler) {
                        Text(action.title)
                            .font(
                                .system(
                                    size: 16,
                                    weight: action.kind == .destructive
                                        ? .semibold
                                        : .medium
                                )
                            )
                            .foregroundStyle(foreground(for: action.kind))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(AppDialogActionButtonStyle())
                }
            }
            .frame(width: 300)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.28), radius: 32, y: 14)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("app.dialog")
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func foreground(for kind: AppDialogAction.Kind) -> Color {
        switch kind {
        case .normal: AppColor.brandText
        case .destructive: AppColor.delete
        case .cancel: AppColor.textPrimary
        }
    }
}

private struct AppDialogActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? AppColor.surfaceSecondary.opacity(0.9)
                    : Color.clear
            )
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
