import SwiftUI

/// The round colored icon used for a category everywhere (lists, pickers, headers).
struct CategoryIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .accessibilityHidden(true)
    }
}

extension CategoryIcon {
    init(category: Category, size: CGFloat = 30) {
        self.init(symbol: category.symbol, color: category.categoryColor.color, size: size)
    }

    /// The gray icon for links that have no category.
    static func unsorted(size: CGFloat = 30) -> CategoryIcon {
        CategoryIcon(symbol: "tray.fill", color: .gray, size: size)
    }
}
