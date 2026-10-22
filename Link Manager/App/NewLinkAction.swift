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
