import AVFoundation
import Photos
import UIKit

/// Sound for videos. Only a video open in the viewer is ever heard: grid previews are always muted.
enum VideoSound {
    /// Whether an opened video plays with sound. Held in memory only, so the choice lasts while the app is
    /// running, and a fresh launch (after it's closed from the app switcher, say) starts muted again.
    static var isOn = false
    private static var isAudible: Bool?

    /// Call with `true` while an opened video is playing with sound, and `false` otherwise.
    ///
    /// Muted, the audio session mixes with other apps, so their music or podcast carries on, and it respects
    /// the Ring/Silent switch. With sound, it switches to the playback category, which plays even in silent
    /// mode and pauses other apps' audio, as a video app does once someone asks to hear it. Going back to
    /// muted lets those apps resume.
    static func route(audible: Bool) {
        guard audible != isAudible else { return }
        isAudible = audible
        // Changing the audio session can block while iOS reconfigures audio, so it happens on a serial
        // queue rather than the main thread, where it could freeze scrolling. Serial keeps changes in order.
        sessionQueue.async {
            let session = AVAudioSession.sharedInstance()
            if audible {
                try? session.setCategory(.playback)
                try? session.setActive(true)
            } else {
                try? session.setCategory(.ambient)
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    /// Sets the muted category before anything can play. The system's default category stops other apps'
    /// audio as soon as any player starts, even a muted one, so it must never be in place when a preview starts.
    static func prepareAtLaunch() {
        isAudible = false
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
    }

    private static let sessionQueue = DispatchQueue(label: "com.richardpicot.amber.audio", qos: .userInitiated)
}

/// Plays a video, or the motion inside a Live Photo, on a loop: over a grid thumbnail, or full screen in the viewer. It stays
/// transparent until the first frame is ready, then fades in, so the still thumbnail never flashes to black.
///
/// Live Photos play as plain video rather than through `PHLivePhotoView`, which is built for press-to-play
/// and plays a haptic each time it starts: fine for a deliberate press, wrong for something passing by.
final class MotionPreviewView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    /// The item playing when `loops` is off, to recognise when it reaches the end.
    private var singleItem: AVPlayerItem?
    /// Starts the fade back to the still shortly before a play-once clip ends, so the motion and the still
    /// crossfade rather than the clip stopping and then fading.
    private var endingObserver: Any?
    /// How long the crossfade back to the still takes, and so how early before the end it starts.
    private static let endingFade: TimeInterval = 0.45
    private var readiness: NSKeyValueObservation?
    private weak var library: PhotoLibrary?
    private var request = PHInvalidImageRequestID
    /// Ignores a request that finishes after the preview was stopped or the cell reused.
    private var token = UUID()
    private(set) var isPlaying = false
    /// Set when there turned out to be nothing to play, such as a video still in iCloud while on mobile data.
    /// The view stays as it is, so it isn't asked again on every scroll, and the grid gives its place among the
    /// previews to another tile. Cleared by `stop()`.
    private(set) var didFail = false
    /// Watches for an opened video finishing its first play-through.
    private var firstLoop: NSKeyValueObservation?
    /// Muted unless the viewer turns sound on for the one video it's showing. Grid previews never set it.
    var isMuted = true { didSet { player?.isMuted = isMuted } }
    /// Set by the viewer, where a video was opened on purpose: download it from iCloud if needed, at a
    /// full-screen quality. Grid previews download only on Wi-Fi; see `AutomaticDownloads`.
    var isFullScreen = false
    /// Download progress from iCloud, from 0 to 1, and `nil` once there's nothing left to download.
    var onProgress: ((Double?) -> Void)?
    /// Called once each time playback starts showing: when the first frame is ready, after any download.
    var onStarted: (() -> Void)?
    /// Loops until stopped. Off, it plays once and fades back to the still underneath, as a Live Photo
    /// does when you arrive on it in Photos.
    var loops = true
    /// Fills the tile in the grid; the viewer fits the whole video on screen instead.
    var videoGravity: AVLayerVideoGravity {
        get { playerLayer.videoGravity }
        set { playerLayer.videoGravity = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        alpha = 0
        playerLayer.videoGravity = .resizeAspectFill
        isAccessibilityElement = false
        // iOS pauses video when the app goes to the background; carry on when it comes back.
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func resume() { if isPlaying { player?.play() } }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func play(_ photo: Photo, library: PhotoLibrary) {
        guard !isPlaying, photo.hasMotion else { return }
        // Previews start in the muted audio mode, so they never interrupt other apps' audio.
        if isMuted { VideoSound.route(audible: false) }
        isPlaying = true
        self.library = library
        let token = UUID()
        self.token = token
        let download = isFullScreen || AutomaticDownloads.allowed
        if photo.isVideo {
            request = library.playerItem(for: photo, allowingDownload: download, fullScreen: isFullScreen,
                                         progress: { [weak self] value in if self?.token == token { self?.onProgress?(value) } }) { [weak self] item in
                guard let self, self.token == token else { return }
                self.onProgress?(nil)
                guard let item else { self.didFail = true; return }
                self.start(item, token: token)
            }
        } else {
            library.livePhotoVideo(for: photo, allowingDownload: download,
                                   progress: { [weak self] value in if self?.token == token { self?.onProgress?(value) } }) { [weak self] url in
                guard let self, self.token == token else { return }
                self.onProgress?(nil)
                guard let url else { self.didFail = true; return }
                self.start(AVPlayerItem(url: url), token: token)
            }
        }
    }

    private func start(_ item: AVPlayerItem, token: UUID) {
        let player = AVQueuePlayer()
        player.isMuted = isMuted
        // Grid previews never keep the screen awake. A video someone opened does while it plays through once, as
        // any video player would; it loops after that, so from then on the screen can sleep as usual rather than
        // stay lit for as long as the video is left open.
        player.preventsDisplaySleepDuringVideoPlayback = isFullScreen && loops
        if loops {
            let looper = AVPlayerLooper(player: player, templateItem: item)
            self.looper = looper
            if isFullScreen {
                firstLoop = looper.observe(\.loopCount) { [weak player] looper, _ in
                    guard looper.loopCount > 0 else { return }
                    // Key-value observations can arrive on any thread.
                    DispatchQueue.main.async { player?.preventsDisplaySleepDuringVideoPlayback = false }
                }
            }
        } else {
            singleItem = item
            // Hold the last frame at the end. A queue player otherwise moves on to an empty queue and clears
            // the picture at once, which is what made the clip jump back to the still.
            player.actionAtItemEnd = .pause
            player.insert(item, after: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(finished(_:)), name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            Task { @MainActor [weak self, weak player] in
                guard let duration = try? await item.asset.load(.duration), duration.isNumeric,
                      let self, let player, self.token == token else { return }
                let start = max(0, duration.seconds - Self.endingFade)
                self.endingObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTime(seconds: start, preferredTimescale: 600))],
                                                                     queue: .main) { [weak self] in
                    // Called on the main queue, as asked for above.
                    MainActor.assumeIsolated {
                        guard let self, self.token == token else { return }
                        self.fadeOut(duration: Self.endingFade)
                    }
                }
            }
        }
        self.player = player
        playerLayer.player = player
        readiness = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                guard let self, self.token == token, self.alpha == 0 else { return }
                self.fadeIn()
                self.onStarted?()
            }
        }
        player.play()
    }

    func stop() {
        guard isPlaying else { return }
        isPlaying = false
        didFail = false
        isFadingOut = false
        firstLoop = nil
        onProgress?(nil)
        token = UUID()
        library?.cancel(request)
        request = PHInvalidImageRequestID
        readiness = nil
        if let singleItem {
            NotificationCenter.default.removeObserver(self, name: AVPlayerItem.didPlayToEndTimeNotification, object: singleItem)
            self.singleItem = nil
        }
        if let endingObserver { player?.removeTimeObserver(endingObserver) }
        endingObserver = nil
        player?.pause()
        looper = nil
        player = nil
        playerLayer.player = nil
        layer.removeAllAnimations()
        alpha = 0
    }

    /// A play-once clip reached its end. Usually the crossfade has already started just before; this covers
    /// clips too short for that.
    @objc private func finished(_ notification: Notification) {
        // AVFoundation may post this off the main thread.
        DispatchQueue.main.async { [weak self] in
            guard let self, notification.object as? AVPlayerItem === self.singleItem else { return }
            self.fadeOut()
        }
    }

    /// Crossfades back to the still underneath while the clip plays out, then releases the player. Used as a
    /// play-once clip ends, and when a press and hold ends before it does.
    func fadeOut(duration: TimeInterval = 0.3) {
        guard isPlaying, !isFadingOut else { return }
        isFadingOut = true
        let token = self.token
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            self.alpha = 0
        } completion: { _ in
            if self.token == token { self.stop() }
        }
    }
    private var isFadingOut = false

    private func fadeIn() {
        guard isPlaying, alpha == 0 else { return }
        UIView.animate(withDuration: 0.25) { self.alpha = 1 }
    }
}
