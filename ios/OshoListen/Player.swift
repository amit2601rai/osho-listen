import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Streams MP3s straight from oshoworld.com with AVPlayer (HTTP range requests, small buffer,
/// nothing saved), keeps playing in the background, and drives the lock screen / Control Center.
@MainActor
@Observable
final class Player {
    private(set) var queue: [Track] = []
    private(set) var currentIndex: Int?
    private(set) var series: Series?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var rate: Float = 1.0
    private(set) var sleepTimerEnd: Date?
    private(set) var sleepAtEndOfTrack = false
    private(set) var errorMessage: String?

    var current: Track? {
        guard let i = currentIndex, queue.indices.contains(i) else { return nil }
        return queue[i]
    }
    var hasNext: Bool { (currentIndex ?? .max) + 1 < queue.count }
    var hasPrevious: Bool { (currentIndex ?? 0) > 0 }
    var upNext: ArraySlice<Track> {
        guard let i = currentIndex, i + 1 < queue.count else { return [] }
        return queue[(i + 1)...]
    }

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var artwork: MPMediaItemArtwork?
    /// Lets the app play a downloaded copy instead of streaming (set up in RootView).
    @ObservationIgnored var resolveURL: (Track, Series?) -> URL? = { track, _ in track.audioURL }

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio,
                                                         policy: .longFormAudio, options: [])
        player.automaticallyWaitsToMinimizeStalling = true

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated { self?.tick(seconds) }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.itemDidFinish() }
        }

        configureRemoteCommands()
    }

    // MARK: Transport

    func play(_ tracks: [Track], startAt index: Int, in series: Series?) {
        guard tracks.indices.contains(index) else { return }
        let seriesChanged = series?.id != self.series?.id
        queue = tracks
        self.series = series
        if seriesChanged { loadArtwork() }
        load(index: index, autoplay: true)
    }

    func jump(to index: Int) { load(index: index, autoplay: true) }

    func resume() {
        guard player.currentItem != nil else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        player.playImmediately(atRate: rate)
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func next() {
        guard let i = currentIndex, i + 1 < queue.count else { return }
        load(index: i + 1, autoplay: true)
    }

    func previous() {
        // Like Music.app: restart the discourse unless you're within its first 5 seconds.
        guard currentTime < 5, let i = currentIndex, i > 0 else { seek(to: 0); return }
        load(index: i - 1, autoplay: true)
    }

    func skip(by seconds: Double) {
        let upper = duration > 0 ? duration - 1 : currentTime + seconds
        seek(to: min(max(0, currentTime + seconds), max(0, upper)))
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        updateNowPlaying()
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        player.defaultRate = newRate
        if isPlaying { player.rate = newRate }
        updateNowPlaying()
    }

    // MARK: Sleep timer

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimerEnd = nil
        sleepAtEndOfTrack = false
        guard let minutes else { return }
        sleepTimerEnd = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Double(minutes) * 60))
            guard !Task.isCancelled, let self else { return }
            self.pause()
            self.sleepTimerEnd = nil
        }
    }

    func sleepAtEndOfCurrentTrack() {
        setSleepTimer(minutes: nil)
        sleepAtEndOfTrack = true
    }

    // MARK: Internals

    private func load(index: Int, autoplay: Bool) {
        guard queue.indices.contains(index), let url = resolveURL(queue[index], series) else { return }
        currentIndex = index
        currentTime = 0
        duration = queue[index].durationSeconds ?? 0
        errorMessage = nil
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 60     // stream; don't pull the whole file
        player.replaceCurrentItem(with: item)
        if autoplay { resume() } else { updateNowPlaying() }
    }

    private func tick(_ seconds: Double) {
        if seconds.isFinite { currentTime = seconds }
        if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 { duration = d }
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate

        let wasPlaying = isPlaying
        if player.currentItem?.status == .failed {
            errorMessage = "Couldn't stream this discourse. Check your connection and try again."
            isPlaying = false
        } else {
            isPlaying = player.timeControlStatus != .paused
        }
        if wasPlaying != isPlaying { updateNowPlaying() }
    }

    private func itemDidFinish() {
        if sleepAtEndOfTrack {
            sleepAtEndOfTrack = false
            pause()
        } else if hasNext {
            next()
        } else {
            pause()
            seek(to: 0)
        }
    }

    private func loadArtwork() {
        artwork = nil
        guard let url = series?.imageURL else { return }
        let seriesID = series?.id
        Task { [weak self] in
            guard let result = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: result.0),
                  let self, self.series?.id == seriesID else { return }
            self.artwork = Player.makeArtwork(image)
            self.updateNowPlaying()
        }
    }

    /// Built outside the main actor on purpose: MediaPlayer calls the handler on a background queue.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func updateNowPlaying() {
        guard let track = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: "Osho",
            MPMediaItemPropertyAlbumTitle: series?.title ?? "",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(rate),
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.togglePlayPause() }
            return .success
        }

        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(by: -15) }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [30]
        center.skipForwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(by: 30) }
            return .success
        }

        center.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.previous() }
            return .success
        }

        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = e.positionTime
            MainActor.assumeIsolated { self?.seek(to: position) }
            return .success
        }
    }
}
