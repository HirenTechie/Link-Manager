import SwiftUI

extension View {
    /// Section titles in lists (Today, Nov 26, My categories): headline size in the label color.
    /// The founder found the "increased" prominence title too large next to the rows.
    func listSectionTitle() -> some View {
        font(.headline)
            .foregroundStyle(.primary)
            .textCase(nil)
    }
}
