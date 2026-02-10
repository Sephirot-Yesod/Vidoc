import Foundation
import AVFoundation
import Combine

/// Local rendering service using AVFoundation.
/// Replaces cloud FFmpeg rendering with native macOS composition and export.
final class LocalRenderService: ObservableObject {
    @Published var progress: Double = 0.0
    @Published var isRendering: Bool = false
    @Published var error: Error?

    private var exportSession: AVAssetExportSession?
    private var progressTimer: Timer?

    // MARK: - Video Export

    /// Render video from timeline segments using AVMutableComposition.
    func renderVideo(
        sourceVideoURL: URL,
        segments: [TimelineSegment],
        settings: ExportSettings,
        outputURL: URL
    ) async throws {
        await MainActor.run {
            isRendering = true
            progress = 0.0
            error = nil
        }

        do {
            let asset = AVURLAsset(url: sourceVideoURL)

            // Build composition from segments
            let composition = AVMutableComposition()

            guard let sourceVideoTrack = try await asset.loadTracks(withMediaType: .video).first,
                  let sourceAudioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
                throw RenderError.noTracks
            }

            let compVideoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )!
            let compAudioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )!

            var insertTime = CMTime.zero

            for segment in segments {
                let startTime = CMTime(seconds: segment.mediaStart, preferredTimescale: 600)
                let endTime = CMTime(seconds: segment.mediaEnd, preferredTimescale: 600)
                let timeRange = CMTimeRange(start: startTime, end: endTime)

                try compVideoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: insertTime)
                try compAudioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: insertTime)

                insertTime = insertTime + timeRange.duration
            }

            // Determine export preset based on settings
            let presetName = exportPreset(for: settings)

            guard let session = AVAssetExportSession(
                asset: composition,
                presetName: presetName
            ) else {
                throw RenderError.exportSessionFailed
            }

            self.exportSession = session

            // Remove existing output file
            try? FileManager.default.removeItem(at: outputURL)

            session.outputURL = outputURL
            session.outputFileType = outputFileType(for: settings.videoFormat)
            session.shouldOptimizeForNetworkUse = true

            // Start progress monitoring
            await MainActor.run { startProgressMonitoring() }

            // Export
            await session.export()

            await MainActor.run { stopProgressMonitoring() }

            guard session.status == .completed else {
                throw session.error ?? RenderError.exportFailed
            }

            await MainActor.run {
                progress = 1.0
                isRendering = false
            }

        } catch {
            await MainActor.run {
                self.error = error
                self.isRendering = false
                stopProgressMonitoring()
            }
            throw error
        }
    }

    // MARK: - Audio-Only Export

    /// Export audio-only from timeline segments.
    func renderAudioOnly(
        sourceVideoURL: URL,
        segments: [TimelineSegment],
        audioFormat: AudioFormat,
        outputURL: URL
    ) async throws {
        let asset = AVURLAsset(url: sourceVideoURL)
        let composition = AVMutableComposition()

        guard let sourceAudioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            throw RenderError.noTracks
        }

        let compAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        )!

        var insertTime = CMTime.zero

        for segment in segments {
            let startTime = CMTime(seconds: segment.mediaStart, preferredTimescale: 600)
            let endTime = CMTime(seconds: segment.mediaEnd, preferredTimescale: 600)
            let timeRange = CMTimeRange(start: startTime, end: endTime)

            try compAudioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: insertTime)
            insertTime = insertTime + timeRange.duration
        }

        let presetName = AVAssetExportPresetAppleM4A

        guard let session = AVAssetExportSession(
            asset: composition,
            presetName: presetName
        ) else {
            throw RenderError.exportSessionFailed
        }

        try? FileManager.default.removeItem(at: outputURL)
        session.outputURL = outputURL
        session.outputFileType = .m4a

        await session.export()

        guard session.status == .completed else {
            throw session.error ?? RenderError.exportFailed
        }
    }

    // MARK: - SRT Subtitle Export

    /// Generate an SRT subtitle file from word blocks.
    func generateSRT(
        wordBlocks: [WordBlock],
        outputURL: URL
    ) throws {
        let activeBlocks = wordBlocks
            .filter { !$0.isDeleted }
            .sorted { $0.sortOrder < $1.sortOrder }

        var lines: [String] = []
        var currentTime: Double = 0.0

        for (index, block) in activeBlocks.enumerated() {
            let duration = block.mediaEnd - block.mediaStart
            let startTime = currentTime
            let endTime = currentTime + duration

            lines.append("\(index + 1)")
            lines.append("\(formatSRTTime(startTime)) --> \(formatSRTTime(endTime))")
            lines.append(block.text)
            lines.append("")

            currentTime = endTime
        }

        let content = lines.joined(separator: "\n")
        try content.write(to: outputURL, atomically: true, encoding: .utf8)
    }

    // MARK: - Cancel

    func cancel() {
        exportSession?.cancelExport()
        stopProgressMonitoring()
        isRendering = false
    }

    // MARK: - Helpers

    private func exportPreset(for settings: ExportSettings) -> String {
        if settings.codec == .hevc {
            switch settings.resolution {
            case .p720: return AVAssetExportPresetHEVC1920x1080  // Closest HEVC preset
            case .p1080: return AVAssetExportPresetHEVC1920x1080
            case .p4k: return AVAssetExportPresetHEVC3840x2160
            }
        } else {
            switch settings.resolution {
            case .p720: return AVAssetExportPreset1280x720
            case .p1080: return AVAssetExportPreset1920x1080
            case .p4k: return AVAssetExportPreset3840x2160
            }
        }
    }

    private func outputFileType(for format: VideoFormat) -> AVFileType {
        switch format {
        case .mp4: return .mp4
        case .mov: return .mov
        }
    }

    private func formatSRTTime(_ seconds: Double) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        let secs = Int(seconds) % 60
        let millis = Int((seconds.truncatingRemainder(dividingBy: 1)) * 1000)
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, secs, millis)
    }

    private func startProgressMonitoring() {
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let session = self.exportSession else { return }
            self.progress = Double(session.progress)
        }
    }

    private func stopProgressMonitoring() {
        progressTimer?.invalidate()
        progressTimer = nil
    }
}

enum RenderError: LocalizedError {
    case noTracks
    case exportSessionFailed
    case exportFailed

    var errorDescription: String? {
        switch self {
        case .noTracks: return "视频中没有可用的轨道"
        case .exportSessionFailed: return "无法创建导出会话"
        case .exportFailed: return "导出失败"
        }
    }
}
