import Foundation

struct Photo: Hashable, Sendable {
    let id: String
    let date: Date?
    let width: Int
    let height: Int
    /// Length in seconds for a video; `nil` for a still photo.
    var duration: TimeInterval? = nil
    /// A Live Photo: a still with a few seconds of motion around it.
    var isLive = false

    var isVideo: Bool { duration != nil }
    /// Videos and Live Photos can play a silent motion preview in the grid.
    var hasMotion: Bool { isVideo || isLive }

    /// A video's length in the iOS Photos format, such as "0:14" or "1:02:03". VoiceOver reads it as part
    /// of the photo's title; the grid marks videos with a play symbol instead.
    var durationText: String? {
        guard let duration else { return nil }
        let length = Duration.seconds(duration.rounded())
        return length.formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    var accessibleTitle: String {
        let kind = durationText.map { "Video, \($0)" } ?? (isLive ? "Live Photo" : "Photo")
        guard let date else { return "\(kind), date unknown" }
        return "\(kind), \(date.formatted(date: .long, time: .omitted))"
    }
}

/// An iOS Photos album that can be browsed instead of the whole library.
struct PhotoAlbum: Hashable, Sendable {
    let id: String
    let title: String
}

struct PhotoGroup: Sendable {
    let id: String
    let title: String
    let photos: [Photo]
}

enum Timescale: Int, CaseIterable {
    case years, months, all
    var title: String { ["Years", "Months", "All photos"][rawValue] }
    /// The symbol for each level in the menu.
    var symbol: String { ["square.stack.3d.up", "calendar", "square.grid.2x2"][rawValue] }
}

enum PhotoGrouping {
    // Preserve the caller's chronology. Dictionary grouping never defines presentation order.
    static func groups(_ photos: [Photo], by component: Calendar.Component, calendar: Calendar = .current) -> [PhotoGroup] {
        var keys: [String] = []
        var members: [String: [Photo]] = [:]
        // Photos come in date order, so each one almost always falls in the same year or month as the one before.
        // Checking that first saves a calendar calculation per photo, which adds up over a large library.
        var current: (span: DateInterval, key: String)?
        for photo in photos {
            let key: String
            if let date = photo.date {
                if let current, current.span.start <= date, date < current.span.end {
                    key = current.key
                } else {
                    let parts = calendar.dateComponents([.year, .month], from: date)
                    key = component == .year ? "\(parts.year!)" : "\(parts.year!)-\(parts.month!)"
                    current = calendar.dateInterval(of: component == .year ? .year : .month, for: date).map { ($0, key) }
                }
            } else {
                key = "undated"
            }
            if members[key] == nil { keys.append(key) }
            members[key, default: []].append(photo)
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.setLocalizedDateFormatFromTemplate(component == .year ? "yyyy" : "MMMM yyyy")
        return keys.map { key in
            let items = members[key]!
            let title = items.first?.date.map(formatter.string(from:)) ?? "Undated"
            return PhotoGroup(id: key, title: title, photos: items)
        }
    }
}
