import XCTest
@testable import Flipbook

final class PhotoOrganizationTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private func photo(_ id: String, _ year: Int, _ month: Int, _ day: Int = 1) -> Photo {
        Photo(id: id, date: calendar.date(from: DateComponents(year: year, month: month, day: day)), width: 1600, height: 1200)
    }

    func testYearAndMonthBoundariesPreserveChronologyAndUnknownDates() {
        let input = [photo("a", 2026, 1), photo("b", 2025, 12, 31), photo("c", 2025, 12, 1), photo("d", 2025, 1), Photo(id: "e", date: nil, width: 1, height: 1)]
        let years = PhotoGrouping.groups(input, by: .year, calendar: calendar)
        XCTAssertEqual(years.map(\.id), ["2026", "2025", "undated"])
        XCTAssertEqual(years[1].photos.map(\.id), ["b", "c", "d"])
        let months = PhotoGrouping.groups(input, by: .month, calendar: calendar)
        XCTAssertEqual(months.map(\.id), ["2026-1", "2025-12", "2025-1", "undated"])
        XCTAssertEqual(months.flatMap(\.photos), input)
    }

    func testEveryPhotoAppearsExactlyOnceInChronologicalBooks() {
        for count in [0, 1, 5, 6, 7, 12, 13, 1001] {
            let input = (0..<count).map { Photo(id: "\($0)", date: nil, width: 1, height: 1) }
            let pages = PhotoGrouping.bookPages(input)
            XCTAssertEqual(pages.flatMap { $0 }.map(\.id), input.reversed().map(\.id))
            XCTAssertTrue(pages.allSatisfy { (1...6).contains($0.count) })
            XCTAssertEqual(pages.count, (count + 5) / 6)
        }
    }

    func testVideoDurationsMatchPhotosFormat() {
        func text(_ seconds: TimeInterval?) -> String? {
            Photo(id: "v", date: nil, width: 1, height: 1, duration: seconds).durationText
        }
        XCTAssertNil(text(nil), "Still photos have no duration.")
        XCTAssertEqual(text(9.4), "0:09")
        XCTAssertEqual(text(13.6), "0:14", "Durations round to the nearest second.")
        XCTAssertEqual(text(65), "1:05")
        XCTAssertEqual(text(3723), "1:02:03", "An hour or more shows hours.")
    }

    func testCollagesFitSmallPhonesAndIPadsWithoutOverlap() {
        for size in [CGSize(width: 220, height: 310), CGSize(width: 310, height: 480), CGSize(width: 590, height: 780)] {
            let area = CGRect(origin: CGPoint(x: 20, y: 58), size: size)
            for count in 1...6 {
                for alternate in [false, true] {
                    let frames = BookPageController.frames(count: count, in: area, alternate: alternate)
                    XCTAssertEqual(frames.count, count)
                    for (index, frame) in frames.enumerated() {
                        XCTAssertTrue(area.insetBy(dx: -0.01, dy: -0.01).contains(frame))
                        XCTAssertGreaterThan(frame.width, 44)
                        XCTAssertGreaterThan(frame.height, 44)
                        for other in frames.dropFirst(index + 1) { XCTAssertFalse(frame.intersects(other)) }
                    }
                }
            }
        }
    }
}
