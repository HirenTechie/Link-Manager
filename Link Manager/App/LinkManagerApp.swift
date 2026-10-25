import CoreData
import GoogleSignIn
import SwiftUI

@main
struct LinkManagerApp: App {
    let persistenceController = PersistenceController.shared
    @State private var account: AccountSession

    init() {
        FirebaseAuthBackend.configure()
        _account = State(initialValue: AccountSession(backend: FirebaseAuthBackend()))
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
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
                .environment(account)
                .onOpenURL { url in GIDSignIn.sharedInstance.handle(url) }
        }
    }
}
