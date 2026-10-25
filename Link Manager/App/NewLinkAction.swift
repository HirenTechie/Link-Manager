import SwiftUI

/// Lets any screen open the New link sheet without knowing where it lives.
private struct PresentNewLinkKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var presentNewLink: () -> Void {
        get { self[PresentNewLinkKey.self] }
        set { self[PresentNewLinkKey.self] = newValue }
    }
}

/// Lets the Settings button on any tab open the one Settings sheet.
private struct PresentSettingsKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var presentSettings: () -> Void {
        get { self[PresentSettingsKey.self] }
        set { self[PresentSettingsKey.self] = newValue }
    }
}
