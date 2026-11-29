import CoreData
import GoogleSignIn
import SwiftUI

@main
struct LinkManagerApp: App {
    let persistenceController = PersistenceController.shared
    @State private var account: AccountSession
    @State private var sync: SyncEngine
    @State private var lock = AppLock(authenticator: DeviceAuthenticator())

    init() {
        FirebaseAuthBackend.configure()
        _account = State(initialValue: AccountSession(backend: FirebaseAuthBackend(), profiles: FirestoreProfileStore()))
        _sync = State(initialValue: SyncEngine(local: LocalSyncStore(context: PersistenceController.shared.container.viewContext),
                                               remote: FirestoreSyncStore()))
        #if DEBUG
        SampleData.seedIfRequested(context: persistenceController.container.viewContext)
        #endif
    }

    @ViewBuilder
    private var content: some View {
        #if DEBUG
        if SharePreviewHost.isRequested {
            SharePreviewHost(context: persistenceController.container.viewContext)
        } else {
            RootTabView()
        }
        #else
        RootTabView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            // No splash screen: the launch screen (Info.plist) uses the same background as Home.
            content
                // No scroll bars anywhere (founder's call); this reaches every list, sheet and cover.
                .scrollIndicators(.hidden)
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
                .syncTriggers()
                .environment(account)
                .environment(sync)
                .environment(lock)
                .appLock(lock)
                .appAppearance()
                .onOpenURL { url in GIDSignIn.sharedInstance.handle(url) }
        }
    }
}
