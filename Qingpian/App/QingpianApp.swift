import AVFoundation
import Combine
import LocalAuthentication
import SwiftUI
import UIKit

@MainActor
final class StatusBarStyleModel: ObservableObject {
    static let shared = StatusBarStyleModel()

    /// 后进先出：最后一个声明的视图说了算。
    ///
    /// 状态栏只有一个，但同一时刻可能有好几层视图叠着（网格 → 清理页 → 预览）。
    /// 让每一层自己声明、退场时撤销，层级关系就由这个数组表达，而不是靠各页面
    /// 去猜「现在该轮到谁」。这样也不会因为某一层漏写 onDisappear 就留下陈旧值。
    private var claims: [(id: UUID, style: UIStatusBarStyle)] = []

    /// 没有任何视图声明时的兜底。`RootView` 按自己的外观设置它。
    ///
    /// 不用 `.default`：它是跟着 UIKit trait collection 走的，而本 App 的外观是
    /// 用 SwiftUI 的 `.environment(\.colorScheme)` 应用的，UIKit 看不见。
    private var fallback: UIStatusBarStyle = .darkContent

    /// 只由 `apply()` 写。订阅方通过 `$style` 拿到变化。
    @Published private(set) var style: UIStatusBarStyle = .darkContent

    /// 隐藏状态也用同一种“后进先出”声明：任何一层只要还有 claim 就隐藏。
    private var hiddenClaims: Set<UUID> = []
    @Published private(set) var isHidden = false

    /// 设置页的「隐藏状态栏」偏好；与临时 claim 分开，重启后保留。
    @Published private(set) var hideForPreference: Bool

    private init() {
        hideForPreference = UserDefaults.standard.bool(
            forKey: "settings.hideStatusBar"
        )
    }

    func setHideForPreference(_ hide: Bool) {
        guard hideForPreference != hide else { return }
        hideForPreference = hide
        UserDefaults.standard.set(hide, forKey: "settings.hideStatusBar")
    }

    func claimHidden(_ hidden: Bool, for id: UUID) {
        if hidden {
            hiddenClaims.insert(id)
        } else {
            hiddenClaims.remove(id)
        }
        let next = !hiddenClaims.isEmpty
        if isHidden != next {
            isHidden = next
        }
    }

    /// 声明（或重新声明）自己这一层。同一个 id 重复声明会移到最顶层。
    func claim(style: UIStatusBarStyle, for id: UUID) {
        claims.removeAll { $0.id == id }
        claims.append((id, style))
        apply()
    }

    /// 只改值，不改变自己所在的层级。滚动、翻页这类高频更新走这里，
    /// 否则每一帧都会把自己顶到最上面。
    func setStyle(_ style: UIStatusBarStyle, for id: UUID) {
        guard let index = claims.firstIndex(where: { $0.id == id }) else {
            claim(style: style, for: id)
            return
        }
        guard claims[index].style != style else { return }
        claims[index].style = style
        apply()
    }

    func release(_ id: UUID) {
        guard claims.contains(where: { $0.id == id }) else { return }
        claims.removeAll { $0.id == id }
        apply()
    }

    func setFallback(_ style: UIStatusBarStyle) {
        guard fallback != style else { return }
        fallback = style
        apply()
    }

    private func apply() {
        let next = claims.last?.style ?? fallback
        guard next != style else { return }
        style = next
    }
}

final class StatusBarHostingController<Content: View>: UIHostingController<Content> {
    private var cancellable: AnyCancellable?
    override var preferredStatusBarStyle: UIStatusBarStyle {
        StatusBarStyleModel.shared.style
    }
    override var prefersStatusBarHidden: Bool {
        StatusBarStyleModel.shared.isHidden
            || StatusBarStyleModel.shared.hideForPreference
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        cancellable = StatusBarStyleModel.shared.$style
            .combineLatest(
                StatusBarStyleModel.shared.$isHidden,
                StatusBarStyleModel.shared.$hideForPreference
            )
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.setNeedsStatusBarAppearanceUpdate() }
            }
    }
}

final class StatusBarContainerController: UIViewController {
    private let host: UIViewController
    private var cancellable: AnyCancellable?
    init(host: UIViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var preferredStatusBarStyle: UIStatusBarStyle {
        StatusBarStyleModel.shared.style
    }
    override var prefersStatusBarHidden: Bool {
        StatusBarStyleModel.shared.isHidden
            || StatusBarStyleModel.shared.hideForPreference
    }
    override var childForStatusBarStyle: UIViewController? { nil }
    override var childForStatusBarHidden: UIViewController? { nil }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        cancellable = StatusBarStyleModel.shared.$style
            .combineLatest(
                StatusBarStyleModel.shared.$isHidden,
                StatusBarStyleModel.shared.$hideForPreference
            )
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.setNeedsStatusBarAppearanceUpdate() }
            }
    }
}

/// 声明本层视图该用哪种状态栏样式，退场时自动撤销。
///
/// `id` 放在 `@State` 里，所以同一个视图的多次 body 求值共用一条声明；
/// 视图销毁时 `onDisappear` 撤销它。
private struct StatusBarStyleClaim: ViewModifier {
    let style: UIStatusBarStyle
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                StatusBarStyleModel.shared.claim(style: style, for: id)
            }
            .onDisappear {
                StatusBarStyleModel.shared.release(id)
            }
            .onChange(of: style) { _, newStyle in
                StatusBarStyleModel.shared.setStyle(newStyle, for: id)
            }
    }
}

extension View {
    func statusBarStyleClaim(_ style: UIStatusBarStyle) -> some View {
        modifier(StatusBarStyleClaim(style: style))
    }
}

/// Session-scoped mute preference shared by every player. Pressing volume
/// up clears it app-wide; relaunching starts muted again.
@MainActor
final class PlaybackMuteModel: ObservableObject {
    static let shared = PlaybackMuteModel()

    @Published private(set) var isMuted = true

    private init() {}

    func setMuted(_ muted: Bool) {
        guard muted != isMuted else { return }
        isMuted = muted
    }

    func toggle() {
        isMuted.toggle()
    }
}

extension Notification.Name {
    /// Muted players listen for this and re-apply `isMuted` + `volume = 0`.
    static let mutedPlaybackShouldReassert =
        Notification.Name("qingpian.mutedPlaybackShouldReassert")
    /// The hardware volume went up. The focused video uses this to unmute
    /// itself, matching the system player's behavior.
    static let systemOutputVolumeIncreased =
        Notification.Name("qingpian.systemOutputVolumeIncreased")
}

@MainActor
final class AudioSessionController {
    static let shared = AudioSessionController()

    private let session = AVAudioSession.sharedInstance()
    private var audibleOwners: Set<String> = []
    private var isExclusive = false
    private var pendingExclusive: Bool?
    private var isSyncing = false
    private var volumeObservation: NSKeyValueObservation?
    private var routeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?

    private init() {
        // A hardware volume press can make the system resume audio for an
        // otherwise muted player. Re-assert silence on volume/route changes.
        volumeObservation = session.observe(
            \.outputVolume,
            options: [.new, .old]
        ) { _, change in
            let old = change.oldValue ?? 0
            let new = change.newValue ?? 0
            Task { @MainActor in
                if new > old {
                    NotificationCenter.default.post(
                        name: .systemOutputVolumeIncreased,
                        object: nil
                    )
                }
                NotificationCenter.default.post(
                    name: .mutedPlaybackShouldReassert,
                    object: nil
                )
            }
        }
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { _ in
            NotificationCenter.default.post(
                name: .mutedPlaybackShouldReassert,
                object: nil
            )
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { _ in
            NotificationCenter.default.post(
                name: .mutedPlaybackShouldReassert,
                object: nil
            )
        }
    }

    /// Muted autoplay and thumbnail browsing must not interrupt other apps.
    func configureForMutedPlayback() {
        guard !isExclusive else { return }
        do {
            try session.setCategory(
                .ambient,
                mode: .default,
                options: [.mixWithOthers]
            )
        } catch {
            log("configure failed: \(error)")
        }
    }

    /// Views call this with a stable owner. Audible playback is exclusive and
    /// interrupts other audio; going back to muted/finished restores mixing.
    func setAudible(_ audible: Bool, owner: String) {
        if audible {
            audibleOwners.insert(owner)
        } else {
            audibleOwners.remove(owner)
        }

        pendingExclusive = !audibleOwners.isEmpty
        guard !isSyncing else { return }
        isSyncing = true
        Task { [weak self] in
            await self?.drainCategoryChanges()
        }
    }

    private func drainCategoryChanges() async {
        while let desired = pendingExclusive {
            pendingExclusive = nil
            await syncCategory(needsExclusive: desired)
        }
        isSyncing = false
    }

    private func syncCategory(needsExclusive: Bool) async {
        guard needsExclusive != isExclusive else { return }

        do {
            if needsExclusive {
                try session.setCategory(
                    .playback,
                    mode: .moviePlayback,
                    options: []
                )
                _ = try await session.activate(options: [])
                isExclusive = true
            } else {
                try session.setCategory(
                    .ambient,
                    mode: .default,
                    options: [.mixWithOthers]
                )
                // Do not notify other apps to resume; the user explicitly
                // does not want automatic audio resumption.
                _ = try await session.deactivate(options: [])
                isExclusive = false
            }
        } catch {
            log("category switch failed: \(error)")
        }
    }

    private func log(_ message: String) {
        #if DEBUG
        FileHandle.standardError.write(
            Data("QINGPIAN audio session \(message)\n".utf8)
        )
        #endif
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--reset-gallery-density") {
            UserDefaults.standard.set("standard", forKey: "gallery.density")
        }
        #endif
        AudioSessionController.shared.configureForMutedPlayback()
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var lockWindow: UIWindow?
    private var lockObservation: AnyCancellable?
    private let lockStatusBarClaimID = UUID()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let host = StatusBarHostingController(rootView: RootView())
        let container = StatusBarContainerController(host: host)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = container
        window.makeKeyAndVisible()
        self.window = window

        lockObservation = AppLockController.shared.$isLocked
            .receive(on: RunLoop.main)
            .sink { [weak self] locked in
                self?.setLockVisible(locked)
            }
        AppLockController.shared.refreshForActive()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        AppLockController.shared.lockForPrivacy()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        AppLockController.shared.refreshForActive()
    }

    private func setLockVisible(_ visible: Bool) {
        guard let windowScene = window?.windowScene else { return }

        if visible {
            if lockWindow == nil {
                let lock = UIWindow(windowScene: windowScene)
                lock.windowLevel = .alert + 1
                lock.overrideUserInterfaceStyle = .dark
                lock.rootViewController = UIHostingController(
                    rootView: LockScreenView()
                )
                lock.isHidden = false
                lockWindow = lock
            }
            lockWindow?.isHidden = false
            StatusBarStyleModel.shared.claim(
                style: .lightContent,
                for: lockStatusBarClaimID
            )
        } else {
            lockWindow?.isHidden = true
            lockWindow = nil
            StatusBarStyleModel.shared.release(lockStatusBarClaimID)
        }
    }
}

@MainActor
final class CommandBarStyleModel: ObservableObject {
    static let shared = CommandBarStyleModel()

    @Published var leftIsWhite = false
    @Published var rightIsWhite = false

    private init() {}
}

// MARK: - App lock

enum LockPolicy {
    static func shouldLock(
        isEnabled: Bool,
        lastUnlock: Date?,
        graceMinutes: Int,
        now: Date = Date()
    ) -> Bool {
        guard isEnabled else { return false }
        guard let lastUnlock else { return true }
        let grace = TimeInterval(max(graceMinutes, 0) * 60)
        return now.timeIntervalSince(lastUnlock) >= grace
    }
}

@MainActor
final class AppLockController: ObservableObject {
    static let shared = AppLockController()

    private enum Keys {
        static let enabled = "appLock.enabled"
        static let graceMinutes = "appLock.graceMinutes"
        static let lastUnlock = "appLock.lastUnlockAt"
    }

    @Published private(set) var isEnabled: Bool
    @Published private(set) var graceMinutes: Int
    @Published private(set) var isLocked = false
    @Published private(set) var isAuthenticating = false
    @Published var errorMessage: String?

    let graceOptions = [15, 30, 45, 60]

    private var lastUnlockAt: Date?
    private var authContext: LAContext?

    private init() {
        let defaults = UserDefaults.standard
        isEnabled = defaults.bool(forKey: Keys.enabled)
        let stored = defaults.integer(forKey: Keys.graceMinutes)
        graceMinutes = [15, 30, 45, 60].contains(stored) ? stored : 30
        lastUnlockAt = defaults.object(forKey: Keys.lastUnlock) as? Date
    }

    func refreshForActive() {
        guard isEnabled else {
            isLocked = false
            return
        }
        if LockPolicy.shouldLock(
            isEnabled: true,
            lastUnlock: lastUnlockAt,
            graceMinutes: graceMinutes
        ) {
            isLocked = true
            authenticate()
        } else {
            isLocked = false
        }
    }

    func lockForPrivacy() {
        guard isEnabled else { return }
        isLocked = true
    }

    func authenticate() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        errorMessage = nil

        let context = LAContext()
        context.localizedCancelTitle = "取消"
        authContext = context

        var authError: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthentication,
            error: &authError
        ) else {
            isAuthenticating = false
            errorMessage = "此设备无法使用面容或密码解锁"
            return
        }

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "解锁清片，查看你的照片"
        ) { [weak self] success, error in
            Task { @MainActor in
                guard let self else { return }
                self.isAuthenticating = false
                self.authContext = nil
                if success {
                    self.recordUnlock()
                } else {
                    self.errorMessage = error?.localizedDescription ?? "解锁失败"
                }
            }
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }

        guard enabled else {
            isEnabled = false
            isLocked = false
            UserDefaults.standard.set(false, forKey: Keys.enabled)
            return
        }

        let context = LAContext()
        context.localizedCancelTitle = "取消"
        var authError: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthentication,
            error: &authError
        ) else {
            errorMessage = "此设备无法使用面容或密码"
            return
        }

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "开启面容解锁"
        ) { [weak self] success, error in
            Task { @MainActor in
                guard let self else { return }
                guard success else {
                    self.errorMessage = error?.localizedDescription
                        ?? "验证失败，未开启面容解锁"
                    return
                }
                self.isEnabled = true
                UserDefaults.standard.set(true, forKey: Keys.enabled)
                self.recordUnlock()
            }
        }
    }

    func setGraceMinutes(_ minutes: Int) {
        guard graceOptions.contains(minutes) else { return }
        graceMinutes = minutes
        UserDefaults.standard.set(minutes, forKey: Keys.graceMinutes)
    }

    private func recordUnlock() {
        let now = Date()
        lastUnlockAt = now
        isLocked = false
        UserDefaults.standard.set(now, forKey: Keys.lastUnlock)
    }
}

struct LockScreenView: View {
    @ObservedObject var controller = AppLockController.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 42, weight: .regular))
                    .foregroundStyle(.white)

                Text("清片已锁定")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)

                Text("使用面容 ID 或设备密码解锁")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.white.opacity(0.7))

                if let error = controller.errorMessage {
                    Text(error)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.red.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }

                Button {
                    controller.authenticate()
                } label: {
                    Text("解锁")
                        .font(AppType.button)
                        .foregroundStyle(.white)
                        .frame(width: 200, height: 60)
                }
                .buttonStyle(
                    LiquidGlassPressStyle(
                        shape: Capsule(),
                        tint: AppColor.brandPrimary
                    )
                )
                .disabled(controller.isAuthenticating)
                .padding(.top, 12)
            }
            .padding(32)
        }
    }
}
