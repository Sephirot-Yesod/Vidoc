import Foundation

/// A single word/phrase block from the ASR transcription.
/// This is the atomic unit of the magnetic text strip editor.
struct WordBlock: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var text: String
    var speakerLabel: String?
    var mediaStart: Double      // Start time in source video (seconds)
    var mediaEnd: Double        // End time in source video (seconds)
    var isDeleted: Bool         // Logical delete (grayed out, excluded from export)
    var isFiller: Bool          // Filler word ("呃", "嗯", "那个", etc.)
    var sortOrder: Int          // Display ordering (for drag reorder)

    init(
        id: UUID = UUID(),
        text: String,
        speakerLabel: String? = nil,
        mediaStart: Double,
        mediaEnd: Double,
        isDeleted: Bool = false,
        isFiller: Bool = false,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.text = text
        self.speakerLabel = speakerLabel
        self.mediaStart = mediaStart
        self.mediaEnd = mediaEnd
        self.isDeleted = isDeleted
        self.isFiller = isFiller
        self.sortOrder = sortOrder
    }

    /// Duration of this word block in seconds.
    var duration: Double {
        mediaEnd - mediaStart
    }

    /// Known Chinese filler words to auto-detect.
    static let fillerPatterns: Set<String> = [
        "呃", "嗯", "啊", "那个", "就是", "然后", "所以说", "这个"
    ]

    /// Check if this word's text matches a known filler pattern.
    static func isFiller(text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return fillerPatterns.contains(trimmed)
    }
}
