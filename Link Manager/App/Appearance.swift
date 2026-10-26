import SwiftUI
import UIKit

/// Settings › Appearance: follow the iPhone, or always light or dark.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    static var current: AppAppearance {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AppAppearance.init(rawValue:)) ?? .system
    }

    /// Set on the windows rather than with `preferredColorScheme`, so sheets, alerts and the lock
    /// screen follow it too, and "System" really goes back to following the iPhone.
    @MainActor
    func apply() {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

private struct AppearanceApplier: ViewModifier {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    func body(content: Self.Content) -> some View {
        content.onChange(of: appearance, initial: true) { _, value in value.apply() }
    }
}

extension View {
    /// Keeps every window in the chosen appearance.
    func appAppearance() -> some View { modifier(AppearanceApplier()) }
}
