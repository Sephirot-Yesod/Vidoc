import AVFoundation
import Combine
import SwiftUI

/// ViewModel managing AVPlayer state and providing bidirectional sync with the text editor.
final class VideoPlayerViewModel: ObservableObject {
    let player = AVPlayer()

    @Published var currentTime: Double = 0.0
    @Published var duration: Double = 0.0
    @Published var isPlaying: Bool = false
    @Published var playbackSpeed: Float = 1.0
    @Published var volume: Float = 1.0 {
        didSet { player.volume = volume }
    }

    /// Currently playing word block index (for highlight sync).
    @Published var activeWordBlockId: UUID?

    private var timeObserver: Any?
    private var boundaryObserver: Any?
    private var cancellables = Set<AnyCancellable>()
    private var statusObservation: NSKeyValueObservation?

    /// Reference to word blocks for time-based highlight computation.
    var wordBlocks: [WordBlock] = []

    init() {
        setupTimeObserver()
    }

    deinit {
        removeObservers()
    }

    // MARK: - Loading

    /// Load a video from a local file URL.
    func loadVideo(url: URL) {
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)

        // Observe when the item is ready to play
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            guard let self else { return }
            if item.status == .readyToPlay {
                DispatchQueue.main.async {
                    self.duration = item.duration.seconds.isFinite ? item.duration.seconds : 0
                }
            }
        }
    }

    // MARK: - Playback Controls

    func togglePlayback() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func play() {
        player.rate = playbackSpeed
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seek(to time: Double) {
        let cmTime = CMTime(seconds: time, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = time
    }

    func setPlaybackSpeed(_ speed: Float) {
        playbackSpeed = speed
        if isPlaying {
            player.rate = speed
        }
    }

    // MARK: - Word Block Sync

    /// Seek to a specific word block's start time.
    func seekToWordBlock(_ block: WordBlock) {
        seek(to: block.mediaStart)
        activeWordBlockId = block.id
    }

    /// Play a word block in loop mode with 0.2s buffer on each side.
    func loopPlayWordBlock(_ block: WordBlock) {
        let startTime = max(0, block.mediaStart - 0.2)
        let endTime = block.mediaEnd + 0.2

        // Remove existing boundary observer
        if let observer = boundaryObserver {
            player.removeTimeObserver(observer)
            boundaryObserver = nil
        }

        // Seek to start
        seek(to: startTime)

        // Set up boundary observer to loop back
        let boundary = CMTime(seconds: endTime, preferredTimescale: 600)
        boundaryObserver = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: boundary)],
            queue: .main
        ) { [weak self] in
            self?.seek(to: startTime)
        }

        play()
    }

    /// Stop loop playback mode.
    func stopLoop() {
        if let observer = boundaryObserver {
            player.removeTimeObserver(observer)
            boundaryObserver = nil
        }
        pause()
    }

    // MARK: - Time Observer

    private func setupTimeObserver() {
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            self.currentTime = seconds
            self.updateActiveWordBlock(at: seconds)
        }
    }

    /// Update the active word block based on current playback time.
    private func updateActiveWordBlock(at time: Double) {
        let activeBlock = wordBlocks.first { block in
            !block.isDeleted && time >= block.mediaStart && time < block.mediaEnd
        }
        if activeBlock?.id != activeWordBlockId {
            activeWordBlockId = activeBlock?.id
        }
    }

    private func removeObservers() {
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
        }
        if let observer = boundaryObserver {
            player.removeTimeObserver(observer)
        }
        statusObservation?.invalidate()
    }
}
