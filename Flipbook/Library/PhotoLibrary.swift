import AVFoundation
import Photos
import UIKit

/// The only PhotoKit boundary. Intentionally exposes no mutation, export, or sharing operations.
final class PhotoLibrary: NSObject, PHPhotoLibraryChangeObserver {
    static let didChange = Notification.Name("FlipbookLibraryChanged")
    private(set) var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// The photos being browsed: the selected album's, or the whole library's when no album is selected.
    private(set) var photos: [Photo] = []
    /// Albums with at least one photo: Favourites first, then the user's albums by name.
    private(set) var albums: [PhotoAlbum] = []
    /// `nil` means the whole library. The choice is remembered between launches.
    private(set) var selectedAlbum: PhotoAlbum?
    private var selectedAlbumID = UserDefaults.standard.string(forKey: PhotoLibrary.selectedAlbumKey)
    private static let selectedAlbumKey = "selectedAlbumID"
    private(set) var isLoading = false
    private let manager = PHCachingImageManager()
    private var assets: [String: PHAsset] = [:]
    private let fetchQueue = DispatchQueue(label: "app.flipbook.photos", qos: .userInitiated)
    private var generation = 0
    private var hasLoaded = false

    var canBrowse: Bool { authorization == .authorized || authorization == .limited }

    override init() {
        super.init()
        Self.clearLivePhotoVideos()
        PHPhotoLibrary.shared().register(self)
    }

    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }

    func requestAccess() {
        // PhotoKit has no read-only access level. Read-only is enforced by this app's API and UI.
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
            DispatchQueue.main.async { self?.refreshAuthorization() }
        }
    }

    func refreshAuthorization() {
        dispatchPrecondition(condition: .onQueue(.main))
        let previous = authorization
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if canBrowse {
            if previous != authorization || !hasLoaded { reload() }
        } else {
            generation += 1
            photos = []
            albums = []
            selectedAlbum = nil
            assets = [:]
            hasLoaded = false
            isLoading = false
            stopCaching()
            Self.clearLivePhotoVideos()
            notify()
        }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            self.canBrowse ? self.reload() : self.refreshAuthorization()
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

    private func reload() {
        generation += 1
        let requestGeneration = generation
        let albumID = selectedAlbumID
        isLoading = true
        notify()
        fetchQueue.async { [weak self] in
            let albums = Self.fetchAlbums()
            // A deleted or emptied album falls back to the whole library.
            let album = albums.first { $0.id == albumID }
            let collection = album.flatMap {
                PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0.id], options: nil).firstObject
            }
            let options = Self.mediaOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = collection.map { PHAsset.fetchAssets(in: $0, options: options) } ?? PHAsset.fetchAssets(with: options)
            var photos: [Photo] = []
            var assets: [String: PHAsset] = [:]
            result.enumerateObjects { asset, _, _ in
                photos.append(Photo(id: asset.localIdentifier, date: asset.creationDate, width: asset.pixelWidth, height: asset.pixelHeight,
                                    duration: asset.mediaType == .video ? asset.duration : nil,
                                    isLive: asset.mediaSubtypes.contains(.photoLive)))
                assets[asset.localIdentifier] = asset
            }
            DispatchQueue.main.async {
                guard let self, requestGeneration == self.generation else { return }
                self.photos = photos
                self.assets = assets
                self.albums = albums
                self.selectedAlbum = collection == nil ? nil : album
                if self.selectedAlbum == nil, self.selectedAlbumID != nil {
                    self.selectedAlbumID = nil
                    UserDefaults.standard.removeObject(forKey: Self.selectedAlbumKey)
                }
                self.hasLoaded = true
                self.isLoading = false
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
    /// albums whose photos aren't shared with Flipbook under limited access.
    private static func fetchAlbums() -> [PhotoAlbum] {
        // One item is enough to know an album isn't empty.
        let options = mediaOptions()
        options.fetchLimit = 1
        func albums(_ collections: PHFetchResult<PHAssetCollection>) -> [PhotoAlbum] {
            var result: [PhotoAlbum] = []
            collections.enumerateObjects { collection, _, _ in
                guard PHAsset.fetchAssets(in: collection, options: options).firstObject != nil else { return }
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
    func image(for photo: Photo, size: CGSize, fullSize: Bool = false,
               completion: @escaping (UIImage?, Bool, Bool) -> Void) -> PHImageRequestID {
        guard let asset = assets[photo.id] else { completion(nil, true, true); return PHInvalidImageRequestID }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        let pixels = CGSize(width: max(1, min(size.width, 4096)), height: max(1, min(size.height, 4096)))
        return manager.requestImage(for: asset, targetSize: pixels, contentMode: fullSize ? .aspectFit : .aspectFill, options: options) { image, info in
            let final = !(info?[PHImageResultIsDegradedKey] as? Bool ?? false)
            let failed = info?[PHImageErrorKey] != nil || (final && image == nil)
            DispatchQueue.main.async { completion(image, final, failed) }
        }
    }

    /// A video to play as a silent preview. Previews only use videos already on the device, so scrolling
    /// never downloads from iCloud; an iCloud-only video keeps its still thumbnail.
    @discardableResult
    func playerItem(for photo: Photo, completion: @escaping (AVPlayerItem?) -> Void) -> PHImageRequestID {
        guard let asset = assets[photo.id], asset.mediaType == .video else { completion(nil); return PHInvalidImageRequestID }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .mediumQualityFormat
        return manager.requestPlayerItem(forVideo: asset, options: options) { item, _ in
            DispatchQueue.main.async { completion(item) }
        }
    }

    /// The few seconds of video inside a Live Photo, to loop silently like a video preview. PhotoKit only
    /// hands this over as a file, so it's copied into a private temporary folder that Flipbook clears on
    /// launch and when photo access is revoked. Device-only, as with `playerItem(for:completion:)`.
    func livePhotoVideo(for photo: Photo, completion: @escaping (URL?) -> Void) {
        guard let asset = assets[photo.id], asset.mediaSubtypes.contains(.photoLive),
              let resource = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .pairedVideo }) else { completion(nil); return }
        let folder = Self.livePhotoVideoFolder
        // Identifiers contain "/", so turn them into a safe file name.
        let file = folder.appendingPathComponent(photo.id.replacingOccurrences(of: "/", with: "_")).appendingPathExtension("mov")
        if FileManager.default.fileExists(atPath: file.path) { completion(file); return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Write to a unique name, then move into place, so a half-written file is never played.
        let partial = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        PHAssetResourceManager.default().writeData(for: resource, toFile: partial, options: options) { error in
            let manager = FileManager.default
            if error == nil, (try? manager.moveItem(at: partial, to: file)) == nil { try? manager.removeItem(at: partial) }
            let ready = manager.fileExists(atPath: file.path)
            DispatchQueue.main.async { completion(ready ? file : nil) }
        }
    }

    private static let livePhotoVideoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("LivePhotoPreviews", isDirectory: true)
    private static func clearLivePhotoVideos() { try? FileManager.default.removeItem(at: livePhotoVideoFolder) }

    func cancel(_ request: PHImageRequestID) {
        if request != PHInvalidImageRequestID { manager.cancelImageRequest(request) }
    }

    func preheat(_ photos: [Photo], size: CGSize, stop: Bool = false) {
        let assets = photos.compactMap { self.assets[$0.id] }
        if stop { manager.stopCachingImages(for: assets, targetSize: size, contentMode: .aspectFill, options: nil) }
        else { manager.startCachingImages(for: assets, targetSize: size, contentMode: .aspectFill, options: nil) }
    }

    func stopCaching() { manager.stopCachingImagesForAllAssets() }
    private func notify() { NotificationCenter.default.post(name: Self.didChange, object: self) }
}
