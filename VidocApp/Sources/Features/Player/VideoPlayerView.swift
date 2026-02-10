import SwiftUI
import AVFoundation
import Combine

/// AVPlayer-based video player wrapped for SwiftUI with full playback controls.
struct VideoPlayerView: View {
    @ObservedObject var viewModel: VideoPlayerViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Video display area
            VideoRenderView(player: viewModel.player)
                .background(Color.black)
                .aspectRatio(16/9, contentMode: .fit)
                .clipped()

            // Playback controls
            VStack(spacing: 8) {
                // Progress bar with deleted range indicators
                VideoProgressBar(
                    currentTime: $viewModel.currentTime,
                    duration: viewModel.duration,
                    deletedTimeRanges: viewModel.deletedTimeRanges,
                    onSeek: { time in viewModel.seek(to: time) }
                )

                HStack(spacing: 16) {
                    // Time display
                    Text(formatTime(viewModel.currentTime))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)

                    Text("/")
                        .foregroundStyle(.tertiary)

                    Text(formatTime(viewModel.duration))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)

                    Spacer()

                    // Play/Pause
                    Button(action: { viewModel.togglePlayback() }) {
                        Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.space, modifiers: [])

                    Spacer()

                    // Preview mode toggle (skip deleted segments)
                    Button(action: { viewModel.skipDeletedSegments.toggle() }) {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.skipDeletedSegments ? "scissors" : "film")
                                .font(.caption)
                            Text(viewModel.skipDeletedSegments ? "预览模式" : "完整播放")
                                .font(.caption)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(viewModel.skipDeletedSegments ? Color.accentColor.opacity(0.15) : Color.gray.opacity(0.2))
                        .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.skipDeletedSegments
                          ? "预览模式：跳过已删除片段"
                          : "完整播放：播放原始视频")

                    // Speed control
                    Menu {
                        ForEach([0.5, 1.0, 1.5, 2.0], id: \.self) { speed in
                            Button("\(speed, specifier: "%.1f")x") {
                                viewModel.setPlaybackSpeed(Float(speed))
                            }
                        }
                    } label: {
                        Text("\(viewModel.playbackSpeed, specifier: "%.1f")x")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.gray.opacity(0.2))
                            .cornerRadius(4)
                    }

                    // Volume
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(.secondary)
                    Slider(value: $viewModel.volume, in: 0...1)
                        .frame(width: 80)
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

/// Draggable progress bar for video playback with deleted-range indicators.
struct VideoProgressBar: View {
    @Binding var currentTime: Double
    let duration: Double
    let deletedTimeRanges: [(start: Double, end: Double)]
    let onSeek: (Double) -> Void

    @State private var isDragging = false
    @State private var dragTime: Double = 0

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let progress = duration > 0
                ? CGFloat((isDragging ? dragTime : currentTime) / duration)
                : 0

            ZStack(alignment: .leading) {
                // Track background
                Rectangle()
                    .fill(Color.gray.opacity(0.2))
                    .frame(height: 4)
                    .cornerRadius(2)

                // Deleted range overlays (red translucent stripes)
                if duration > 0 {
                    ForEach(Array(deletedTimeRanges.enumerated()), id: \.offset) { _, range in
                        let startFraction = CGFloat(range.start / duration)
                        let endFraction = CGFloat(range.end / duration)
                        let rangeWidth = max(1, (endFraction - startFraction) * width)

                        Rectangle()
                            .fill(Color.red.opacity(0.35))
                            .frame(width: rangeWidth, height: 4)
                            .cornerRadius(2)
                            .offset(x: startFraction * width)
                    }
                }

                // Filled portion (playback progress)
                Rectangle()
                    .fill(.blue)
                    .frame(width: max(0, width * progress), height: 4)
                    .cornerRadius(2)

                // Drag handle
                Circle()
                    .fill(.white)
                    .frame(width: 12, height: 12)
                    .shadow(radius: 2)
                    .offset(x: max(0, width * progress - 6))
            }
            .frame(height: 20)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        let fraction = max(0, min(1, value.location.x / width))
                        dragTime = Double(fraction) * duration
                    }
                    .onEnded { _ in
                        isDragging = false
                        onSeek(dragTime)
                    }
            )
        }
        .frame(height: 20)
        .padding(.horizontal, 12)
    }
}

/// NSView wrapper for AVPlayerLayer rendering.
struct VideoRenderView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = PlayerNSView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let playerView = nsView as? PlayerNSView {
            playerView.playerLayer.player = player
        }
    }

    class PlayerNSView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            playerLayer.frame = bounds
        }
    }
}
