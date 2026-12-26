import Photos
import XCTest
@testable import Amber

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

    func testGroupingDoesNotDependOnDateOrder() {
        // Grouping checks each photo against the previous one's month first, which must not misplace a photo
        // whose date falls outside it, whichever way the dates run.
        let input = [photo("a", 2025, 12, 31), photo("b", 2026, 1, 1), photo("c", 2025, 12, 1), photo("d", 2026, 1, 31),
                     Photo(id: "e", date: nil, width: 1, height: 1), photo("f", 2025, 11, 30)]
        let months = PhotoGrouping.groups(input, by: .month, calendar: calendar)
        XCTAssertEqual(months.map(\.id), ["2025-12", "2026-1", "undated", "2025-11"])
        XCTAssertEqual(months.map { $0.photos.map(\.id) }, [["a", "c"], ["b", "d"], ["e"], ["f"]])
        let years = PhotoGrouping.groups(input, by: .year, calendar: calendar)
        XCTAssertEqual(years.map(\.id), ["2025", "2026", "undated"])
        XCTAssertEqual(years.map { $0.photos.map(\.id) }, [["a", "c", "f"], ["b", "d"], ["e"]])
    }

    func testYearsWithTheSameNumberInDifferentErasStayApart() {
        // The Japanese calendar counts years from 1 in each era: 2023 is Reiwa 5 and 1993 is Heisei 5.
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(secondsFromGMT: 0)!
        let input = [photo("a", 2023, 6), photo("b", 2021, 6), photo("c", 1993, 6)]
        let years = PhotoGrouping.groups(input, by: .year, calendar: japanese)
        XCTAssertEqual(years.map { $0.photos.map(\.id) }, [["a"], ["b"], ["c"]])
        XCTAssertEqual(Set(years.map(\.id)).count, 3)
        let months = PhotoGrouping.groups(input, by: .month, calendar: japanese)
        XCTAssertEqual(months.map { $0.photos.map(\.id) }, [["a"], ["b"], ["c"]])
    }

    func testAVideoJustUnderAnHourRoundsUpToTheHourFormat() {
        XCTAssertEqual(Photo(id: "v", date: nil, width: 1, height: 1, duration: 3599.6).durationText, "1:00:00")
        XCTAssertEqual(Photo(id: "v", date: nil, width: 1, height: 1, duration: 3599.4).durationText, "59:59")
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

    func testColumnsGrowWithWidth() {
        XCTAssertEqual(MasonryLayout.columns(for: 402), 2, "iPhone")
        XCTAssertEqual(MasonryLayout.columns(for: 834), 3, "Portrait iPad")
        XCTAssertEqual(MasonryLayout.columns(for: 1032), 3, "Portrait 13-inch iPad")
        XCTAssertEqual(MasonryLayout.columns(for: 1133), 4, "Landscape iPad mini")
    }

    func testMasonryPlacesEveryTileOnceWithoutOverlap() {
        // Widths for a small iPhone, a large iPhone, a portrait iPad (three columns) and a landscape iPad (four).
        for width: CGFloat in [320, 402, 834, 1194] {
            let columns = MasonryLayout.columns(for: width)
            for count in [0, 4, 7, 60] {
                // A repeating mix of landscape, square and portrait tiles.
                let ratios = (0..<count).map { [0.66, 1, 1.33, 1.6, 0.75][$0 % 5] as CGFloat }
                let frames = MasonryLayout.frames(ratios: ratios, width: width, columns: columns, spacing: 8)
                XCTAssertEqual(frames.count, count, "Every photo gets exactly one tile.")
                for (index, frame) in frames.enumerated() {
                    XCTAssertGreaterThanOrEqual(frame.minX, 0)
                    XCTAssertLessThanOrEqual(frame.maxX, width + 0.01, "Tiles stay within the screen width.")
                    XCTAssertEqual(frame.height, (frame.width * ratios[index]).rounded(), "Tiles keep their height ratio.")
                    for other in frames.dropFirst(index + 1) {
                        XCTAssertFalse(frame.intersects(other), "Tile \(index) overlaps another at width \(width).")
                    }
                }
                XCTAssertEqual(Set(frames.map(\.minX)).count, min(count, columns), "Tiles line up in \(columns) columns.")
            }
        }
    }

    func testOneToThreePhotosFillTheWidth() {
        for width: CGFloat in [320, 402, 834, 1194] {
            for ratios: [CGFloat] in [[0.75], [1.33], [0.75, 1.33], [1.6, 0.66], [0.75, 1, 1.33], [1.6, 0.66, 1.2]] {
                let frames = MasonryLayout.frames(ratios: ratios, width: width, columns: MasonryLayout.columns(for: width), spacing: 8)
                XCTAssertEqual(frames.count, ratios.count)
                for (index, frame) in frames.enumerated() {
                    XCTAssertGreaterThanOrEqual(frame.minX, 8)
                    XCTAssertLessThanOrEqual(frame.maxX, width - 8 + 0.01)
                    for other in frames.dropFirst(index + 1) { XCTAssertFalse(frame.intersects(other)) }
                }
                // Every row reaches both margins, so there's no ragged gap.
                for row in Dictionary(grouping: frames, by: \.minY).values {
                    XCTAssertEqual(row.map(\.minX).min(), 8)
                    XCTAssertEqual(row.map(\.maxX).max()!, width - 8, accuracy: 0.5)
                    XCTAssertEqual(Set(row.map(\.height)).count, 1, "Photos in a row share a height.")
                    XCTAssertLessThanOrEqual(row.map(\.width).max()! - row.map(\.width).min()!, 1, "Photos in a row are the same width.")
                }
            }
        }
        let pair = MasonryLayout.frames(ratios: [0.75, 1.33], width: 402, columns: 2, spacing: 8)
        XCTAssertEqual(pair[0].width, pair[1].width, accuracy: 1, "Two photos split the width evenly, whatever their shapes.")
    }

    func testMasonryFillsTheShortestColumnInOrder() {
        let frames = MasonryLayout.frames(ratios: [1.5, 1, 1, 1], width: 402, columns: 2, spacing: 8)
        // The first two sit side by side; the tall first tile leaves the right column shorter, so it gets the third.
        XCTAssertEqual(frames[0].minY, frames[1].minY)
        XCTAssertLessThan(frames[0].minX, frames[1].minX)
        XCTAssertEqual(frames[2].minX, frames[1].minX)
        XCTAssertEqual(frames[2].minY, frames[1].maxY + 8)
        // `layoutAttributesForElements(in:)` binary-searches on this: tiles are placed top-down.
        let many = MasonryLayout.frames(ratios: (0..<200).map { CGFloat(0.66 + Double($0 % 7) * 0.13) }, width: 402, columns: 2, spacing: 8)
        XCTAssertEqual(many.map(\.minY), many.map(\.minY).sorted(), "Tile tops never decrease in placement order.")
    }

    func testTileRatiosAreStableBoundedAndVaried() {
        let ids = (0..<50).map { "photo-\($0)/L0/001" }
        let ratios = ids.map { MasonryLayout.tileRatio(width: 3024, height: 4032, id: $0) }
        XCTAssertEqual(ratios, ids.map { MasonryLayout.tileRatio(width: 3024, height: 4032, id: $0) }, "A photo keeps its tile shape.")
        XCTAssertGreaterThanOrEqual(Set(ratios).count, 3, "Same-shaped photos still get varied heights, so rows don't line up.")
        for (width, height) in [(4000, 1000), (1000, 4000), (1, 1), (3024, 4032)] {
            let ratio = MasonryLayout.tileRatio(width: width, height: height, id: "any")
            XCTAssertTrue((0.66...1.6).contains(ratio), "\(width)×\(height) gave \(ratio).")
        }
        XCTAssertEqual(MasonryLayout.tileRatio(width: 0, height: 0, id: "broken"), 1, "Missing dimensions fall back to a square.")
    }

    func testBentoTemplatesFillTheCardWithoutOverlap() {
        let card = CGSize(width: 177, height: 177)
        for (count, options) in BentoLayout.templates {
            for template in options {
                XCTAssertEqual(template.count, count, "A \(count)-photo template holds \(count) photos.")
                // On the 6 × 6 grid, the tiles cover the whole card exactly once.
                XCTAssertEqual(template.reduce(0) { $0 + $1.width * $1.height }, 36, "Template \(template) leaves a gap or overlaps.")
                let frames = BentoLayout.frames(for: template, in: card, gap: 2)
                for (index, frame) in frames.enumerated() {
                    XCTAssertTrue(CGRect(origin: .zero, size: card).contains(frame))
                    XCTAssertGreaterThan(frame.width, 20)
                    for other in frames.dropFirst(index + 1) { XCTAssertFalse(frame.intersects(other)) }
                }
            }
        }
        XCTAssertEqual(BentoLayout.template(photoCount: 40, id: "2026").count, BentoLayout.maxTiles, "Big periods show the most photos a card holds.")
        XCTAssertEqual(BentoLayout.template(photoCount: 2, id: "2026"), BentoLayout.template(photoCount: 2, id: "2026"), "A card keeps its arrangement.")
    }

    func testBentoPicksACrossSectionOfThePeriod() {
        XCTAssertEqual(BentoLayout.crossSection(of: 100, count: 5), [10, 30, 50, 70, 90], "Picks come from across the period, not its first few photos.")
        XCTAssertEqual(BentoLayout.crossSection(of: 3, count: 5), [0, 1, 2], "Small periods show every photo.")
        XCTAssertEqual(BentoLayout.crossSection(of: 0, count: 5), [])
        let picks = BentoLayout.crossSection(of: 7, count: 5)
        XCTAssertEqual(Set(picks).count, picks.count, "No photo is shown twice.")
    }

    func testScreenshotsAndScreenRecordingsAreScreenCaptures() {
        XCTAssertTrue(PhotoLibrary.isScreenCapture(.photoScreenshot))
        XCTAssertTrue(PhotoLibrary.isScreenCapture(.videoScreenRecording))
        XCTAssertTrue(PhotoLibrary.isScreenCapture([.photoScreenshot, .photoHDR]), "Extra subtypes don't hide a screenshot.")
        XCTAssertFalse(PhotoLibrary.isScreenCapture([]))
        XCTAssertFalse(PhotoLibrary.isScreenCapture([.photoLive, .photoHDR, .photoPanorama]))
        XCTAssertFalse(PhotoLibrary.isScreenCapture([.videoHighFrameRate, .videoTimelapse]))
    }

    func testFreeTierKeepsTheNewestPhotosWhicheverWayTheyreSorted() {
        let newestFirst = (0..<60).map { photo("p\($0)", 2026, 1) }
        let free = FreeTier.free(newestFirst, oldestFirst: false)
        XCTAssertEqual(free.map(\.id), newestFirst.prefix(FreeTier.photoLimit).map(\.id))
        // Oldest on top, the newest photos are the last ones.
        let reversed = FreeTier.free(Array(newestFirst.reversed()), oldestFirst: true)
        XCTAssertEqual(reversed.map(\.id), free.reversed().map(\.id))
        // A small library is all free.
        XCTAssertEqual(FreeTier.free(Array(newestFirst.prefix(10)), oldestFirst: false).count, 10)
    }

    /// Oldest on top, the newest photos are at the end and are shown before the older ones have been read.
    func testGridBuiltFromTheEndKeepsItsLastTilesAsEarlierOnesAreAdded() {
        let ratios = (0..<400).map { [0.66, 1, 1.33, 1.6, 0.75, 1.15, 0.9][$0 % 7] as CGFloat }
        for width: CGFloat in [402, 834, 1194] {
            let columns = MasonryLayout.columns(for: width)
            let all = MasonryLayout.framesFromEnd(ratios: ratios, width: width, columns: columns, spacing: 8)
            XCTAssertEqual(all.count, ratios.count)
            XCTAssertEqual(all.map(\.maxY), all.map(\.maxY).sorted(), "Bottom edges come out in order, for finding the tiles on screen.")
            for (index, frame) in all.enumerated() {
                XCTAssertGreaterThanOrEqual(frame.minX, 0)
                XCTAssertLessThanOrEqual(frame.maxX, width + 0.01)
                XCTAssertGreaterThanOrEqual(frame.minY, 8)
                XCTAssertEqual(frame.height, (frame.width * ratios[index]).rounded(), "Tiles keep their height ratio.")
            }
            // The last 150 on their own, as when they're the first batch read, measured from the bottom edge.
            let tail = MasonryLayout.framesFromEnd(ratios: Array(ratios.suffix(150)), width: width, columns: columns, spacing: 8)
            let allBottom = all.map(\.maxY).max()!, tailBottom = tail.map(\.maxY).max()!
            for (frame, whole) in zip(tail, all.suffix(150)) {
                XCTAssertEqual(frame.minX, whole.minX, accuracy: 0.01)
                XCTAssertEqual(tailBottom - frame.maxY, allBottom - whole.maxY, accuracy: 0.01, "A tile keeps its distance from the bottom.")
            }
            XCTAssertEqual(all.last!.maxX, width - 8, accuracy: 0.01, "The newest photo sits bottom right.")
            XCTAssertEqual(MasonryLayout.columnEnds(all).count, columns)
            XCTAssertTrue(MasonryLayout.columnEnds(all).contains(ratios.count - 1), "The newest photo ends its column.")
        }
        // A few photos keep their composed layout.
        XCTAssertEqual(MasonryLayout.framesFromEnd(ratios: [1, 1.2, 0.8], width: 402, columns: 2, spacing: 8),
                       MasonryLayout.frames(ratios: [1, 1.2, 0.8], width: 402, columns: 2, spacing: 8))
    }

    func testTheLastTileInEachColumnEndsIt() {
        let frames = MasonryLayout.frames(ratios: [1, 1.5, 1, 1, 1.2, 0.8], width: 390, columns: 2, spacing: 8)
        let ends = MasonryLayout.columnEnds(frames)
        XCTAssertEqual(ends.count, 2)
        for index in ends {
            XCTAssertFalse(frames.indices.contains { $0 > index && frames[$0].minX == frames[index].minX }, "Nothing sits below a column's end.")
        }
    }
}
