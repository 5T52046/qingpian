import SwiftUI
import UIKit

enum AppAppearance: String, CaseIterable, Identifiable {
    static let storageKey = "appearance.mode"
    static let defaultValue: AppAppearance = .system

    case light
    case dark
    case system

    var id: Self { self }

    var title: String {
        switch self {
        case .light: "浅色"
        case .dark: "深色"
        case .system: "跟随系统"
        }
    }

    var systemImage: String {
        switch self {
        case .light: "sun.max"
        case .dark: "moon"
        case .system: "circle.lefthalf.filled"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}

enum AppColor {
    static let brandPrimary = Color(light: 0x08C562, dark: 0x3BE083)
    /// Fill for the floating brand action. Keeps the light-mode green in both
    /// appearances so the primary CTA reads the same; icons and text keep the
    /// adaptive `brandPrimary`.
    static let brandActionFill = Color(hex: 0x08C562)
    static let brandPressed = Color(light: 0x06A953, dark: 0x78EEA9)
    static let brandSoft = Color(light: 0xE8F8EF, dark: 0x113822)
    static let brandText = Color(light: 0x067A45, dark: 0x3BE083)
    static let brandInk = Color(hex: 0x07150D)
    static let mediaCanvas = Color(hex: 0x090B0F)
    /// The page canvas behind every screen: pure white in light mode and pure
    /// black in dark mode, so the background tracks the appearance setting.
    static let canvas = Color(light: 0xFFFFFF, dark: 0x000000)
    static let surfacePrimary = Color(light: 0xFFFFFF, dark: 0x15181D)
    static let surfaceSecondary = Color(light: 0xF9F9F9, dark: 0x1D2128)
    static let textPrimary = Color(light: 0x090B0F, dark: 0xF5F7FA)
    static let textSecondary = Color(light: 0x6B717B, dark: 0xA8AFBA)
    static let textTertiary = Color(light: 0x999FA8, dark: 0x727B88)
    static let iconStroke = Color(light: 0x333333, dark: 0xE5E8EC)
    static let divider = Color(light: 0xF4F6FA, dark: 0x2A2F37)
    static let keep = brandPrimary
    static let delete = Color(light: 0xFF0000, dark: 0xFF6B64)
    static let onDelete = Color(light: 0xFFFFFF, dark: 0x220806)
    static let warning = Color(light: 0xF4B400, dark: 0xFFD45A)
    static let info = Color(light: 0x2878FF, dark: 0x7AA6FF)
    static let video = Color(light: 0xFF0000, dark: 0xFF6B64)
    static let undo = Color(light: 0xF59E0B, dark: 0xFFB84D)
    static let forward = Color(light: 0x578CFF, dark: 0x7AA6FF)
    static let toolShadow = Color(light: 0xEBEBEB, dark: 0x05070A)
    static let similar = Color(light: 0xF59E0B, dark: 0xFFB84D)
    static let duplicate = Color(light: 0xEAB308, dark: 0xF5D34F)
    static let otherPhoto = Color(light: 0x6D4AFF, dark: 0xA78BFA)
}

enum AppType {
    static let display = Font.system(size: 34, weight: .bold, design: .rounded)
    static let pageTitle = Font.system(size: 32, weight: .bold)
    static let sectionTitle = Font.system(size: 22, weight: .bold)
    static let cardTitle = Font.system(size: 17, weight: .semibold)
    static let body = Font.system(size: 16, weight: .regular)
    static let bodyMedium = Font.system(size: 16, weight: .medium)
    static let button = Font.system(size: 16, weight: .medium)
    static let label = Font.system(size: 14, weight: .semibold)
    static let caption = Font.system(size: 12, weight: .medium)
    static let micro = Font.system(size: 11, weight: .semibold)
    static let metricXL = Font.system(size: 44, weight: .bold)
    static let metricM = Font.system(size: 24, weight: .bold)
}

enum AppSpacing {
    static let x1: CGFloat = 4
    static let x2: CGFloat = 8
    static let x3: CGFloat = 12
    static let x4: CGFloat = 16
    static let x5: CGFloat = 20
    static let x6: CGFloat = 24
    static let x8: CGFloat = 32
    static let x10: CGFloat = 40
    static let x12: CGFloat = 48
}

enum AppRadius {
    static let sm: CGFloat = 10
    static let md: CGFloat = 18
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let pill: CGFloat = 999
}

enum AppSize {
    static let pageInset: CGFloat = 20
    static let compactPageInset: CGFloat = 16
    static let maxContentWidth: CGFloat = 720
    static let minimumTouchTarget: CGFloat = 44
    static let primaryButtonHeight: CGFloat = 60
    static let listRowMinHeight: CGFloat = 56
    static let floatingTabBarHeight: CGFloat = 64
    static let floatingTabBarReservation: CGFloat = 76
    static let commandBarButtonSize: CGFloat = 60
    static let commandBarSpacing: CGFloat = 28
    /// Bottom gap of the floating command bar; matches the welcome CTA's
    /// 36 pt (34 pt home-indicator safe area + 2) so both screens align.
    static let commandBarBottomInset: CGFloat = 36
}

enum AppDuration {
    static let press = 0.16
    static let selection = 0.2
    static let cardExit = 0.24
    static let cardEntry = 0.32
}

/// Shared motion vocabulary so page-level transitions stay on the same family.
enum AppMotion {
    static let state = Animation.snappy(duration: 0.2)
    static let pageIn = Animation.spring(response: 0.42, dampingFraction: 0.9)
    static let pageOut = Animation.spring(
        response: 0.36,
        dampingFraction: 0.92
    )
    static let panelIn = Animation.easeOut(duration: 0.18)
    static let panelOut = Animation.easeIn(duration: 0.15)
    /// Hero open: fast start, long slow tail.
    static let heroIn = Animation.timingCurve(
        0.16, 1, 0.3, 1, duration: 0.28
    )
}

enum AppShadow {
    static let cardOpacity = 0.08
    static let cardRadius: CGFloat = 18
    static let cardY: CGFloat = 4
    static let floatingOpacity = 0.16
    static let floatingRadius: CGFloat = 60
    static let floatingY: CGFloat = 0
}

/// The two Liquid Glass materials Apple ships for custom controls.
enum AppGlassVariant {
    /// Blurs and adjusts the luminosity of whatever sits behind the control.
    /// Use it wherever the backdrop can get busy.
    case regular
    /// Highly translucent, so photos and video stay readable through it.
    /// Use it for controls that float above media.
    case clear
}

extension AppGlassVariant {
    var material: Glass {
        switch self {
        case .regular: .regular
        case .clear: .clear
        }
    }
}

/// Press feedback for custom Liquid Glass buttons.
///
/// The system's interactive glass is a black box, and its release bounce can
/// be cut off when the action immediately changes screens. This style drives
/// the press scale from the ButtonStyle's own `isPressed` state instead, so
/// every glass button animates identically. The spring matches the reference
/// feel for iOS 26 glass: quick, tight, with almost no secondary bounce.
struct LiquidGlassPressStyle<S: Shape>: ButtonStyle {
    var shape: S
    var variant: AppGlassVariant = .regular
    var tint: Color?
    var dimsBackdrop = false
    /// Scale reached while the finger is down.
    var scale: CGFloat = 0.8
    var disabledOpacity: Double = 1
    var glassID: String?
    var glassNamespace: Namespace.ID?

    func makeBody(configuration: Configuration) -> some View {
        PressSurface(
            configuration: configuration,
            shape: shape,
            variant: variant,
            tint: tint,
            dimsBackdrop: dimsBackdrop,
            scale: scale,
            disabledOpacity: disabledOpacity,
            glassID: glassID,
            glassNamespace: glassNamespace
        )
    }
}

/// Press down fast, then let one spring carry the return.
///
/// The release spring overshoots naturally instead of keyframing an explicit
/// peak, so the curve has continuous velocity and no visible stop.
private struct PressSurface<S: Shape>: View {
    let configuration: ButtonStyle.Configuration
    let shape: S
    let variant: AppGlassVariant
    let tint: Color?
    let dimsBackdrop: Bool
    let scale: CGFloat
    let disabledOpacity: Double
    let glassID: String?
    let glassNamespace: Namespace.ID?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scaleValue: CGFloat = 1

    var body: some View {
        configuration.label
            .appGlass(
                in: shape,
                variant: variant,
                tint: tint,
                interactive: false
            )
            .background {
                if dimsBackdrop {
                    shape.fill(.black.opacity(0.35))
                }
            }
            .modifier(
                OptionalGlassID(id: glassID, namespace: glassNamespace)
            )
            .scaleEffect(scaleValue)
            .opacity(isEnabled ? 1 : disabledOpacity)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed {
                    withAnimation(
                        .easeOut(duration: reduceMotion ? 0.12 : 0.08)
                    ) {
                        scaleValue = reduceMotion ? 0.97 : scale
                    }
                } else {
                    withAnimation(
                        reduceMotion
                            ? .easeOut(duration: 0.12)
                            : .spring(
                                response: 0.32,
                                dampingFraction: 0.42
                            )
                    ) {
                        scaleValue = 1
                    }
                }
            }
    }
}

private struct OptionalGlassID: ViewModifier {
    let id: String?
    let namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let id, let namespace {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
    }
}

extension View {
    /// Applies the system Liquid Glass material and nothing else.
    ///
    /// The material is never imitated with gradients, strokes or coloured
    /// glows: the platform draws its own highlights, refraction and shadow,
    /// and they adapt to Reduce Transparency, Increase Contrast and the
    /// person's Liquid Glass appearance setting.
    func appGlass<S: Shape>(
        in shape: S,
        variant: AppGlassVariant = .regular,
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        glassEffect(
            variant.material.tint(tint).interactive(interactive),
            in: shape
        )
    }
}

private extension Color {
    init(light: UInt, dark: UInt) {
        self.init(
            uiColor: UIColor { traits in
                UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
            }
        )
    }

    init(hex: UInt) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

private extension UIColor {
    convenience init(hex: UInt) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

struct AppBackground: View {
    var body: some View {
        AppColor.canvas
            .ignoresSafeArea()
    }
}

struct AppCard<Content: View>: View {
    var radius = AppRadius.lg
    var padding = AppSpacing.x5
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                AppColor.surfacePrimary,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(AppColor.divider, lineWidth: 1)
            }
            .shadow(
                color: .black.opacity(AppShadow.cardOpacity),
                radius: AppShadow.cardRadius,
                y: AppShadow.cardY
            )
    }
}

struct AppPageHeader: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.x2) {
            Text(title)
                .font(AppType.pageTitle)
                .foregroundStyle(AppColor.textPrimary)

            if let detail {
                Text(detail)
                    .font(AppType.body)
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AppSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(AppType.sectionTitle)
            .foregroundStyle(AppColor.textPrimary)
    }
}

enum AppButtonRole {
    case brand
    case danger
}

struct AppPrimaryButtonStyle: ButtonStyle {
    var role: AppButtonRole = .brand
    /// Overrides the role-based glass tint; used by the floating brand CTA.
    var tint: Color?
    /// Fixed-width brand actions opt out so their touch area stays put.
    var fillsWidth = true
    /// `1` keeps a disabled action at full contrast, used while it is loading.
    var disabledOpacity: Double = 0.45

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppType.button)
            .foregroundStyle(.white)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(height: AppSize.primaryButtonHeight)
            .appGlass(
                in: Capsule(),
                tint: tint ?? (role == .brand ? AppColor.brandPrimary : AppColor.delete)
            )
            .opacity(isEnabled ? 1 : disabledOpacity)
    }
}

/// Content-layer action: a plain filled capsule, never Liquid Glass.
///
/// Glass belongs to the floating control layer. Buttons that sit on opaque
/// content (sheet bodies, empty states) use a solid fill so the material
/// hierarchy stays readable.
struct AppContentPrimaryButtonStyle: ButtonStyle {
    var role: AppButtonRole = .brand

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppType.button)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: AppSize.primaryButtonHeight)
            .background(
                Capsule().fill(
                    role == .brand ? AppColor.brandPrimary : AppColor.delete
                )
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct AppFloatingDock<Content: View>: View {
    var spacing = AppSpacing.x1
    var interactive = true
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            dockSurface
        }
        .frame(maxWidth: AppSize.maxContentWidth)
    }

    @ViewBuilder
    private var dockSurface: some View {
        if reduceTransparency {
            dockContent
                .background(
                    AppColor.surfacePrimary,
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .stroke(AppColor.divider, lineWidth: 1)
                }
                .shadow(
                    color: .black.opacity(AppShadow.floatingOpacity),
                    radius: AppShadow.floatingRadius,
                    y: AppShadow.floatingY
                )
        } else {
            dockContent
                .glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: Capsule()
                )
        }
    }

    private var dockContent: some View {
        HStack(spacing: spacing) {
            content
        }
        .padding(6)
    }
}

struct FloatingTabBarReservation: View {
    var body: some View {
        Color.clear
            .frame(height: AppSize.floatingTabBarReservation)
            .accessibilityHidden(true)
    }
}

enum FloatingToolRole {
    case neutral
    case brand
    case undo
    case destructive
}

struct FloatingToolLabel: View {
    let systemImage: String
    var role: FloatingToolRole = .neutral
    var badgeCount = 0
    var isSelected = false

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .frame(width: AppSize.minimumTouchTarget, height: AppSize.minimumTouchTarget)
                .background(backgroundColor, in: Circle())

            if badgeCount > 0 {
                Text(badgeCount > 99 ? "99+" : "\(badgeCount)")
                    .font(AppType.micro)
                    .monospacedDigit()
                    .foregroundStyle(AppColor.onDelete)
                    .padding(.horizontal, AppSpacing.x1)
                    .frame(minWidth: 16, minHeight: 16)
                    .background(AppColor.delete, in: Capsule())
                    .offset(x: 4, y: -4)
                    .accessibilityHidden(true)
            }
        }
    }

    private var foregroundColor: Color {
        guard isEnabled else { return AppColor.textTertiary }

        switch role {
        case .neutral: return .primary
        case .brand: return AppColor.brandText
        case .undo: return AppColor.undo
        case .destructive: return AppColor.delete
        }
    }

    private var backgroundColor: Color {
        isSelected ? AppColor.brandSoft : .clear
    }
}

struct FloatingToolButton: View {
    let systemImage: String
    let accessibilityLabel: String
    var role: FloatingToolRole = .neutral
    var badgeCount = 0
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FloatingToolLabel(
                systemImage: systemImage,
                role: role,
                badgeCount: badgeCount,
                isSelected: isSelected
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

struct AppCircularToolBar<Content: View>: View {
    var spacing = AppSpacing.x2
    @ViewBuilder let content: Content

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) {
                content
            }
        }
        .frame(maxWidth: AppSize.maxContentWidth)
    }
}

struct CircularGlassToolLabel: View {
    let systemImage: String
    var role: FloatingToolRole = .neutral
    var badgeCount = 0
    var isSelected = false
    var size: CGFloat = AppSize.commandBarButtonSize
    var iconColor: Color?

    @Environment(\.isEnabled) private var isEnabled

    private var iconSize: CGFloat {
        size >= 60 ? 25 : 20
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            glyph

            if badgeCount > 0 {
                Text(badgeCount > 99 ? "99+" : "\(badgeCount)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 16, minHeight: 16)
                    .background(AppColor.delete, in: Capsule())
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size, alignment: .topTrailing)
    }

    private var glyph: some View {
        Image(systemName: systemImage)
            .font(.system(size: iconSize, weight: .regular))
            .foregroundStyle(iconColor ?? foregroundColor)
            .frame(width: size, height: size)
            .contentShape(Circle())
    }

    private var foregroundColor: Color {
        guard isEnabled else { return AppColor.textTertiary }

        switch role {
        case .neutral: return AppColor.textPrimary
        case .brand: return AppColor.brandPrimary
        case .undo: return AppColor.undo
        case .destructive: return AppColor.delete
        }
    }
}

struct CircularGlassToolButton: View {
    let systemImage: String
    let accessibilityLabel: String
    var role: FloatingToolRole = .neutral
    var badgeCount = 0
    var isSelected = false
    var size: CGFloat = AppSize.commandBarButtonSize
    var iconColor: Color?
    var variant: AppGlassVariant = .regular
    var selectionTint: Color? = AppColor.brandSoft
    var dimsBackdrop = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CircularGlassToolLabel(
                systemImage: systemImage,
                role: role,
                badgeCount: badgeCount,
                isSelected: isSelected,
                size: size,
                iconColor: iconColor
            )
        }
        .buttonStyle(
            LiquidGlassPressStyle(
                shape: Circle(),
                variant: variant,
                tint: isSelected ? selectionTint : nil,
                dimsBackdrop: dimsBackdrop,
                disabledOpacity: 0.45
            )
        )
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct AppBrandActionButton: View {
    let title: String
    var systemImage = "plus"
    var width: CGFloat?
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 22, height: 22)

                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(AppColor.brandPrimary)
                    } else {
                        Image(systemName: systemImage)
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(AppColor.brandPrimary)
                    }
                }

                Text(title)
                    .font(AppType.button)
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 20)
            .frame(width: width)
            .frame(height: AppSize.primaryButtonHeight)
        }
        .buttonStyle(
            LiquidGlassPressStyle(
                shape: Capsule(),
                tint: AppColor.brandActionFill
            )
        )
        .disabled(isLoading)
    }
}

/// Masks content that scrolls under a sheet header. The gradient uses the
/// sheet's own background so it reads white in light mode and black in dark
/// mode, fading out over 98 pt.
struct SheetTopScrim: View {
    var background: Color = AppColor.surfacePrimary

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: background, location: 0),
                .init(color: background, location: 0.48),
                .init(color: background.opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 98)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct SheetHeader: View {
    let title: String
    var titleAccessibilityLabel: String?
    var closeAccessibilityLabel = "关闭"
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .font(AppType.pageTitle)
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)
                .accessibilityLabel(titleAccessibilityLabel ?? title)

            Spacer(minLength: 0)

            CircularGlassToolButton(
                systemImage: "xmark",
                accessibilityLabel: closeAccessibilityLabel,
                size: 50,
                action: onClose
            )
        }
        .frame(height: 50)
        .padding(.horizontal, 24)
    }
}

struct AppLoadingState: View {
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(AppColor.brandSoft)
                    .frame(width: 90, height: 90)

                ProgressView()
                    .controlSize(.large)
                    .tint(AppColor.brandPrimary)
            }

            VStack(spacing: AppSpacing.x3) {
                Text(title)
                    .font(AppType.bodyMedium)
                    .foregroundStyle(AppColor.textSecondary)

                if let subtitle {
                    Text(subtitle)
                        .font(AppType.caption)
                        .foregroundStyle(AppColor.textTertiary)
                }
            }
            .padding(.top, 32)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.x8)
    }
}

struct AppEmptyStateBadge: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 36, weight: .regular))
            .foregroundStyle(AppColor.brandPrimary)
            .frame(width: 90, height: 90)
            .appGlass(
                in: Circle(),
                tint: AppColor.brandPrimary.opacity(0.10),
                interactive: false
            )
    }
}

struct AppEmptyState: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String?
    var onDarkBackground = false
    var action: (() -> Void)?
    /// Distance from the top safe-area edge, used by screens whose Figma
    /// layout pins the state instead of centering it. `nil` keeps centering.
    var topInset: CGFloat?

    private var titleColor: Color {
        onDarkBackground ? .white : AppColor.textPrimary
    }

    private var messageColor: Color {
        onDarkBackground ? Color.white.opacity(0.72) : AppColor.textSecondary
    }

    var body: some View {
        VStack(spacing: 0) {
            AppEmptyStateBadge(systemImage: systemImage)

            VStack(spacing: AppSpacing.x3) {
                Text(title)
                    .font(AppType.sectionTitle)
                    .foregroundStyle(titleColor)

                Text(message)
                    .font(AppType.body)
                    .foregroundStyle(messageColor)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 35)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(AppContentPrimaryButtonStyle())
                    .frame(maxWidth: 280)
                    .padding(.top, AppSpacing.x6)
            }
        }
        .padding(.horizontal, AppSpacing.x8)
        .padding(.top, topInset ?? 0)
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: topInset == nil ? .center : .top
        )
    }
}

struct SelectAllGlyph: View {
    var color: Color
    var size: CGFloat = 24

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            let lineWidth = 2 * scale
            let style = StrokeStyle(
                lineWidth: lineWidth,
                lineCap: .round,
                lineJoin: .round
            )

            var front = Path()
            front.addRoundedRect(
                in: CGRect(
                    x: 2.5 * scale,
                    y: 2.5 * scale,
                    width: 16 * scale,
                    height: 16 * scale
                ),
                cornerSize: CGSize(width: 3.4 * scale, height: 3.4 * scale)
            )
            context.stroke(front, with: .color(color), style: style)

            var back = Path()
            back.move(to: CGPoint(x: 22 * scale, y: 6.5 * scale))
            back.addLine(to: CGPoint(x: 22 * scale, y: 20.4 * scale))
            back.addQuadCurve(
                to: CGPoint(x: 20.4 * scale, y: 22 * scale),
                control: CGPoint(x: 22 * scale, y: 22 * scale)
            )
            back.addLine(to: CGPoint(x: 6.5 * scale, y: 22 * scale))
            context.stroke(back, with: .color(color), style: style)

            var check = Path()
            check.move(to: CGPoint(x: 6.5 * scale, y: 10.3 * scale))
            check.addLine(to: CGPoint(x: 9.5 * scale, y: 13 * scale))
            check.addLine(to: CGPoint(x: 14.5 * scale, y: 7.9 * scale))
            context.stroke(check, with: .color(color), style: style)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

struct RemoveMarkedGlyph: View {
    var color: Color
    var size: CGFloat = 24

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            let style = StrokeStyle(
                lineWidth: 2 * scale,
                lineCap: .round,
                lineJoin: .round
            )

            var outline = Path()
            outline.move(to: CGPoint(x: 20 * scale, y: 11.5 * scale))
            outline.addLine(to: CGPoint(x: 20 * scale, y: 7 * scale))
            outline.addLine(to: CGPoint(x: 15.5 * scale, y: 2 * scale))
            outline.addLine(to: CGPoint(x: 5 * scale, y: 2 * scale))
            outline.addQuadCurve(
                to: CGPoint(x: 4 * scale, y: 3 * scale),
                control: CGPoint(x: 4 * scale, y: 2 * scale)
            )
            outline.addLine(to: CGPoint(x: 4 * scale, y: 21 * scale))
            outline.addQuadCurve(
                to: CGPoint(x: 5 * scale, y: 22 * scale),
                control: CGPoint(x: 4 * scale, y: 22 * scale)
            )
            outline.addLine(to: CGPoint(x: 11 * scale, y: 22 * scale))
            context.stroke(outline, with: .color(color), style: style)

            var minus = Path()
            minus.move(to: CGPoint(x: 13 * scale, y: 17.5 * scale))
            minus.addLine(to: CGPoint(x: 20 * scale, y: 17.5 * scale))
            context.stroke(minus, with: .color(color), style: style)

            var fold = Path()
            fold.move(to: CGPoint(x: 15 * scale, y: 2 * scale))
            fold.addLine(to: CGPoint(x: 15 * scale, y: 7 * scale))
            fold.addLine(to: CGPoint(x: 20 * scale, y: 7 * scale))
            context.stroke(fold, with: .color(color), style: style)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Circular Liquid Glass button that accepts a custom vector glyph while
/// sharing the same surface treatment as the SF Symbol command buttons.
struct CircularGlassIconButton<Icon: View>: View {
    let accessibilityLabel: String
    var size: CGFloat = 50
    var isSelected = false
    var iconColor: Color?
    var variant: AppGlassVariant = .regular
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            iconContent
        }
        .buttonStyle(
            LiquidGlassPressStyle(
                shape: Circle(),
                variant: variant,
                tint: isSelected ? AppColor.brandSoft : nil
            )
        )
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var iconContent: some View {
        icon
            .foregroundStyle(iconColor ?? AppColor.textPrimary)
            .frame(width: size, height: size)
            .contentShape(Circle())
    }
}

/// Arc with a left-pointing arrowhead, matching the cleanup-command undo
/// button in Figma.
struct CleanupUndoGlyph: View {
    var color: Color
    var size: CGFloat = 20

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width / 20, canvasSize.height / 18)
            let style = StrokeStyle(
                lineWidth: 2 * scale,
                lineCap: .round,
                lineJoin: .round
            )

            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: (x + 1) * scale, y: (y + 1) * scale)
            }

            var arrowhead = Path()
            arrowhead.move(to: point(3.5, 0))
            arrowhead.addLine(to: point(0, 3))
            arrowhead.addLine(to: point(3.5, 6.5))
            context.stroke(arrowhead, with: .color(color), style: style)

            var arc = Path()
            arc.move(to: point(0, 3))
            arc.addLine(to: point(11.4969, 3))
            arc.addCurve(
                to: point(17.9952, 9.25),
                control1: point(14.9384, 3),
                control2: point(17.861, 5.8102)
            )
            arc.addCurve(
                to: point(11.4969, 16),
                control1: point(18.1369, 12.8848),
                control2: point(15.1335, 16)
            )
            arc.addLine(to: point(2.9992, 16))
            context.stroke(arc, with: .color(color), style: style)
        }
        .frame(width: size, height: size * 0.9)
        .accessibilityHidden(true)
    }
}

/// Chevron followed by a vertical end bar, matching the cleanup-command next
/// button in Figma.
struct CleanupNextGlyph: View {
    var color: Color
    var size: CGFloat = 18

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width / 16, canvasSize.height / 14)
            let style = StrokeStyle(
                lineWidth: 2 * scale,
                lineCap: .round,
                lineJoin: .round
            )

            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: (x + 1) * scale, y: (y + 1) * scale)
            }

            var chevron = Path()
            chevron.move(to: point(4, 0))
            chevron.addLine(to: point(10, 6))
            chevron.addLine(to: point(4, 12))
            context.stroke(chevron, with: .color(color), style: style)

            var bar = Path()
            bar.move(to: point(14, 0))
            bar.addLine(to: point(14, 12))
            context.stroke(bar, with: .color(color), style: style)
        }
        .frame(width: size, height: size * 0.875)
        .accessibilityHidden(true)
    }
}

/// Two stacked horizontal arrows used by the cleanup page to switch folders.
struct SwitchFolderGlyph: View {
    var color: Color
    var size: CGFloat = 24

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            let style = StrokeStyle(
                lineWidth: 2 * scale,
                lineCap: .round,
                lineJoin: .round
            )

            var topLine = Path()
            topLine.move(to: CGPoint(x: 21 * scale, y: 9.5 * scale))
            topLine.addLine(to: CGPoint(x: 3 * scale, y: 9.5 * scale))
            context.stroke(topLine, with: .color(color), style: style)

            var topArrow = Path()
            topArrow.move(to: CGPoint(x: 15 * scale, y: 3.5 * scale))
            topArrow.addLine(to: CGPoint(x: 21 * scale, y: 9.5 * scale))
            context.stroke(topArrow, with: .color(color), style: style)

            var bottomLine = Path()
            bottomLine.move(to: CGPoint(x: 3.4 * scale, y: 14.5 * scale))
            bottomLine.addLine(to: CGPoint(x: 21.4 * scale, y: 14.5 * scale))
            context.stroke(bottomLine, with: .color(color), style: style)

            var bottomArrow = Path()
            bottomArrow.move(to: CGPoint(x: 3.4 * scale, y: 14.5 * scale))
            bottomArrow.addLine(to: CGPoint(x: 9.4 * scale, y: 20.5 * scale))
            context.stroke(bottomArrow, with: .color(color), style: style)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Two rows with endpoint dots, matching the Figma folder-record delete glyph.
struct DeleteFolderRecordGlyph: View {
    var color: Color
    var size: CGFloat = 24

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            let style = StrokeStyle(
                lineWidth: 2 * scale,
                lineCap: .round,
                lineJoin: .round
            )

            var upperLine = Path()
            upperLine.move(to: CGPoint(x: 3 * scale, y: 5.5 * scale))
            upperLine.addLine(to: CGPoint(x: 16 * scale, y: 5.5 * scale))
            context.stroke(upperLine, with: .color(color), style: style)

            var upperDot = Path()
            upperDot.addEllipse(
                in: CGRect(
                    x: 16 * scale,
                    y: 3 * scale,
                    width: 5 * scale,
                    height: 5 * scale
                )
            )
            context.stroke(upperDot, with: .color(color), style: style)

            var lowerLine = Path()
            lowerLine.move(to: CGPoint(x: 8 * scale, y: 18.5 * scale))
            lowerLine.addLine(to: CGPoint(x: 21 * scale, y: 18.5 * scale))
            context.stroke(lowerLine, with: .color(color), style: style)

            var lowerDot = Path()
            lowerDot.addEllipse(
                in: CGRect(
                    x: 3 * scale,
                    y: 16 * scale,
                    width: 5 * scale,
                    height: 5 * scale
                )
            )
            context.stroke(lowerDot, with: .color(color), style: style)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
