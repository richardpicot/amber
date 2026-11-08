import Foundation

struct Photo: Hashable, Sendable {
    let id: String
    let date: Date?
    let width: Int
    let height: Int

    var accessibleTitle: String {
        guard let date else { return "Photo, date unknown" }
        return "Photo, \(date.formatted(date: .long, time: .omitted))"
    }
}

struct PhotoGroup: Sendable {
    let id: String
    let title: String
    let photos: [Photo]
}

enum Timescale: Int, CaseIterable {
    case years, months, all
    var title: String { ["Years", "Months", "All photos"][rawValue] }
}

enum PhotoGrouping {
    // Preserve the caller's chronology. Dictionary grouping never defines presentation order.
    static func groups(_ photos: [Photo], by component: Calendar.Component, calendar: Calendar = .current) -> [PhotoGroup] {
        var keys: [String] = []
        var members: [String: [Photo]] = [:]
        for photo in photos {
            let key: String
            if let date = photo.date {
                let parts = calendar.dateComponents([.year, .month], from: date)
                key = component == .year ? "\(parts.year!)" : "\(parts.year!)-\(parts.month!)"
            } else {
                key = "undated"
            }
            if members[key] == nil { keys.append(key) }
            members[key, default: []].append(photo)
        }
        return keys.map { key in
            let items = members[key]!
            let title: String
            if let date = items.first?.date {
                let formatter = DateFormatter()
                formatter.calendar = calendar
                formatter.setLocalizedDateFormatFromTemplate(component == .year ? "yyyy" : "MMMM yyyy")
                title = formatter.string(from: date)
            } else { title = "Undated" }
            return PhotoGroup(id: key, title: title, photos: items)
        }
    }

    /// A year reads from January to December. Every photo appears once, with at most six on a page.
    static func bookPages(_ newestFirst: [Photo]) -> [[Photo]] {
        let chronological = Array(newestFirst.reversed())
        return stride(from: 0, to: chronological.count, by: 6).map {
            Array(chronological[$0..<min($0 + 6, chronological.count)])
        }
    }
}
