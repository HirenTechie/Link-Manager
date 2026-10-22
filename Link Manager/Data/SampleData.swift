#if DEBUG
import CoreData
import UIKit

/// Debug builds only: launch with `-seedSampleLinks` to fill an empty library with the links
/// shown on the design canvas, so screens can be checked against it.
@MainActor
enum SampleData {
    static func seedIfRequested(context: NSManagedObjectContext) {
        guard CommandLine.arguments.contains("-seedSampleLinks") else { return }
        guard ((try? context.count(for: Content.fetchRequest())) ?? 1) == 0 else { return }

        let categories = CategoryStore(context: context).orderedCategories()
        func category(_ key: String) -> Category? { categories.first { $0.builtInKey == key } }
        let now = Date()
        // Hours stay inside today, so the Today section is the same at any time of day.
        let startOfToday = Calendar.current.startOfDay(for: now)
        func ago(hours: Double = 0, days: Double = 0) -> Date {
            let date = now.addingTimeInterval(-(hours * 3600 + days * 86400))
            return days == 0 ? max(date, startOfToday.addingTimeInterval(60)) : date
        }

        // (title, url, category key, age, favorite, note, picture color)
        let samples: [(String, String, String?, Date, Bool, String?, UIColor)] = [
            ("Morning stretch routine for back pain", "https://www.instagram.com/reel/C9xK2pLmQ7a", "social", ago(hours: 2), true, "Do this every morning before work", .systemBlue),
            ("Paneer tikka recipe", "https://www.youtube.com/watch?v=paneer1", "recipes", ago(hours: 5), true, nil, .systemOrange),
            ("Interesting thread on AI", "https://x.com/someone/status/1", nil, ago(hours: 6), false, nil, .systemGray3),
            ("7 hidden cafes in North Goa", "https://www.instagram.com/reel/goa7", "travel", ago(days: 1), false, nil, .systemGreen),
            ("How UPI works, explained", "https://x.com/explain/status/2", "news", ago(days: 1.1), false, nil, .systemPurple),
            ("Budget running shoes", "https://www.myntra.com/running-shoes", "shopping", ago(days: 1.2), false, nil, .systemTeal),
            ("SwiftUI layout tips", "https://developer.apple.com/swiftui/layout", "learning", ago(days: 3), true, nil, .systemYellow),
            ("Dal makhani in 30 minutes", "https://www.youtube.com/watch?v=dal2", "recipes", ago(days: 4), false, nil, .systemPink),
            ("Weekend trip to Lonavala", "https://www.instagram.com/p/lonavala", "travel", ago(days: 12), false, nil, .systemCyan),
        ]
        for (index, sample) in samples.enumerated() {
            guard let url = URL(string: sample.1),
                  let link = try? LinkSaver(context: context).save(
                      urls: [url], category: sample.2.flatMap(category), note: sample.5, favorite: sample.4, now: sample.3
                  ).first
            else { continue }
            link.title = sample.0
            link.creationDate = sample.3
            let image = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 160)).image { ctx in
                sample.6.withAlphaComponent(0.35).setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 160))
            }
            if let data = image.pngData() {
                link.thumbIconUrl = ThumbnailStore.save(data, name: "sample_\(index)")
            }
        }
        try? context.save()
    }
}
#endif
