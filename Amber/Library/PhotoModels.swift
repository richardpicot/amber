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
        // Rounded before choosing the format, so a video a fraction under the hour reads "1:00:00", not "60:00".
        let seconds = duration.rounded()
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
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
                    let parts = calendar.dateComponents([.era, .year, .month], from: date)
                    // Outside the Gregorian calendar a year number can come round again: the Japanese calendar
                    // starts from 1 with each era, so Reiwa 5 (2023) and Heisei 5 (1993) are different years. The
                    // era goes in the key there to keep them apart. Gregorian keys stay as they were, since each
                    // card's arrangement is picked from its key.
                    let gregorian = calendar.identifier == .gregorian || calendar.identifier == .iso8601
                    let year = gregorian ? "\(parts.year!)" : "\(parts.era!).\(parts.year!)"
                    key = component == .year ? year : "\(year)-\(parts.month!)"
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
