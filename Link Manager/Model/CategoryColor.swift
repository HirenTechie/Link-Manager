import SwiftUI

/// The 12 colors a category can use (New category sheet). Stored by raw value in `Category.colorName`.
nonisolated enum CategoryColor: String, CaseIterable, Identifiable, Sendable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, gray

    static let fallback: CategoryColor = .blue

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .gray: .gray
        }
    }

    var displayName: String { rawValue.capitalized }

    /// The color for a new category: the one used least so far, so new categories look different.
    /// Ties go to the first color in the palette order.
    static func suggested(avoiding used: [CategoryColor]) -> CategoryColor {
        allCases.min { lhs, rhs in
            used.filter { $0 == lhs }.count < used.filter { $0 == rhs }.count
        } ?? fallback
    }
}

/// A category's color: one of the 12 palette colors, or any color from the color well, kept as
/// "#RRGGBB". Both live in `Category.colorName` as text, so sync needs no new field; an older
/// app that doesn't know a hex code shows the fallback blue.
nonisolated enum CategoryTint: Hashable, Sendable {
    case palette(CategoryColor)
    case custom(hex: String)

    init(stored: String?) {
        if let stored, let named = CategoryColor(rawValue: stored) {
            self = .palette(named)
        } else if let stored, Self.components(hex: stored) != nil {
            self = .custom(hex: stored.uppercased())
        } else {
            self = .palette(.fallback)
        }
    }

    /// What goes into `Category.colorName`.
    var stored: String {
        switch self {
        case .palette(let named): named.rawValue
        case .custom(let hex): hex
        }
    }

    var paletteColor: CategoryColor? {
        if case .palette(let named) = self { named } else { nil }
    }

    var color: Color {
        switch self {
        case .palette(let named): return named.color
        case .custom(let hex):
            guard let parts = Self.components(hex: hex) else { return CategoryColor.fallback.color }
            return Color(red: parts.red, green: parts.green, blue: parts.blue)
        }
    }

    /// "#RRGGBB" from 0...1 components. Wide-gamut picks can fall outside 0...1, so they're clamped.
    static func hex(red: Double, green: Double, blue: Double) -> String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    /// The 0...1 components of "#RRGGBB", or nil for anything else.
    static func components(hex: String) -> (red: Double, green: Double, blue: Double)? {
        guard hex.count == 7, hex.first == "#", let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}

/// SF Symbols offered in the New category sheet, in grid order.
nonisolated enum CategorySymbol {
    static let all: [String] = [
        "person.2.fill", "newspaper.fill", "fork.knife", "book.fill", "airplane", "bag.fill",
        "briefcase.fill", "tv.fill", "cross.case.fill", "dumbbell.fill", "music.note", "house.fill",
        "chevron.left.forwardslash.chevron.right", "heart.fill", "star.fill", "camera.fill", "car.fill", "leaf.fill",
    ]

    /// Used for categories made from old groups whose symbol isn't in the grid.
    static let fallback = "folder.fill"
}

/// Categories the app ships with. `seeded` ones are added on first launch; the rest only appear
/// under Suggested. A deleted built-in also returns to Suggested, matched by `key`.
nonisolated struct BuiltInCategory: Identifiable, Equatable, Sendable {
    let key: String
    let name: String
    let symbol: String
    let color: CategoryColor
    let seeded: Bool

    var id: String { key }

    static let all: [BuiltInCategory] = [
        .init(key: "social", name: "Social media", symbol: "person.2.fill", color: .orange, seeded: true),
        .init(key: "news", name: "News", symbol: "newspaper.fill", color: .blue, seeded: true),
        .init(key: "recipes", name: "Recipes", symbol: "fork.knife", color: .green, seeded: true),
        .init(key: "learning", name: "Learning", symbol: "book.fill", color: .purple, seeded: true),
        .init(key: "travel", name: "Travel", symbol: "airplane", color: .cyan, seeded: true),
        .init(key: "shopping", name: "Shopping", symbol: "bag.fill", color: .red, seeded: true),
        .init(key: "work", name: "Work", symbol: "briefcase.fill", color: .gray, seeded: true),
        .init(key: "entertainment", name: "Entertainment", symbol: "tv.fill", color: .pink, seeded: false),
        .init(key: "health", name: "Health", symbol: "cross.case.fill", color: .teal, seeded: false),
    ]

    static var seededOnFirstLaunch: [BuiltInCategory] { all.filter(\.seeded) }
}

extension Category {
    var tint: CategoryTint { CategoryTint(stored: colorName) }
    /// The palette color, or the fallback for a custom one (used to suggest a color for a new category).
    var categoryColor: CategoryColor { tint.paletteColor ?? .fallback }
    var symbol: String { symbolName ?? CategorySymbol.fallback }
    var displayName: String { name ?? "" }
    var linkCount: Int { contents?.count ?? 0 }
}
