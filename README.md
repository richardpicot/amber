# Flipbook

A native, view-only photo browser for little hands. Built with Swift, UIKit and PhotoKit. No third-party dependencies or server.

## Run

Open `Flipbook.xcodeproj`, select the **Flipbook** scheme and an iPhone simulator, then Run. Requires Xcode 26 or later and iOS 26 or later. To run on a real phone, choose your development team under Signing & Capabilities.

The first launch opens the iOS photo-permission prompt. Allow selected photos or the full library. The app handles denied, restricted, empty and limited access, and refreshes after changes to the library or permissions.

## Browse

- **Photo library:** a continuous grid that opens at the latest photos at the top. Sort by in the top-right menu switches between Newest on top and Oldest on top. Oldest on top runs years and months forwards in time and, as in the Photos app, opens at the bottom on the latest photos; the choice is remembered between launches. Years and Months are only offered when the photos shown span more than one year or month: an album from a single month shows all photos with the other levels greyed out, and months that all fall in one year drop the year titles. The system navigation bar names the album being browsed (Library, or the selected album) beside a Liquid Glass menu button, over the soft scroll edge where photos blur as they pass underneath. On iOS 27 the bar's title and button fade away while scrolling down through photos and return on scrolling back up, as in News; on iOS 26 the bar stays. Years show as full-width cards and months as two columns of square cards, each a small bento of photos picked from across the period with its name underneath; months break at each new year with a large year title. Cards have a border with concentric continuous corners and a soft shadow. Debug builds include a tuning panel (shake the phone) with live sliders for card, shadow and motion values, plus an experimental Colour card style that sets the photos on a surface in a key colour taken from them. Pinch out, or tap a card, to zoom from years to months to photos; pinch in, or swipe in from the left edge, to go back up a level. Zooming in, the card you're entering grows to fill the screen as the level inside it settles into place; zooming out, the screen shrinks back into the card it belongs to, centred on screen. Pinches and edge swipes follow the card beside your fingers; the menu's All photos, Months and Years zoom from the first photo on screen. These zooms use the same timing as opening and closing a photo. On launch the grid appears straight away: the first screenful of photos loads first, the rest of the library fills in below without moving anything, and the album list loads last.
- **Photo detail:** tap a thumbnail, swipe horizontally through photos, pinch or double-tap to enlarge, and pan while enlarged. Use Back, swipe down, or the native back gesture to return. Zoom back out before dismissing an enlarged photo.
- **Photo books:** hidden from the menu for now while they're finished. The code is still in the app; setting `showsPhotoBooks` to `true` in `LibraryViewController` brings them back. Each year becomes a book, ordered January to December, with up to six photos per collage page. Open the cover and drag a page edge or use the page arrows to turn. Tap any photo to open the same viewer.
- **Albums:** choose Album in the top-right menu to browse one album from iOS Photos, such as Favourites or an album a parent has set up, instead of the whole library. The grid, timescales and photo books all show just that album, and the bar shows its name. Choose Library to return to every photo. The choice is remembered between launches. If the album is deleted or emptied, Flipbook returns to the whole library. Albums with no visible photos, including those outside a limited-access selection, are not listed.
- **Screenshots:** screenshots and screen recordings are left out of the grid, photo books and album list by default. Turn on Screenshots under View options › Show to include them. The choice is remembered between launches. If that would leave nothing to show, the empty screen says so and offers to show them again.

The layout adapts to iPad widths. The initial design and interaction testing focus on portrait iPhone; iPad also supports landscape. All photos is a two-column masonry grid: each tile keeps roughly its photo's shape, with a small stable variation so the columns don't line up into rows. Videos show a small play symbol and Live Photos the Live Photo symbol in the top-right corner. Press and hold either to play it, with a light haptic tap, whatever the setting below. With **Motion previews** on in the view menu, videos and Live Photos play silently on a loop while they're on screen (up to four at once). On mobile data, a personal hotspot or in Low Data Mode, only what's already on the device previews, and nothing downloads from iCloud until it's opened; the viewer shows a small progress ring while an opened photo or video downloads. Live Photos play their motion as plain video, without the haptic that Apple's Live Photo player adds. It starts out matching Auto-Play Video Previews in Accessibility settings; once switched in the app, that choice sticks. Opening a video plays it on a loop, fitted to the screen. It starts muted; the speaker button at the top right turns sound on, and that choice carries to other videos until the app is closed. The grid itself never plays sound. Opening a Live Photo plays its motion once, silently, then settles on the photo; press and hold it to play it again.

## View-only boundary

PhotoKit offers `readWrite` and `addOnly` authorization levels, **not read-only**. Browsing requires `readWrite`. Flipbook enforces view-only behavior through its implementation: `PhotoLibrary` exposes fetch, image request and cache operations only. There are no library change requests, favourites, editing, exporting, sharing, drag-and-drop, or photo context menus. Hidden assets are excluded. The app uploads nothing and includes no analytics. iCloud downloads are handled by PhotoKit.

This is not an OS-enforced read-only entitlement. Future changes must preserve the no-mutation boundary. `scripts/check_read_only.sh` audits production sources for prohibited APIs. Apple's access-level documentation: https://developer.apple.com/documentation/photos/phaccesslevel

Flipbook does not prevent leaving the app. Parents who want to keep a child inside Flipbook can enable iOS Guided Access separately. Selected Photos permission can limit which memories appear.

## Architecture

- `App`: lifecycle and permission state.
- `Library`: read-only PhotoKit boundary, album list and selection, cancellable image views and deterministic photo grouping.
- `Browsing`: collection view, timeline scales, prefetching and source-thumbnail restoration.
- `Viewer`: a custom open and close animation between the grid tile and the screen, drag to close, horizontal paging, image magnification and VoiceOver actions.
- `Books`: year covers, lazy page controllers, six-photo collage templates and native `UIPageViewController.pageCurl`.

Photos grow out of their tile when opened. Dragging one down (or in from the leading edge) moves it with the finger, fades the buttons and background to show the grid, and closes past 50 points; otherwise it springs back. Under Reduce Motion, detail uses a crossfade and books use flat paging instead of the 3D curl. Controls have accessibility labels; photo detail offers VoiceOver next/previous actions and Escape. System text styles adapt to Dynamic Type.

## Verification

```sh
xcodebuild -project Flipbook.xcodeproj -scheme Flipbook \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath .build CODE_SIGNING_ALLOWED=NO build

sh scripts/check_read_only.sh
```

Unit tests cover year/month boundaries, unknown dates, complete chronological pagination, and collision-free collage geometry on phone and tablet sizes. UI tests require a simulator with photo access and at least two images, including a year with more than six images to exercise multiple book pages.

`scripts/prepare_simulator_photos.swift` creates 72 dated copies of Apple's stock simulator photos in a supplied output folder. It is a test-only helper, excluded from the app. Import the generated copies into a dedicated simulator with `xcrun simctl addmedia`, then grant `photos` permission to `com.flipbook.app`. Do not use a personal library for fixture preparation.

```sh
xcodebuild -project Flipbook.xcodeproj -scheme Flipbook \
  -destination 'platform=iOS Simulator,name=Flipbook iPhone' \
  -derivedDataPath .build -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO test
```

The Xcode project is checked in and opens directly. If files are added, regenerate it with `python3 scripts/generate_project.py`. The icon can be regenerated with `swift scripts/draw_icon.swift Flipbook/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.

Before distribution, verify limited-access changes, iCloud-only photos and gesture feel on physical devices. Choose the final bundle identifier, signing team and App Store privacy answers for your release.

### Latest local verification — 8 November 2026

- Xcode 27.2, iPhone 17 Pro simulator running iOS 26.0: build succeeded.
- All **8 tests passed** on two consecutive runs: 3 data/layout tests and 5 UI tests, including the month header tracking scroll, edge-back dismissal, downward dismissal, photo swiping, pinch navigation, timescale drill-down, book opening, photo detail from a collage, and forward/backward page turns.
- View-only source audit and plist validation passed.
- Visually inspected photo library, bookshelf, open book, and first-launch system permission prompt.
- Screenshots: [Library](artifacts/photo-library.png), [Bookshelf](artifacts/bookshelf.png), [Open book](artifacts/open-book.png). Test results: `artifacts/FinalTests.xcresult`.

The simulator uses copies of Apple's stock sample photos. No personal photos or third-party image assets are bundled with Flipbook.
