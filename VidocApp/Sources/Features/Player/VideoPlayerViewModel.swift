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

    /// When true, playback automatically skips over deleted segments (preview mode).
    @Published var skipDeletedSegments: Bool = true

    /// Merged deleted time ranges for skip logic and progress bar visualization.
    /// Updated whenever wordBlocks changes.
    @Published var deletedTimeRanges: [(start: Double, end: Double)] = []

    private var timeObserver: Any?
    private var boundaryObserver: Any?
    private var cancellables = Set<AnyCancellable>()
    private var statusObservation: NSKeyValueObservation?
    private var isSeekingPastDeleted: Bool = false

    /// Reference to word blocks for time-based highlight computation.
    var wordBlocks: [WordBlock] = [] {
        didSet {
            rebuildDeletedTimeRanges()
        }
    }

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

            // Skip over deleted segments during playback
            if self.skipDeletedSegments && self.isPlaying && !self.isSeekingPastDeleted {
                if let deletedRange = self.findDeletedRange(containing: seconds) {
                    self.isSeekingPastDeleted = true
                    self.seek(to: deletedRange.end)
                    // Small delay before allowing another skip to avoid rapid-fire seeks
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        self.isSeekingPastDeleted = false
                    }
                    return
                }
            }

            self.updateActiveWordBlock(at: seconds)
        }
    }

    /// Update the active word block based on current playback time.
    private func updateActiveWordBlock(at time: Double) {
        let activeBlock = wordBlocks.first { block in
            time >= block.mediaStart && time < block.mediaEnd
        }
        if activeBlock?.id != activeWordBlockId {
            activeWordBlockId = activeBlock?.id
        }
    }

    // MARK: - Deleted Range Computation

    /// Find a deleted range (gap) that contains the given time.
    func findDeletedRange(containing time: Double) -> (start: Double, end: Double)? {
        // Small tolerance to avoid skipping at exact boundaries
        let tolerance = 0.01
        return deletedTimeRanges.first { range in
            time >= (range.start + tolerance) && time < (range.end - tolerance)
        }
    }

    /// If the playhead is currently inside a deleted (gap) range, seek past it.
    /// Called after block deletions to give immediate visual feedback.
    func seekPastDeletedRangeIfNeeded() {
        if let gap = findDeletedRange(containing: currentTime) {
            seek(to: gap.end)
        }
    }

    /// Rebuild the deleted time ranges by finding gaps in the timeline
    /// where word blocks have been removed. Compares remaining blocks
    /// against the full video duration to identify cut regions.
    private func rebuildDeletedTimeRanges() {
        guard duration > 0 else {
            deletedTimeRanges = []
            return
        }

        let sortedBlocks = wordBlocks.sorted { $0.mediaStart < $1.mediaStart }

        guard !sortedBlocks.isEmpty else {
            // All blocks removed — entire video is "deleted"
            deletedTimeRanges = [(start: 0, end: duration)]
            return
        }

        var gaps: [(start: Double, end: Double)] = []

        // Gap before first block
        if sortedBlocks[0].mediaStart > 0.1 {
            gaps.append((start: 0, end: sortedBlocks[0].mediaStart))
        }

        // Gaps between consecutive blocks
        for i in 0..<(sortedBlocks.count - 1) {
            let gapStart = sortedBlocks[i].mediaEnd
            let gapEnd = sortedBlocks[i + 1].mediaStart
            // Only count gaps larger than 0.1s (to avoid micro-gaps from ASR precision)
            if gapEnd - gapStart > 0.1 {
                gaps.append((start: gapStart, end: gapEnd))
            }
        }

        // Gap after last block
        if let lastEnd = sortedBlocks.last?.mediaEnd, duration - lastEnd > 0.1 {
            gaps.append((start: lastEnd, end: duration))
        }

        deletedTimeRanges = gaps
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
