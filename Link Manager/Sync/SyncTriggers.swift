import CoreData
import Network
import OSLog
import SwiftUI

/// Starts and stops sync with sign-in, and tells it when something changed: a save in the app,
/// coming back to the app (the Share Extension may have saved links), or the connection changing.
struct SyncTriggers: ViewModifier {
    @Environment(AccountSession.self) private var account
    @Environment(SyncEngine.self) private var sync
    @Environment(\.scenePhase) private var scenePhase
    @State private var pendingCheck: Task<Void, Never>?
    @State private var monitor = ConnectionMonitor()

    // `Self.Content` is SwiftUI's; plain `Content` would be the Core Data link entity.
    func body(content: Self.Content) -> some View {
        content
            .task(id: account.user?.id) {
                if let userID = account.user?.id {
                    await sync.start(userID: userID)
                } else {
                    sync.stop()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { _ in
                scheduleCheck()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { scheduleCheck() }
            }
            .onAppear {
                monitor.start { sync.connectionChanged(to: $0) }
            }
    }

    /// Waits a moment so a burst of saves becomes one sync.
    private func scheduleCheck() {
        pendingCheck?.cancel()
        pendingCheck = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await sync.localDidChange()
        }
    }
}

extension View {
    func syncTriggers() -> some View { modifier(SyncTriggers()) }
}

/// Online or offline, from the system's network path.
@MainActor
final class ConnectionMonitor {
    private let monitor = NWPathMonitor()
    nonisolated private static let log = Logger(subsystem: "com.hiren.LinkManager", category: "Sync")

    func start(onChange: @escaping @MainActor (SyncConnection) -> Void) {
        monitor.pathUpdateHandler = { path in
            Self.log.info("Network path: \(String(describing: path.status), privacy: .public)")
            let connection: SyncConnection = path.status == .satisfied ? .online : .offline
            Task { @MainActor in onChange(connection) }
        }
        monitor.start(queue: DispatchQueue(label: "com.hiren.LinkManager.connection"))
    }
}
