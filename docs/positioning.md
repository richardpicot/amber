# Amber: positioning and App Store copy

Research and suggestions from a Claude Code session on 19 Dec 2026. The welcome line below has shipped (commit 16e0e63). Everything else is a draft.

## Positioning in one line

Put the kids story in the parts people search (name, subtitle, keywords), and make everything else read as calm, grown-up, and for anyone. Compete on craft and calm, not on parental-control features.

## What the competition looks like

At least 8 apps already do this, and most launched in the last year. Only Peek-a-View has meaningful traction. The rest show "not enough ratings", so nobody owns the niche yet.

- **Peek-a-View** ("Read-only photo gallery"): 20 free photos, $4.99 unlock. 4.6 stars from 299 ratings, around since 2020. Calm, adult tone. The developer built it for their two-year-old. Closest rival, with almost the same model as Amber.
- **Picture Book: Photos for Kids** ("Only Your Photos & Videos"): 150 free, $3.99 Premium with Family Sharing. Parent passcode, time limits, slideshow, hide screenshots. Calm and editorial. The most feature-rich.
- **KidleWinks** ("Parental Controls, Kid Photos"): €2.99 unlock. PIN or Face ID to delete, share, or exit. Utilitarian.
- **LittleView** ("Kids Photo Viewer"): free, no purchases. Kid-only favourites, child profiles, slideshow, parental gate. Calm with playful touches.
- **Little Eyes Gallery** ("Read-Only Photo Gallery"): $2.99 full version. Time limits and photo games. The most cutesy.
- **Younger** ("Safe gallery for kids"): free. Minimal.
- **Photos for Kids** and **Kids Gallery**: plain utility apps with thin listings.

Patterns worth knowing:

- The subtitles are nearly identical: kids, safe, read-only.
- Most are listed as "Made for Ages 0–5", which means they're in Apple's Kids category.
- Most point parents to iOS Guided Access to keep a child inside the app.
- Prices run from free to $4.99. Free tiers range from 20 to 150 photos.

## Where Amber differentiates

- **Don't fight on features.** Picture Book and KidleWinks are ahead on PINs, timers, and profiles, and keeping up isn't worth it for a hobby app.
- **Craft.** Amber is the one that feels like a well-made iOS app rather than a utility, and the screenshots show that straight away. It also shows 50 free photos to Peek-a-View's 20.
- **Broaden the audience in the description, not the keywords.** Nobody searches "photo app for anyone", but people do search "photos for kids". Search brings in parents, then the copy and design tell them it's nice enough for anyone (grandparents, anyone you'd rather not hand the Photos app to).
- **The origin story.** A dad building it for his daughter is believable and humble.
- **The name.** Amber nods to photography and to something caught in amber: a moment kept exactly as it was. Use it lightly, in one line at most.

## Things to get right before publishing

1. **Promise "can't change", not "can't see".** Someone using Amber can still browse the whole library, and the menu lets them switch from an album back to Library. The honest way to limit what someone sees is iOS's Selected Photos access, so the copy points to that.
2. **Stay out of the Kids category.** I believe Kids category apps need a parental gate before any purchase (App Review Guidelines 1.3), and the unlock sheet doesn't have one. Worth checking against the current guidelines. List under Photo & Video with a 4+ age rating instead.
3. **Mention Guided Access.** Amber doesn't stop someone leaving the app. Most competitors' listings point to Guided Access for that.
4. **Pricing.** £4.99 is at the top of the range. It matches Peek-a-View, the only proven competitor, so keep it for now and lower it later if it doesn't sell.

## Welcome screen (shipped)

**Welcome to Amber**

A simple, view-only photo library for little ones to explore freely, with no option to delete, edit, or share.

It says what Amber is, who it's for, and what they get to do, with the safety promise last as reassurance. On an iPhone it fits on three even lines.

Still to tidy: two other strings drop the Oxford comma. They're `viewOnlyNote` in `Amber/App/Onboarding.swift` ("…delete, edit, favourite or share anything.") and the photo-permission text in `Info.plist`.

## App Store listing (draft)

**Name (30 characters max):** Amber: View-Only Photos

**Subtitle:** Let kids browse, not delete

**Keywords (88/100 characters):** `toddler,child,baby,read-only,gallery,album,family,grandparents,guided,access,camera,roll`

**Category:** Photo & Video, age rating 4+. Not the Kids category.

**Promotional text:** A simple, view-only photo library for little ones to explore freely. Hand over your phone, and nothing can be deleted, edited, or shared.

**Description:**

> I made Amber so I could hand my phone to my daughter and let her look through our photos without worrying about what she might delete or send.
>
> Amber shows the photos and videos already on your phone, and that's all it does. There's no delete button, no editing, no favouriting, and no sharing, so whoever's holding your phone can browse as much as they like and everything stays as you left it.
>
> It started with my daughter, but it works just as well when you pass your phone to a grandparent, or to anyone you'd rather not hand the Photos app to.
>
> • A calm grid that opens on your latest photos
> • Swipe through photos and pinch to look closer
> • Browse one album, like Favourites or one you've made for the kids
> • Videos and Live Photos can play quietly as they scroll past
> • Screenshots are hidden unless you want them
> • Works with Selected Photos access, so you choose exactly what Amber can see
>
> Amber is free for your 50 most recent photos. A one-off purchase of Full Library opens every photo, every album, and the months and years views, and you can share it with your family through Family Sharing.
>
> Amber uploads nothing, has no accounts, ads, or analytics, and never changes your library.
>
> A tip: Amber can't stop someone leaving the app. To keep a little one inside it, turn on Guided Access in Settings › Accessibility.
>
> Like something caught in amber, your photos stay exactly as they were.

**Screenshot captions:**

1. Photos they can look at, but can't change
2. No delete, edit, or share buttons anywhere
3. Jump through months and years
4. Keep it to one album
5. Nothing leaves your phone

## Sources

- [Peek-a-View](https://apps.apple.com/us/app/peek-a-view/id1491554407)
- [Picture Book: Photos for Kids](https://apps.apple.com/us/app/picture-book-photos-for-kids/id6795165104)
- [KidleWinks](https://apps.apple.com/de/app/kidlewinks-safe-photo-viewer/id6760399676?l=en-GB)
- [LittleView](https://apps.apple.com/us/app/littleview/id6825786193)
- [Little Eyes Gallery](https://apps.apple.com/us/app/little-eyes-gallery/id6756215431)
- [Younger](https://apps.apple.com/au/app/younger-photo-video-viewer/id6756225461)
- [Photos for Kids](https://apps.apple.com/us/app/photos-for-kids/id1572136857)
- [Kids Gallery](https://apps.apple.com/be/app/kids-gallery/id6741331362)
- [Toddler Photo Lock](https://apps.apple.com/us/app/toddler-photo-lock/id6760800642)
- [9to5Mac on Peek-a-View](https://9to5mac.com/2020/02/06/peek-a-view/)
- [Gadget Hacks: showing a photo without someone swiping through the rest](https://ios.gadgethacks.com/how-to/show-someone-photo-your-iphone-without-them-swiping-through-all-your-pics-0156454/)
