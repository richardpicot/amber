# Amber

A native, view-only photo browser for little hands. Built with Swift, UIKit and PhotoKit. No third-party dependencies or server.

## Run

Open `Amber.xcodeproj`, select the **Amber** scheme and an iPhone simulator, then Run. Requires Xcode 26 or later and iOS 26 or later. To run on a real phone, choose your development team under Signing & Capabilities.

The first launch opens with a welcome screen. On Get Started the welcome's content fades and its background clears from the top down, uncovering the library, where faint placeholder tiles sit behind a stack of two illustrated photos (the back one tips out to peek over the front) and a line explaining that Amber needs access to the photo library, which rise in as the clearing edge passes the middle. With Reduce Motion the welcome simply fades. Its Continue button shows the iOS photo-permission prompt; nothing is asked before then. Allow selected photos or the full library: the overlay fades and the photos fill in over the placeholders, top to bottom. If access is declined, the same overlay stays and changes to say photo access is off, its photos turned grey and pale with a lock over them, with an Open Settings button; opening Amber with access already off shows it too. The app handles denied, restricted, empty and limited access, and refreshes after changes to the library or permissions.

## Browse

- **Photo library:** a continuous grid that opens at the latest photos at the top. Sort by in the top-right menu switches between Newest on top and Oldest on top. Oldest on top runs years and months forwards in time and, as in the Photos app, opens at the bottom on the latest photos; the choice is remembered between launches. Changes made to the library while Amber is open, such as new photos arriving from iCloud, show up without the grid losing its place. Each change is checked against what's on show: only photos being added, removed or reordered causes the library to be read again, and an edit that keeps a photo's shape redraws just its tile. Years and Months are only offered when the photos shown span more than one year or month: an album from a single month shows all photos with the other levels greyed out, and months that all fall in one year drop the year titles. The system navigation bar names the album being browsed (Library, or the selected album) beside a Liquid Glass menu button, over the soft scroll edge where photos blur as they pass underneath. On iOS 27 the bar's title and button fade away while scrolling down through photos and return on scrolling back up, as in News; on iOS 26 the bar stays. Years show as full-width cards and months as two columns of square cards, each a small bento of photos picked from across the period with its name underneath; months break at each new year with a large year title. Cards have a border with concentric continuous corners, a soft shadow and fine edge shadows; photos have a hairline outline just inside their edge. In light mode, under each photo and card, a blurred copy of its pictures peeks out below like a coloured shadow, so the shadow takes on a little of the photo's light. The photo below covers most of it, so under the last photo in each column, where it all shows on the empty page, it's half as strong. It's made from a tiny copy blurred once off the main thread and cached, so scrolling stays smooth. In dark mode, cards also have a fine inner highlight that's brighter along the top, as if lit from above. Tapping a photo or card gives a light haptic tap as the finger lifts and the screen moves on; scrolling and edge swipes stay silent. Pinch out, or tap a card, to zoom from years to months to photos; pinch in, or swipe in from the left edge, to go back up a level. At the top level, the edge swipe pulls the whole screen aside with growing resistance and springs it back; in dark mode a faint 1pt ring marks the screen's edge while it's pulled. Zooming in, the card you're entering grows to fill the screen as the level inside it settles into place; zooming out, the screen shrinks back into the card it belongs to, centred on screen. Each level remembers where it was scrolled. Zooming back out, by pinch, edge swipe or the menu, returns to that spot, then scrolls only as far as needed to show the whole card for where you are now: not at all if you stayed in the month you went into, a little if you scrolled into a neighbour, and to the top if that card is above the remembered spot. At the end of a level, where the grid can't scroll any further, the photo at the top of the screen isn't necessarily where you are, so it's the photo you went in at if it's still on screen, otherwise the last one on screen. Zooming in jumps to the selection, with the tapped or pinched card's first month or photo just below the bar, clear of its blur. These zooms use the same timing as opening and closing a photo. On launch the grid appears straight away: the first screenful of photos loads first, the rest of the library fills in below without moving anything, and the album list loads last. The app reopens at the level and photo it was left on, even after being closed from the app switcher; Years, Months and positions deep in the library wait for the whole library to load first. Thumbnails PhotoKit already has show at once, and any that arrive later fade in.
- **Photo detail:** tap a thumbnail, swipe horizontally through photos, pinch to enlarge while your fingers stay down; letting go springs back to the whole photo, so a photo or video never stays zoomed in. Zooming stays within the photo, never the black bars around it. Use Back, swipe down, or the native back gesture to return.
- **Albums:** choose Album in the top-right menu to browse one album from iOS Photos, such as Favourites or an album a parent has set up, instead of the whole library. The grid and timescales show just that album, and the bar shows its name. Choose Library to return to every photo. The choice is remembered between launches. If the album is deleted or emptied, Amber returns to the whole library. Albums with no visible photos, including those outside a limited-access selection, are not listed.
- **Screenshots:** screenshots and screen recordings are left out of the grid and album list by default. Turn on Screenshots under View options › Show to include them. The choice is remembered between launches. If that would leave nothing to show, the empty screen says so and offers to show them again.

The layout adapts to iPad widths. All photos runs edge to edge, as in Photos: under the Dynamic Island of an iPhone in landscape and, on iPhone Duo, under the status bar that runs down the side of the screen. The photo viewer runs under them too. Months and Years keep clear of them. On iPhone Duo the viewer's Back and sound buttons move into the status bar's column. The unlock sheet fills the outer screen and moves the status bar back to the top while it's open, as the share sheet does. The initial design and interaction testing focus on portrait iPhone; iPhone and iPad also support landscape, and turning the device or resizing the window keeps the photo at the top of the grid in place. All photos is a two-column masonry grid: each tile keeps roughly its photo's shape, with a small stable variation so the columns don't line up into rows. Videos show a small play symbol and Live Photos the Live Photo symbol in the top-right corner. Press and hold either to play it, with a light haptic tap, whatever the setting below. With **Motion previews** on in the view menu, videos and Live Photos play silently on a loop while they're on screen (up to four at once). Videos shorter than a second stay still, since they'd only flicker; they still play when opened or pressed and held. On mobile data, a personal hotspot or in Low Data Mode, only what's already on the device previews, and nothing downloads from iCloud until it's opened; the viewer shows a small progress ring while an opened photo or video downloads. Live Photos play their motion as plain video, without the haptic that Apple's Live Photo player adds. It starts out matching Auto-Play Video Previews in Accessibility settings; once switched in the app, that choice sticks. Opening a video plays it on a loop, fitted to the screen, and keeps the screen awake for its first play-through. Tapping a photo hides or shows the toolbar; while a video plays, the toolbar hides itself once after 3 seconds (except under VoiceOver). Brought back with a tap, it stays until tapped away. It starts muted; the speaker button at the top right turns sound on, and that choice carries to other videos until the app is closed. The grid itself never plays sound. Opening a Live Photo plays its motion once, silently, then settles on the photo; press and hold it to play it again.

## Purchases

Amber is free, with one in-app purchase: **Full Library** (`amber.fullversion`), a non-consumable bought once for £2.99 (UK storefront), shared through Family Sharing.

- **Free:** the 50 most recent photos of the whole library at All photos, whichever way the grid is sorted. The grid ends at the last of them; pulling on past that end fades in a quiet "Upgrade for older photos", and once it's in view a 🔒 pops in beside it, as Slack does at the end of a chat. Oldest on top, the free photos end at the top, so it shows when pulling down there. VoiceOver can't pull past the end, so the menu's Unlock your library offers the same. The photo viewer only pages through the free photos.
- **Full Library:** every photo, every album, and Months and Years. Without it, Years and Months still open, from the menu, a pinch or an edge swipe, showing the whole library. A card with any of the free photos opens as usual, except that a month opens All photos at its start, on the latest photo, as on launch, since the free photos are all it holds; the rest have their photos faded under a wash of the card's colour, their names in a fainter grey and only their hairline ring and close shadow, and a year's title is fainter too when the whole year has none. Tapping a faded card opens the unlock sheet (its price, what it opens, Restore Purchase) instead of zooming in. Every album except Library stays in the menu and opens the sheet too, and the menu also offers Unlock your library.
- **StoreKit 2** (`Amber/Store/Store.swift`): `Transaction.currentEntitlements` decides what's owned, and the answer is kept in `UserDefaults` only so launch opens in the right state. A `Transaction.updates` listener starts at launch for Ask to Buy approvals, purchases on other devices, refunds and Family Sharing changes. Only App Store-signed (verified) transactions unlock. Restore calls `AppStore.sync()`, only when tapped. Buying uses Apple's own confirmation sheet, shown in the person's window. After a refund Amber returns to the free version and the whole library.
- **Testing:** `AmberTests/Amber.storekit` is the local StoreKit configuration. The shared scheme uses it when running from Xcode, where **Debug › StoreKit › Manage Transactions** can refund or delete purchases, and the configuration's Editor menu turns on Ask to Buy. Launching outside Xcode skips it. `StoreTests` covers loading the product, buying, refunds and restoring with `SKTestSession`. Debug builds take `-AmberUnlocked YES` or `NO` as a launch argument to force either state, as the UI tests do; release builds have no way round the purchase.

## View-only boundary

PhotoKit offers `readWrite` and `addOnly` authorization levels, **not read-only**. Browsing requires `readWrite`. Amber enforces view-only behavior through its implementation: `PhotoLibrary` exposes fetch, image request and cache operations only. There are no library change requests, favourites, editing, exporting, sharing, drag-and-drop, or photo context menus. Hidden assets are excluded. The app uploads nothing and includes no analytics. iCloud downloads are handled by PhotoKit.

This is not an OS-enforced read-only entitlement. Future changes must preserve the no-mutation boundary. `scripts/check_read_only.sh` audits production sources for prohibited APIs. Apple's access-level documentation: https://developer.apple.com/documentation/photos/phaccesslevel

Amber does not prevent leaving the app. Parents who want to keep a child inside Amber can enable iOS Guided Access separately. Selected Photos permission can limit which memories appear.

## Architecture

- `App`: lifecycle and permission state.
- `Support`: shared motion timing, colours and the typeface, SF Rounded, which all of the app's own text uses.
- `Library`: read-only PhotoKit boundary, album list and selection, cancellable image views and deterministic photo grouping.
- `Browsing`: collection view, timeline scales, prefetching and source-thumbnail restoration.
- `Viewer`: a custom open and close animation between the grid tile and the screen, drag to close, horizontal paging, image magnification and VoiceOver actions.

Photos grow out of their tile when opened. Dragging one down (or in from the leading edge) moves it with the finger, fades the buttons and background to show the grid, and closes past 50 points; otherwise it springs back. Under Reduce Motion, detail uses a crossfade. Controls have accessibility labels; photo detail offers VoiceOver next/previous actions and Escape. System text styles adapt to Dynamic Type.

## Verification

```sh
xcodebuild -project Amber.xcodeproj -scheme Amber \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath .build CODE_SIGNING_ALLOWED=NO build

sh scripts/check_read_only.sh
```

Unit tests cover year/month boundaries, unknown dates, masonry and bento layouts, tile ratios, screen-capture detection, the free photos, and the purchase with a local StoreKit session. UI tests require a simulator with photo access and photos spanning more than one year.

`scripts/prepare_simulator_photos.swift` creates 72 dated copies of Apple's stock simulator photos in a supplied output folder. It is a test-only helper, excluded from the app. Import the generated copies into a dedicated simulator with `xcrun simctl addmedia`, then grant `photos` permission to `com.richardpicot.amber`. Do not use a personal library for fixture preparation.

```sh
xcodebuild -project Amber.xcodeproj -scheme Amber \
  -destination 'platform=iOS Simulator,name=Amber iPhone' \
  -derivedDataPath .build -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO test
```

The Xcode project is checked in and opens directly. If files are added, regenerate it with `python3 scripts/generate_project.py`. The icon can be regenerated with `swift scripts/draw_icon.swift Amber/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.

Before distribution, verify limited-access changes, iCloud-only photos and gesture feel on physical devices. Choose the final bundle identifier, signing team and App Store privacy answers for your release.

### Latest local verification — 13 November 2026

- Xcode 27.2, iPhone simulator running iOS 27.2: build succeeded.
- All **15 tests passed**: 9 data and layout tests and 6 UI tests, covering photo paging and return, downward and edge-back dismissal, pinch navigation, edge swipes between levels, timescale drill-down and the bar's title.
- View-only source audit passed.

The simulator uses copies of Apple's stock sample photos. No personal photos or third-party image assets are bundled with Amber.
