import CoreData
import SwiftUI

@main
struct LinkManagerApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            // No splash screen: the launch screen (Info.plist) uses the same background as Home.
            RootTabView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
