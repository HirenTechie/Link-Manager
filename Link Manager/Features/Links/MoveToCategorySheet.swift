import CoreData
import SwiftUI

/// "Move to" for one link or a whole selection (canvas: Move to category).
struct MoveToCategorySheet: View {
    let links: [Content]
    var onMoved: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var selection: CategoryChoice?
    @State private var didLoad = false
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            CategoryChoiceList(selection: $selection)
                .navigationTitle("Move to")
                .navigationSubtitle(links.count == 1 ? "1 link" : "\(links.count) links")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .close) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Move", role: .confirm, action: move)
                            .disabled(selection == nil)
                    }
                }
                .alert("Couldn't move the links", isPresented: $saveFailed) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Try again in a moment.")
                }
        }
        .presentationDetents([.large])
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            // Preselect the current category when every link is in the same one.
            let current = Set(links.map { CategoryChoice($0.category) })
            if current.count == 1 { selection = current.first }
        }
    }

    private func move() {
        guard let selection else { return }
        do {
            try LinkStore(context: context).move(links, to: selection.category)
            onMoved()
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }
}
