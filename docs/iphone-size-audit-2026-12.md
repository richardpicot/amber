# iPhone screen size audit, December 2026

Five auditors each ran Amber on a different iPhone simulator (iOS 27.3), seeded with the test photos from `scripts/prepare_simulator_photos.swift`. A sixth pass looked again at Months and Years once the test photos were dated correctly.

| Device | Size (pt) | Focus |
| --- | --- | --- |
| iPhone SE (3rd generation) | 375 × 667, Home button | Height; the largest text sizes |
| iPhone 13 mini | 375 × 812 | Width; dark mode; Reduce Motion |
| iPhone 17e | 390 × 844 | Free version; photo access states; VoiceOver labels |
| iPhone Air | 420 × 912 | First run; zoom transitions; Dynamic Island |
| iPhone 18 Pro Max | 440 × 956 | Scale; landscape; reach |

## Fixed

| Severity | Issue | Seen on | Fix |
| --- | --- | --- | --- |
| P0 | At the two largest accessibility text sizes, the photo access screen and the "Photo access is off" screen were taller than the screen and couldn't scroll. The photos ran under the bar, and Continue or Open Settings were cut off at the bottom. | SE, 13 mini (likely all) | `PhotoAccessOverlay` now holds its content in a scroll view between the bars. It doesn't scroll when everything fits, and stays where it was at normal sizes. The title is capped at 36 pt. |
| P2 | Wrapped button titles ("Open / Settings") were left-aligned in the pill. | 13 mini | `OnboardingPage.primaryButton` centres every line. |
| P2 | The spinner in Continue touched the word. | Pro Max, 13 mini | 8 pt image padding. |
| P2 | Unlock sheet at AX sizes: the benefit symbols outgrew their 30 pt column and ran into their words. | All | The column scales with Dynamic Type. |
| P2 | Unlock sheet at AX sizes: text scrolled straight under the floating Close button. | SE, Pro Max | Close sits in a strip with the system's soft scroll edge, so the text blurs out under it. |
| P2 | Unlock sheet on Home-button phones: the terms line sat about 8 pt from the sheet's bottom edge. | SE | 24 pt bottom margin when there's no home indicator. |
| P2 | Restore Purchase was about 31 pt tall. | 17e | 44 pt minimum height. |
| P2 | Months → Years, Oldest on top, from the bottom of Months landed on the previous year with the current one cut off. | 17e | When zooming out from the end of a level, the anchor is the photo you went in at, if it's still on screen, otherwise the last one on screen. |
| P2 | Zooming out from the end of All photos, after entering a small month near the end of the library, jumped Months to a different card. | Air | Same fix. |
| P2 | After tapping a photo or card, VoiceOver kept reading it as Selected. | All | Items are deselected as they're tapped. |
| P2 | "View options" was the only menu row without a symbol, so its title didn't line up. | All | `slider.horizontal.3` symbol. |
| P2 | The menu button's VoiceOver label was "View options", the same as the submenu inside it. | All | Now "More". |
| P2 | At AX5 the welcome's description ran under the footer with nothing showing it scrolls. | SE | The scroll bar flashes on appear when the content overflows. |
| P2 | Limited access empty state said "yet" twice and offered "Choose more photos" when none were chosen. | 17e | "Choose some photos to see them here." and "Choose photos". |
| — | README said a locked month opens at its first free photo; since 16c295b it opens at the latest photo. | Pro Max | README updated. |

## Not fixed

- **Mid-scroll zoom anchor:** a card counts as "where you are" when at least half of it is below the bar. With Oldest on top and the previous year's last card 52% visible, Menu › Years lands on that previous year. This follows the documented rule, so it's left as it is.
- **Limited access:** once at least one photo is chosen, there's no way in the app to add more; the picker only appears on the empty state.
- **Photo viewer, free version:** paging stops at the 50th photo with no upgrade hint.
- **Landscape:** iPhone is portrait only, so landscape photos are always viewed 440 pt wide or less. Letting just the viewer rotate is an option.
- **Reach:** the menu button and the viewer's Back button sit about 83 pt from the top; Back has swipe alternatives, the menu doesn't.
- **P3s:** the system menu covers the 20 pt status bar on the SE; a faint ring around the welcome gem in light mode; welcome content looks small on tall screens; placeholder tiles don't match the real photos' shapes; labels blur into "ghost text" under the bar's scroll edge right after a zoom; in dark mode, locked cards are dimmed rather than washed out.
- **Not covered:** albums (the simulators have none), videos and Live Photos (none in the test photos), the price (StoreKit doesn't load outside Xcode), iPhone Duo.
