import Foundation
import AVFoundation

/// Manages a `.vidoc` project bundle (macOS package directory).
///
/// Bundle structure:
/// ```
/// MyProject.vidoc/
///   project.json          # Project metadata
///   timeline.json         # Word blocks array + editing state
///   media/
///     source.mp4          # Original video (copied on import)
///   cache/
///     audio.wav           # Extracted audio for ASR
///     thumbnails/         # Preview thumbnails
///   exports/              # Rendered output files
/// ```
final class VidocProject: ObservableObject {
    @Published var metadata: ProjectMetadata
    @Published var wordBlocks: [WordBlock] = []
    @Published var status: ProjectStatus = .created

    let bundleURL: URL

    enum ProjectStatus: String, Codable {
        case created
        case importingMedia
        case extractingAudio
        case transcribing    // ASR in progress
        case ready           // Transcription complete, ready to edit
        case failed
    }

    // MARK: - Computed Paths

    var projectJSONURL: URL { bundleURL.appendingPathComponent("project.json") }
    var timelineJSONURL: URL { bundleURL.appendingPathComponent("timeline.json") }
    var mediaDirectoryURL: URL { bundleURL.appendingPathComponent("media") }
    var cacheDirectoryURL: URL { bundleURL.appendingPathComponent("cache") }
    var exportsDirectoryURL: URL { bundleURL.appendingPathComponent("exports") }

    var sourceVideoURL: URL? {
        let mediaDir = mediaDirectoryURL
        guard FileManager.default.fileExists(atPath: mediaDir.path) else { return nil }
        let contents = try? FileManager.default.contentsOfDirectory(
            at: mediaDir, includingPropertiesForKeys: nil
        )
        return contents?.first { url in
            let ext = url.pathExtension.lowercased()
            return ["mp4", "mov", "m4v", "avi", "mkv"].contains(ext)
        }
    }

    var extractedAudioURL: URL {
        cacheDirectoryURL.appendingPathComponent("audio.wav")
    }

    // MARK: - Init

    private init(bundleURL: URL, metadata: ProjectMetadata) {
        self.bundleURL = bundleURL
        self.metadata = metadata
    }

    // MARK: - Create New Project

    /// Create a new `.vidoc` project bundle at the given directory.
    static func create(
        title: String = "未命名项目",
        in directory: URL
    ) throws -> VidocProject {
        let bundleName = "\(title).vidoc"
        let bundleURL = directory.appendingPathComponent(bundleName)

        let fm = FileManager.default

        // Create bundle directory structure
        try fm.createDirectory(at: bundleURL, withIntermediateDirectories: true)
        try fm.createDirectory(
            at: bundleURL.appendingPathComponent("media"),
            withIntermediateDirectories: true
        )
        try fm.createDirectory(
            at: bundleURL.appendingPathComponent("cache"),
            withIntermediateDirectories: true
        )
        try fm.createDirectory(
            at: bundleURL.appendingPathComponent("exports"),
            withIntermediateDirectories: true
        )

        let metadata = ProjectMetadata(
            id: UUID(),
            title: title,
            createdAt: Date(),
            updatedAt: Date()
        )

        let project = VidocProject(bundleURL: bundleURL, metadata: metadata)
        try project.saveMetadata()
        try project.saveTimeline()

        return project
    }

    // MARK: - Open Existing Project

    /// Open an existing `.vidoc` bundle.
    static func open(at bundleURL: URL) throws -> VidocProject {
        let projectJSONURL = bundleURL.appendingPathComponent("project.json")
        let data = try Data(contentsOf: projectJSONURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let metadata = try decoder.decode(ProjectMetadata.self, from: data)

        let project = VidocProject(bundleURL: bundleURL, metadata: metadata)

        // Load timeline if it exists
        let timelineURL = bundleURL.appendingPathComponent("timeline.json")
        if FileManager.default.fileExists(atPath: timelineURL.path) {
            let timelineData = try Data(contentsOf: timelineURL)
            project.wordBlocks = try decoder.decode([WordBlock].self, from: timelineData)
            project.status = project.wordBlocks.isEmpty ? .created : .ready
        }

        return project
    }

    // MARK: - Media Import

    /// Copy a video file into the project bundle's media/ directory.
    func importVideo(from sourceURL: URL) throws {
        status = .importingMedia

        let fm = FileManager.default
        let destURL = mediaDirectoryURL.appendingPathComponent(sourceURL.lastPathComponent)

        // Remove existing media if any
        if let existing = sourceVideoURL {
            try? fm.removeItem(at: existing)
        }

        try fm.copyItem(at: sourceURL, to: destURL)

        metadata.updatedAt = Date()
        try saveMetadata()
    }

    /// Extract audio from the source video as WAV for ASR processing.
    func extractAudio() async throws -> URL {
        status = .extractingAudio

        guard let videoURL = sourceVideoURL else {
            throw VidocProjectError.noSourceVideo
        }

        let asset = AVURLAsset(url: videoURL)
        let outputURL = extractedAudioURL

        // Remove existing cache
        try? FileManager.default.removeItem(at: outputURL)

        // Use AVAssetExportSession to extract audio
        guard let exportSession = AVAssetExportSession(
            asset: asset,
            presetName: AVAssetExportPresetPassthrough
        ) else {
            throw VidocProjectError.audioExtractionFailed
        }

        // For ASR, we need a simpler approach: read audio and write as WAV
        let reader = try AVAssetReader(asset: asset)
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            throw VidocProjectError.noAudioTrack
        }

        // Reader output settings (decodes to PCM for reading)
        let readerOutputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        // Writer input settings (requires all PCM keys including IsNonInterleaved)
        let writerInputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]

        let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: readerOutputSettings)
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .wav)
        let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: writerInputSettings)
        writer.add(writerInput)

        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        await withCheckedContinuation { continuation in
            writerInput.requestMediaDataWhenReady(on: DispatchQueue(label: "audio.extract")) {
                while writerInput.isReadyForMoreMediaData {
                    if let sampleBuffer = readerOutput.copyNextSampleBuffer() {
                        writerInput.append(sampleBuffer)
                    } else {
                        writerInput.markAsFinished()
                        continuation.resume()
                        return
                    }
                }
            }
        }

        await writer.finishWriting()

        if writer.status == .failed {
            throw writer.error ?? VidocProjectError.audioExtractionFailed
        }

        return outputURL
    }

    // MARK: - Timeline Persistence

    /// Save the current word blocks to timeline.json (auto-save).
    func saveTimeline() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(wordBlocks)
        try data.write(to: timelineJSONURL, options: .atomic)
    }

    /// Save project metadata.
    func saveMetadata() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        metadata.updatedAt = Date()
        let data = try encoder.encode(metadata)
        try data.write(to: projectJSONURL, options: .atomic)
    }

    /// Auto-save: called after each edit operation.
    func autoSave() {
        try? saveTimeline()
    }
}

// MARK: - Supporting Types

struct ProjectMetadata: Codable {
    let id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
}

enum VidocProjectError: LocalizedError {
    case noSourceVideo
    case noAudioTrack
    case audioExtractionFailed
    case bundleNotFound

    var errorDescription: String? {
        switch self {
        case .noSourceVideo: return "项目中没有源视频文件"
        case .noAudioTrack: return "视频中没有音频轨道"
        case .audioExtractionFailed: return "音频提取失败"
        case .bundleNotFound: return "项目文件不存在"
        }
    }
}
