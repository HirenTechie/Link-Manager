import LocalAuthentication
import Observation
import SwiftUI
import UIKit

/// How this iPhone proves it's you.
nonisolated enum LockMethod: Sendable {
    case faceID, touchID, opticID, passcode

    var name: String {
        switch self {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        case .passcode: "Passcode"
        }
    }

    var symbol: String {
        switch self {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        case .passcode: "lock"
        }
    }
}

/// Face ID or the passcode. `DeviceAuthenticator` in the app, a fake in tests.
@MainActor
protocol Authenticator: AnyObject {
    /// False when the iPhone has no passcode, so there's nothing to lock with.
    var isAvailable: Bool { get }
    var method: LockMethod { get }
    func authenticate(reason: String) async -> Bool
}

/// Lock with Face ID (canvas: Settings › General, and the Locked board).
///
/// When on, the app locks every time it goes to the background, so the app switcher never
/// shows your links, and asks for Face ID (or the passcode) when you come back.
@MainActor
@Observable
final class AppLock {
    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    private(set) var isUnlocking = false

    private let authenticator: Authenticator
    private let defaults: UserDefaults
    private static let key = "lock.enabled"

    init(authenticator: Authenticator, defaults: UserDefaults = .standard) {
        self.authenticator = authenticator
        self.defaults = defaults
        let enabled = defaults.bool(forKey: Self.key)
        isEnabled = enabled
        isLocked = enabled
    }

    var method: LockMethod { authenticator.method }
    var isAvailable: Bool { authenticator.isAvailable }

    /// Turning it on asks first, so nobody locks themselves out by mistake; turning it off asks
    /// too, so someone holding your unlocked phone can't switch it off.
    func setEnabled(_ isOn: Bool) async {
        guard isOn != isEnabled else { return }
        if isOn {
            guard authenticator.isAvailable,
                  await authenticator.authenticate(reason: "Turn on \(method.name) for Link Manager.") else { return }
        } else if authenticator.isAvailable {
            guard await authenticator.authenticate(reason: "Turn off \(method.name) for Link Manager.") else { return }
        }
        isEnabled = isOn
        defaults.set(isOn, forKey: Self.key)
        if !isOn { isLocked = false }
    }

    func appMovedToBackground() {
        if isEnabled { isLocked = true }
    }

    func unlock() async {
        guard isLocked, !isUnlocking else { return }
        isUnlocking = true
        defer { isUnlocking = false }
        if await authenticator.authenticate(reason: "Unlock Link Manager.") { isLocked = false }
    }
}

/// The real thing: Face ID, Touch ID or Optic ID, falling back to the passcode.
@MainActor
final class DeviceAuthenticator: Authenticator {
    var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    var method: LockMethod {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .passcode }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .passcode
        }
    }

    func authenticate(reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

// MARK: - Showing it

/// Locks on the way to the background and covers the whole app, sheets included, until unlocked.
struct AppLockCover: ViewModifier {
    let lock: AppLock
    @Environment(\.scenePhase) private var scenePhase
    @State private var cover = LockWindow()

    func body(content: Self.Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: lock.appMovedToBackground()
                case .active: if lock.isLocked { Task { await lock.unlock() } }
                default: break
                }
            }
            .onChange(of: lock.isLocked, initial: true) { _, isLocked in
                if isLocked { cover.show(lock) } else { cover.hide() }
            }
    }
}

extension View {
    func appLock(_ lock: AppLock) -> some View { modifier(AppLockCover(lock: lock)) }
}

/// A window above everything else, so the lock also covers open sheets.
@MainActor
private final class LockWindow {
    private var window: UIWindow?
    private weak var previousKeyWindow: UIWindow?

    func show(_ lock: AppLock) {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        previousKeyWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = AppAppearance.current.style
        window.rootViewController = UIHostingController(rootView: LockScreen().environment(lock))
        window.makeKeyAndVisible()
        self.window = window
    }

    func hide() {
        window?.isHidden = true
        window = nil
        previousKeyWindow?.makeKey()
    }
}

/// Canvas: Lock with Face ID · opening the app.
struct LockScreen: View {
    @Environment(AppLock.self) private var lock

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "link")
                .font(.system(size: 46, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 88, height: 88)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text("Link Manager is locked")
                .font(.title2.weight(.bold))
                .padding(.top, 20)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            Button {
                Task { await lock.unlock() }
            } label: {
                Label("Unlock with \(lock.method.name)", systemImage: lock.method.symbol)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .disabled(lock.isUnlocking)
            .padding(.top, 28)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private var message: String {
        switch lock.method {
        case .faceID, .opticID: "Look at your iPhone to open your links."
        case .touchID: "Touch the sensor to open your links."
        case .passcode: "Use your iPhone passcode to open your links."
        }
    }
}
