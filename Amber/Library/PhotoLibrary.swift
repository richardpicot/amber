import AVFoundation
import Network
import os
import Photos
import UIKit

/// Media request timings and outcomes, for diagnosing slow or missing photos and videos on a real
/// library. Debug level, so it costs almost nothing unless someone is watching the console.
/// Photo identifiers are deliberately never logged.
private let mediaLog = Logger(subsystem: "com.richardpicot.amber", category: "media")

/// Whether Amber may download from iCloud things the person hasn't opened: grid previews of videos and
/// Live Photos, and the photos either side in the viewer. Only on Wi-Fi or wired connections, not on mobile
/// data, a personal hotspot or in Low Data Mode. Whatever someone opens always downloads.
enum AutomaticDownloads {
    private static let monitor = NWPathMonitor()
    private static let isAllowed = OSAllocatedUnfairLock(initialState: false)

    static var allowed: Bool { isAllowed.withLock { $0 } }

    /// Starts watching the network. Safe to call more than once.
    static func start() { _ = started }
    private static let started: Void = {
        monitor.pathUpdateHandler = { path in
            let allowed = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            isAllowed.withLock { $0 = allowed }
        }
        monitor.start(queue: DispatchQueue(label: "com.richardpicot.amber.network", qos: .utility))
    }()
}

/// The only PhotoKit boundary. Intentionally exposes no mutation, export, or sharing operations.
final class PhotoLibrary: NSObject, PHPhotoLibraryChangeObserver {
    static let didChange = Notification.Name("AmberLibraryChanged")
    private(set) var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// The photos being browsed: the selected album's, or the whole library's when no album is selected.
    private(set) var photos: [Photo] = []
    /// Albums with at least one photo: Favourites first, then the user's albums by name.
    private(set) var albums: [PhotoAlbum] = []
    /// `nil` means the whole library. The choice is remembered between launches.
    private(set) var selectedAlbum: PhotoAlbum?
    private var selectedAlbumID = UserDefaults.standard.string(forKey: PhotoLibrary.selectedAlbumKey)
    private static let selectedAlbumKey = "selectedAlbumID"
    /// Leaves screenshots and screen recordings out of the grid and album list. On until the person
    /// chooses to show them; remembered between launches.
    private(set) var excludesScreenCaptures = UserDefaults.standard.object(forKey: PhotoLibrary.excludesScreenCapturesKey) as? Bool ?? true
    private static let excludesScreenCapturesKey = "excludeScreenshots"
    /// Newest first unless the person chooses oldest first. Applied in the fetch itself, so the first photos
    /// to load are the ones at the top of the grid. Remembered between launches.
    private(set) var oldestFirst = UserDefaults.standard.bool(forKey: PhotoLibrary.oldestFirstKey)
    private static let oldestFirstKey = "oldestFirst"
    /// How many photos to hand over before the rest: comfortably more than a screenful, so the grid can
    /// appear straight away while the remainder of a large library is read in the background.
    static let firstBatch = 150
    /// How many screenshots and screen recordings the last fetch left out, so an empty screen can say why.
    private(set) var hiddenScreenCaptureCount = 0
    private(set) var isLoading = false
    /// Whether a read of the library has finished since access was granted.
    private(set) var hasLoaded = false
    /// Whether the first read may hand over a first screenful before the rest. Set by `start(progressive:)`.
    private var firstLoadIsProgressive = true
    private let manager = PHCachingImageManager()
    private var assets: [String: PHAsset] = [:]
    private let fetchQueue = DispatchQueue(label: "com.richardpicot.amber.photos", qos: .userInitiated)
    /// Live Photo video lookups and file copies, kept off the main thread.
    private let mediaQueue = DispatchQueue(label: "com.richardpicot.amber.media", qos: .userInitiated)
    private var generation = 0
    /// A library change that arrived while a load was running; one more load runs when it finishes.
    private var reloadPending = false

    var canBrowse: Bool { authorization == .authorized || authorization == .limited }
    /// True only once a finished read found nothing to show. Before the first read finishes the library counts
    /// as loading, not empty, so a launch never flashes the empty screen.
    var isKnownEmpty: Bool { hasLoaded && !isLoading && photos.isEmpty }

    override init() {
        super.init()
        AutomaticDownloads.start()
        clearLivePhotoVideos()
        observeChangesIfAllowed()
    }

    deinit { if isObserving { PHPhotoLibrary.shared().unregisterChangeObserver(self) } }

    /// Listens for library changes once access is granted. Registering any earlier makes iOS show its access
    /// prompt straight away, before the welcome sheet has explained why.
    private func observeChangesIfAllowed() {
        guard canBrowse, !isObserving else { return }
        PHPhotoLibrary.shared().register(self)
        isObserving = true
    }
    private var isObserving = false

    /// Starts the first read of the library, called as the first screen loads so photos are on their way
    /// before anything is drawn. With `progressive`, the first screenful is handed over before the rest;
    /// pass `false` when the screen will open somewhere that needs every photo, such as Years, Months or a
    /// position deep in the library. Does nothing without access, or once a read has started.
    func start(progressive: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        firstLoadIsProgressive = progressive
        if canBrowse && !hasLoaded && !isLoading { reload() }
    }

    /// Shows iOS's photo access prompt. `completion` runs on the main thread once the person has answered, or
    /// straight away if they already have.
    func requestAccess(completion: (() -> Void)? = nil) {
        // PhotoKit has no read-only access level. Read-only is enforced by this app's API and UI.
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshAuthorization()
                completion?()
            }
        }
    }

    func refreshAuthorization() {
        dispatchPrecondition(condition: .onQueue(.main))
        let previous = authorization
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        observeChangesIfAllowed()
        if canBrowse {
            // Becoming active at launch finds the first read already running, so it isn't restarted.
            if previous != authorization || (!hasLoaded && !isLoading) { reload() }
        } else {
            generation += 1
            photos = []
            albums = []
            selectedAlbum = nil
            hiddenScreenCaptureCount = 0
            assets = [:]
            hasLoaded = false
            isLoading = false
            stopCaching()
            clearLivePhotoVideos()
            notify()
        }
    }

    /// iCloud can report changes many times a minute while it syncs. Changes during a load are folded into a
    /// single follow-up load, rather than restarting the read each time.
    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            guard self.canBrowse else { self.refreshAuthorization(); return }
            if self.isLoading { self.reloadPending = true } else { self.reload() }
        }
    }

    /// Browse one album, or the whole library when `album` is `nil`.
    func selectAlbum(_ album: PhotoAlbum?) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard album?.id != selectedAlbumID else { return }
        selectedAlbumID = album?.id
        UserDefaults.standard.set(album?.id, forKey: Self.selectedAlbumKey)
        reload()
    }

    /// Forgets the chosen album without reading the library again, for use before the first read: Amber
    /// without its full version always shows the whole library.
    func forgetSelectedAlbum() {
        dispatchPrecondition(condition: .onQueue(.main))
        selectedAlbumID = nil
        UserDefaults.standard.removeObject(forKey: Self.selectedAlbumKey)
    }

    /// Shows or hides screenshots and screen recordings everywhere in the app.
    func excludeScreenCaptures(_ exclude: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard exclude != excludesScreenCaptures else { return }
        excludesScreenCaptures = exclude
        UserDefaults.standard.set(exclude, forKey: Self.excludesScreenCapturesKey)
        reload()
    }

    /// Switches between newest first and oldest first everywhere in the app.
    func setOldestFirst(_ oldest: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard oldest != oldestFirst else { return }
        oldestFirst = oldest
        UserDefaults.standard.set(oldest, forKey: Self.oldestFirstKey)
        // The same photos the other way round, so there's no need to read the library again. A read that's
        // under way, or hasn't happened yet, is in the old order and starts again.
        guard hasLoaded, !isLoading else { reload(); return }
        photos.reverse()
        notify()
    }

    /// Screenshots and screen recordings, which PhotoKit marks with a media subtype.
    static func isScreenCapture(_ subtypes: PHAssetMediaSubtype) -> Bool {
        !subtypes.isDisjoint(with: [.photoScreenshot, .videoScreenRecording])
    }

    /// Reads the library, then the album list (needed only by the menu). On a fresh start, with nothing on screen
    /// yet, the first screenful of photos is handed over before the rest so the grid appears straight away.
    /// Later loads replace the photos in one go: handing over a first batch then would briefly shrink what's
    /// on screen, such as years collapsing to just the latest. `isLoading` stays true until every photo arrives.
    private func reload() {
        generation += 1
        reloadPending = false
        // With oldest on top the grid opens at the bottom, on the newest photos, which the fetch reaches last,
        // so a first batch from the top wouldn't be on screen. That order loads in one go instead.
        let progressive = photos.isEmpty && !oldestFirst && firstLoadIsProgressive
        let requestGeneration = generation
        let albumID = selectedAlbumID
        let excluding = excludesScreenCaptures
        let ascending = oldestFirst
        isLoading = true
        notify()
        fetchQueue.async { [weak self] in
            // The chosen album, looked up directly so photos don't wait for the album list.
            let collection = albumID.flatMap {
                PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0], options: nil).firstObject
            }
            let album = collection.map { PhotoAlbum(id: $0.localIdentifier, title: $0.localizedTitle ?? "Untitled album") }
            let options = Self.mediaOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: ascending)]
            let result = collection.map { PHAsset.fetchAssets(in: $0, options: options) } ?? PHAsset.fetchAssets(with: options)
            var photos: [Photo] = []
            var assets: [String: PHAsset] = [:]
            var hidden = 0
            var sentFirstBatch = false
            result.enumerateObjects { asset, _, _ in
                // Filtered here rather than in the fetch predicate: this loop already visits every asset,
                // and it can count what it hides for the empty screen.
                if excluding && Self.isScreenCapture(asset.mediaSubtypes) { hidden += 1; return }
                photos.append(Photo(id: asset.localIdentifier, date: asset.creationDate, width: asset.pixelWidth, height: asset.pixelHeight,
                                    duration: asset.mediaType == .video ? asset.duration : nil,
                                    isLive: asset.mediaSubtypes.contains(.photoLive)))
                assets[asset.localIdentifier] = asset
                if progressive && !sentFirstBatch && photos.count == Self.firstBatch {
                    sentFirstBatch = true
                    let (firstPhotos, firstAssets) = (photos, assets)
                    DispatchQueue.main.async {
                        guard let self, requestGeneration == self.generation else { return }
                        self.photos = firstPhotos
                        self.assets = firstAssets
                        self.selectedAlbum = album
                        self.notify()
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self, requestGeneration == self.generation else { return }
                // A deleted album, or one left with nothing to show, falls back to the whole library.
                if albumID != nil && (collection == nil || photos.isEmpty) {
                    self.selectedAlbumID = nil
                    UserDefaults.standard.removeObject(forKey: Self.selectedAlbumKey)
                    self.reload()
                    return
                }
                self.photos = photos
                self.assets = assets
                self.hiddenScreenCaptureCount = hidden
                self.selectedAlbum = album
                self.hasLoaded = true
                self.isLoading = false
                self.notify()
                if self.reloadPending { self.reload() }
            }
            // Albums last: only the menu needs them. They don't depend on which photos are being browsed, so the
            // list is kept even if another read has started since; that read brings a newer list after this one.
            let albums = Self.fetchAlbums(excludingScreenCaptures: excluding)
            DispatchQueue.main.async {
                guard let self, self.canBrowse, excluding == self.excludesScreenCaptures, albums != self.albums else { return }
                self.albums = albums
                self.notify()
            }
        }
    }

    /// Photos and videos, excluding hidden items and extra burst frames, as in the library view.
    private static func mediaOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d || mediaType == %d",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        options.includeHiddenAssets = false
        options.includeAllBurstAssets = false
        return options
    }

    /// Read-only album fetch. Albums without a visible photo are left out, which also covers
    /// albums whose photos aren't shared with Amber under limited access, and, while screenshots
    /// are excluded, albums of nothing but screenshots.
    private static func fetchAlbums(excludingScreenCaptures excluding: Bool) -> [PhotoAlbum] {
        // One item is enough to know an album isn't empty. When excluding screenshots, look until the
        // first item that isn't one; fetch results load lazily, so this stops early in practice.
        let options = mediaOptions()
        if !excluding { options.fetchLimit = 1 }
        func hasVisibleItem(_ collection: PHAssetCollection) -> Bool {
            var found = false
            PHAsset.fetchAssets(in: collection, options: options).enumerateObjects { asset, _, stop in
                if !excluding || !isScreenCapture(asset.mediaSubtypes) { found = true; stop.pointee = true }
            }
            return found
        }
        func albums(_ collections: PHFetchResult<PHAssetCollection>) -> [PhotoAlbum] {
            var result: [PhotoAlbum] = []
            collections.enumerateObjects { collection, _, _ in
                guard hasVisibleItem(collection) else { return }
                result.append(PhotoAlbum(id: collection.localIdentifier, title: collection.localizedTitle ?? "Untitled album"))
            }
            return result
        }
        let favourites = albums(PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumFavorites, options: nil))
        let userAlbums = albums(PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil))
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return favourites + userAlbums
    }

    @discardableResult
    func image(for photo: Photo, size: CGSize, fullSize: Bool = false, progress: ((Double) -> Void)? = nil,
               completion: @escaping (UIImage?, Bool, Bool) -> Void) -> PHImageRequestID {
        guard let asset = assets[photo.id] else { completion(nil, true, true); return PHInvalidImageRequestID }
        let pixels = Self.clamped(size)
        let started = Date()
        let options = Self.imageOptions()
        options.progressHandler = Self.reporting(progress)
        return manager.requestImage(for: asset, targetSize: pixels, contentMode: fullSize ? .aspectFit : .aspectFill, options: options) { image, info in
            let final = !(info?[PHImageResultIsDegradedKey] as? Bool ?? false)
            let failed = info?[PHImageErrorKey] != nil || (final && image == nil)
            if fullSize {
                let pixelsBack = image.map { "\(Int($0.size.width * $0.scale))×\(Int($0.size.height * $0.scale))" } ?? "none"
                mediaLog.debug("viewer image \(final ? "final" : "degraded", privacy: .public) \(pixelsBack, privacy: .public) of \(Int(pixels.width))×\(Int(pixels.height)) asked, after \(Self.ms(since: started)) ms, inCloud=\(info?[PHImageResultIsInCloudKey] as? Bool ?? false), error=\(String(describing: info?[PHImageErrorKey]), privacy: .public)")
            }
            // A thumbnail PhotoKit already has can arrive straight away, on the main thread, before this call
            // returns. Handing it over then, rather than a moment later, means the tile is drawn with its photo
            // instead of empty for a frame.
            if Thread.isMainThread { completion(image, final, failed) }
            else { DispatchQueue.main.async { completion(image, final, failed) } }
        }
    }

    /// A video to play. With `allowingDownload` off, only a video already on the device plays, and an
    /// iCloud-only one keeps its still. `fullScreen` lets PhotoKit pick a quality for the viewer; grid
    /// previews ask for a medium one, which is smaller to download and decode.
    @discardableResult
    func playerItem(for photo: Photo, allowingDownload: Bool, fullScreen: Bool, progress: ((Double) -> Void)? = nil,
                    completion: @escaping (AVPlayerItem?) -> Void) -> PHImageRequestID {
        guard let asset = assets[photo.id], asset.mediaType == .video else { completion(nil); return PHInvalidImageRequestID }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = allowingDownload
        options.deliveryMode = fullScreen ? .automatic : .mediumQualityFormat
        options.progressHandler = Self.reporting(progress)
        let started = Date()
        return manager.requestPlayerItem(forVideo: asset, options: options) { item, info in
            mediaLog.debug("video \(item == nil ? "unavailable" : "ready", privacy: .public) after \(Self.ms(since: started)) ms, download=\(allowingDownload), fullScreen=\(fullScreen), inCloud=\(info?[PHImageResultIsInCloudKey] as? Bool ?? false), error=\(String(describing: info?[PHImageErrorKey]), privacy: .public)")
            DispatchQueue.main.async { completion(item) }
        }
    }

    /// The few seconds of video inside a Live Photo, to loop silently like a video preview. PhotoKit only
    /// hands this over as a file, so it's copied into a private temporary folder that Amber clears on
    /// launch and when photo access is revoked. Downloads from iCloud only when `allowingDownload`.
    func livePhotoVideo(for photo: Photo, allowingDownload: Bool, progress: ((Double) -> Void)? = nil,
                        completion: @escaping (URL?) -> Void) {
        guard let asset = assets[photo.id], asset.mediaSubtypes.contains(.photoLive) else { completion(nil); return }
        let started = Date()
        // Looking up an asset's resources reads its metadata, which PhotoKit may load on demand. On the
        // main thread that stalls scrolling, so the lookup and file work happen on a background queue.
        let mediaQueue = mediaQueue
        mediaQueue.async {
            func finish(_ url: URL?, _ outcome: String) {
                mediaLog.debug("live photo video \(outcome, privacy: .public) after \(Self.ms(since: started)) ms, download=\(allowingDownload)")
                DispatchQueue.main.async { completion(url) }
            }
            // An edited Live Photo (rotated or cropped in Photos, say) keeps its current motion in the full-size
            // paired video; the plain paired video is the original, so it would play unedited over the edited still.
            let resources = PHAssetResource.assetResources(for: asset)
            guard let resource = resources.first(where: { $0.type == .fullSizePairedVideo }) ?? resources.first(where: { $0.type == .pairedVideo })
            else { finish(nil, "missing"); return }
            let folder = Self.livePhotoVideoFolder
            // Identifiers contain "/", so turn them into a safe file name. The modification date is part of the
            // name, so a photo edited since its video was saved gets a fresh copy rather than the old one.
            let edited = Int(asset.modificationDate?.timeIntervalSince1970 ?? 0)
            let file = folder.appendingPathComponent("\(photo.id.replacingOccurrences(of: "/", with: "_"))-\(edited)").appendingPathExtension("mov")
            if FileManager.default.fileExists(atPath: file.path) {
                // Marked as just used, so tidying up keeps it over copies that haven't played for longer.
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                finish(file, "reused")
                return
            }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Write to a unique name, then move into place, so a half-written file is never played.
            let partial = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = allowingDownload
            if let progress { options.progressHandler = { value in DispatchQueue.main.async { progress(value) } } }
            PHAssetResourceManager.default().writeData(for: resource, toFile: partial, options: options) { error in
                let manager = FileManager.default
                // Whatever isn't moved into place is removed: a copy that failed part-way, or one that another
                // request for the same photo finished first.
                if error != nil || (try? manager.moveItem(at: partial, to: file)) == nil { try? manager.removeItem(at: partial) }
                let ready = manager.fileExists(atPath: file.path)
                finish(ready ? file : nil, ready ? "ready" : "unavailable (\(String(describing: error)))")
                mediaQueue.async { Self.trimLivePhotoVideos() }
            }
        }
    }

    private static func ms(since start: Date) -> Int { Int(Date().timeIntervalSince(start) * 1000) }

    private static let livePhotoVideoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("LivePhotoPreviews", isDirectory: true)
    /// Deleting files can be slow, so it happens on the queue the copies are made on, which also keeps the two in order.
    private func clearLivePhotoVideos() {
        mediaQueue.async { try? FileManager.default.removeItem(at: Self.livePhotoVideoFolder) }
    }

    /// How many Live Photo videos are kept at most. Each is a few megabytes.
    private static let livePhotoVideoLimit = 60

    /// Stops the copies piling up over a long session of scrolling: past the limit, the half used longest ago
    /// are deleted. One that's playing is among the most recently used, and is kept.
    private static func trimLivePhotoVideos() {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: livePhotoVideoFolder, includingPropertiesForKeys: [.contentModificationDateKey]),
              files.count > livePhotoVideoLimit else { return }
        func lastUsed(_ file: URL) -> Date {
            (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        let dated = files.map { (file: $0, used: lastUsed($0)) }.sorted { $0.used < $1.used }
        for entry in dated.dropLast(livePhotoVideoLimit / 2) { try? manager.removeItem(at: entry.file) }
    }

    /// Image requests and the viewer's preheating share these options: the caching image manager only
    /// reuses a prepared image when the size, content mode and options all match the later request.
    private static func imageOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        // A quick low-resolution image first, then the full one, which may need downloading from iCloud.
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        return options
    }

    /// PhotoKit calls progress handlers only while downloading from iCloud, on a background queue.
    /// This hands the fraction done, from 0 to 1, to the caller on the main thread.
    private static func reporting(_ progress: ((Double) -> Void)?) -> PHAssetImageProgressHandler? {
        guard let progress else { return nil }
        return { value, _, _, _ in DispatchQueue.main.async { progress(value) } }
    }

    private static func clamped(_ size: CGSize) -> CGSize {
        CGSize(width: max(1, min(size.width, 4096)), height: max(1, min(size.height, 4096)))
    }

    private var viewerPreheat: (assets: [PHAsset], size: CGSize)?

    /// Starts preparing the viewer's neighbouring photos at full-screen size, downloading from iCloud if
    /// needed, so swiping to them shows a sharp image straight away. Replaces the previous set.
    func preheatViewer(_ photos: [Photo], size: CGSize) {
        let assets = photos.compactMap { self.assets[$0.id] }
        let size = Self.clamped(size)
        // Moving on one photo keeps most of the set, so only the photos that left it stop and only the new ones
        // start. Stopping and restarting them all would throw away images already prepared.
        guard let previous = viewerPreheat, previous.size == size else {
            stopPreheatingViewer()
            manager.startCachingImages(for: assets, targetSize: size, contentMode: .aspectFit, options: Self.imageOptions())
            viewerPreheat = (assets, size)
            return
        }
        let before = Set(previous.assets.map(\.localIdentifier)), after = Set(assets.map(\.localIdentifier))
        let leaving = previous.assets.filter { !after.contains($0.localIdentifier) }
        let arriving = assets.filter { !before.contains($0.localIdentifier) }
        if !leaving.isEmpty { manager.stopCachingImages(for: leaving, targetSize: size, contentMode: .aspectFit, options: Self.imageOptions()) }
        if !arriving.isEmpty { manager.startCachingImages(for: arriving, targetSize: size, contentMode: .aspectFit, options: Self.imageOptions()) }
        viewerPreheat = (assets, size)
    }

    func stopPreheatingViewer() {
        guard let previous = viewerPreheat else { return }
        manager.stopCachingImages(for: previous.assets, targetSize: previous.size, contentMode: .aspectFit, options: Self.imageOptions())
        viewerPreheat = nil
    }

    func cancel(_ request: PHImageRequestID) {
        if request != PHInvalidImageRequestID { manager.cancelImageRequest(request) }
    }

    /// Prepares grid thumbnails ahead of their tiles appearing, or with `stop`, stops preparing them. Each is
    /// prepared at the tile's own pixel size, with the same content mode and options as `image(for:size:)`,
    /// since the caching image manager only hands back a prepared image when all three match the request.
    func preheat(_ thumbnails: [(photo: Photo, size: CGSize)], stop: Bool = false) {
        // One call per size: masonry tiles share a width, and many share a height too.
        let bySize = Dictionary(grouping: thumbnails.compactMap { item in
            assets[item.photo.id].map { (asset: $0, size: Self.clamped(item.size)) }
        }, by: { "\($0.size.width)x\($0.size.height)" })
        for group in bySize.values {
            let assets = group.map(\.asset), size = group[0].size
            if stop { manager.stopCachingImages(for: assets, targetSize: size, contentMode: .aspectFill, options: Self.imageOptions()) }
            else { manager.startCachingImages(for: assets, targetSize: size, contentMode: .aspectFill, options: Self.imageOptions()) }
        }
    }

    func stopCaching() { manager.stopCachingImagesForAllAssets() }
    private func notify() { NotificationCenter.default.post(name: Self.didChange, object: self) }
}
