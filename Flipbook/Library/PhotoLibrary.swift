import Photos
import UIKit

/// The only PhotoKit boundary. Intentionally exposes no mutation, export, or sharing operations.
final class PhotoLibrary: NSObject, PHPhotoLibraryChangeObserver {
    static let didChange = Notification.Name("FlipbookLibraryChanged")
    private(set) var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    private(set) var photos: [Photo] = []
    private(set) var isLoading = false
    private let manager = PHCachingImageManager()
    private var assets: [String: PHAsset] = [:]
    private let fetchQueue = DispatchQueue(label: "app.flipbook.photos", qos: .userInitiated)
    private var generation = 0
    private var hasLoaded = false

    var canBrowse: Bool { authorization == .authorized || authorization == .limited }

    override init() {
        super.init()
        manager.allowsCachingHighQualityImages = false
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
            assets = [:]
            hasLoaded = false
            isLoading = false
            stopCaching()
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

    private func reload() {
        generation += 1
        let requestGeneration = generation
        isLoading = true
        notify()
        fetchQueue.async { [weak self] in
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.includeHiddenAssets = false
            options.includeAllBurstAssets = false
            let result = PHAsset.fetchAssets(with: .image, options: options)
            var photos: [Photo] = []
            var assets: [String: PHAsset] = [:]
            result.enumerateObjects { asset, _, _ in
                photos.append(Photo(id: asset.localIdentifier, date: asset.creationDate, width: asset.pixelWidth, height: asset.pixelHeight))
                assets[asset.localIdentifier] = asset
            }
            DispatchQueue.main.async {
                guard let self, requestGeneration == self.generation else { return }
                self.photos = photos
                self.assets = assets
                self.hasLoaded = true
                self.isLoading = false
                self.notify()
            }
        }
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
