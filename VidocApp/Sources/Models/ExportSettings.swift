import Foundation

/// Export configuration matching the export dialog UI.
/// All export happens locally via AVFoundation — no server interaction.
struct ExportSettings: Codable {
    var title: String = ""
    var outputPath: URL?

    // Video export
    var videoEnabled: Bool = true
    var resolution: Resolution = .p1080
    var bitrate: Bitrate = .medium
    var codec: VideoCodec = .h264
    var videoFormat: VideoFormat = .mp4
    var frameRate: FrameRate = .fps30

    // Audio export
    var audioEnabled: Bool = false
    var audioFormat: AudioFormat = .mp3

    // Subtitle export
    var subtitleEnabled: Bool = false
    var subtitleFormat: SubtitleFormat = .srt
}

// MARK: - Video Options

enum Resolution: String, Codable, CaseIterable, Identifiable {
    case p720 = "720p"
    case p1080 = "1080p"
    case p4k = "4k"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .p720: return "720P"
        case .p1080: return "1080P"
        case .p4k: return "4K"
        }
    }
}

enum Bitrate: String, Codable, CaseIterable, Identifiable {
    case low = "low"
    case medium = "medium"
    case high = "high"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .low: return "低码率"
        case .medium: return "中码率"
        case .high: return "高码率"
        }
    }

    var value: String {
        switch self {
        case .low: return "8M"
        case .medium: return "20M"
        case .high: return "50M"
        }
    }
}

enum VideoCodec: String, Codable, CaseIterable, Identifiable {
    case h264 = "h264"
    case hevc = "hevc"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        }
    }
}

enum VideoFormat: String, Codable, CaseIterable, Identifiable {
    case mp4 = "mp4"
    case mov = "mov"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mp4: return "MP4"
        case .mov: return "MOV"
        }
    }
}

enum FrameRate: Int, Codable, CaseIterable, Identifiable {
    case fps30 = 30
    case fps60 = 60

    var id: Int { rawValue }

    var displayName: String {
        "\(rawValue)fps"
    }
}

// MARK: - Audio Options

enum AudioFormat: String, Codable, CaseIterable, Identifiable {
    case mp3 = "mp3"
    case wav = "wav"
    case aac = "aac"

    var id: String { rawValue }

    var displayName: String {
        rawValue.uppercased()
    }
}

// MARK: - Subtitle Options

enum SubtitleFormat: String, Codable, CaseIterable, Identifiable {
    case srt = "srt"

    var id: String { rawValue }

    var displayName: String {
        rawValue.uppercased()
    }
}
