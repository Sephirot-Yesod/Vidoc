import SwiftUI
import Combine
import AppKit

/// Central view model for the text-driven editor.
/// Local-first architecture: all editing and persistence happens on disk via VidocProject.
/// Only ASR transcription goes through the backend API.
final class EditorViewModel: ObservableObject {
    // MARK: - Published State

    @Published var wordBlocks: [WordBlock] = []
    @Published var selectedBlockId: UUID?
    @Published var isProcessing: Bool = false
    @Published var processingStatus: String = ""
    @Published var showExportSheet: Bool = false
    @Published var exportSettings = ExportSettings()

    // Sub-ViewModels
    let playerVM = VideoPlayerViewModel()
    let undoManager = EditorUndoManager()

    /// The current project bundle (local-first).
    @Published var project: VidocProject?

    private let apiClient = APIClient.shared
    private var cancellables = Set<AnyCancellable>()
    private var pollingTimer: Timer?

    var hasProject: Bool {
        project != nil
    }

    init() {
        setupNotifications()
    }

    // MARK: - Video Import (Local-First)

    /// Open a file dialog to import a video file.
    func importVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .mpeg4Movie, .quickTimeMovie, .movie, .video, .avi
        ]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择要编辑的视频文件"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task { @MainActor in
            do {
                isProcessing = true
                processingStatus = "正在创建项目..."

                // 1. Choose save location for .vidoc bundle
                let bundleDir = chooseBundleDirectory() ?? defaultProjectsDirectory()

                // 2. Create .vidoc bundle
                let title = url.deletingPathExtension().lastPathComponent
                let vidocProject = try VidocProject.create(title: title, in: bundleDir)

                // 3. Copy video into bundle's media/ directory
                processingStatus = "正在导入视频..."
                try vidocProject.importVideo(from: url)

                self.project = vidocProject

                // 4. Load video into AVPlayer from local path
                if let videoURL = vidocProject.sourceVideoURL {
                    playerVM.loadVideo(url: videoURL)
                }

                // 5. Extract audio locally using AVFoundation
                processingStatus = "正在提取音频..."
                let audioURL = try await vidocProject.extractAudio()

                // 6. Upload audio to backend for ASR transcription
                processingStatus = "正在上传音频进行语音识别..."
                let response = try await apiClient.transcribeAudio(fileURL: audioURL)

                // 7. Poll for ASR results
                processingStatus = "正在识别语音..."
                startPollingTranscription(taskId: response.taskId)

            } catch {
                isProcessing = false
                processingStatus = "处理失败: \(error.localizedDescription)"
            }
        }
    }

    /// Open an existing .vidoc project bundle.
    func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.folder]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.message = "选择 .vidoc 项目文件"

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let vidocProject = try VidocProject.open(at: url)
            self.project = vidocProject
            self.wordBlocks = vidocProject.wordBlocks
            self.playerVM.wordBlocks = vidocProject.wordBlocks

            if let videoURL = vidocProject.sourceVideoURL {
                playerVM.loadVideo(url: videoURL)
            }
        } catch {
            processingStatus = "打开项目失败: \(error.localizedDescription)"
        }
    }

    /// Poll the backend for transcription status.
    private func startPollingTranscription(taskId: String) {
        pollingTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                do {
                    let result = try await self.apiClient.getTranscriptionStatus(taskId: taskId)

                    switch result.status {
                    case "completed":
                        self.pollingTimer?.invalidate()
                        self.pollingTimer = nil

                        // Convert API word blocks to model
                        if let payloads = result.wordBlocks {
                            let blocks = payloads.map { payload in
                                WordBlock(
                                    text: payload.text,
                                    speakerLabel: payload.speakerLabel,
                                    mediaStart: payload.mediaStart,
                                    mediaEnd: payload.mediaEnd,
                                    isDeleted: false,
                                    isFiller: payload.isFiller,
                                    sortOrder: payload.sortOrder
                                )
                            }
                            self.wordBlocks = blocks
                            self.playerVM.wordBlocks = blocks

                            // Save to local project bundle
                            self.project?.wordBlocks = blocks
                            self.project?.status = .ready
                            self.project?.autoSave()
                        }

                        self.isProcessing = false
                        self.processingStatus = ""

                    case "failed":
                        self.pollingTimer?.invalidate()
                        self.pollingTimer = nil
                        self.isProcessing = false
                        self.processingStatus = "语音识别失败: \(result.errorMessage ?? "未知错误")"
                        self.project?.status = .failed

                    default:
                        // Still processing, continue polling
                        break
                    }
                } catch {
                    // Network error, continue polling
                }
            }
        }
    }

    // MARK: - Word Block Operations

    /// Select a word block and sync the video player.
    func selectBlock(_ block: WordBlock) {
        selectedBlockId = block.id
        playerVM.seekToWordBlock(block)
    }

    /// Permanently delete a word block (removed from list, Cmd+Z to undo).
    /// Also skips the video past the deleted time range immediately.
    func deleteBlock(_ block: WordBlock) {
        let deletedStart = block.mediaStart
        let deletedEnd = block.mediaEnd

        let command = DeleteWordCommand(
            viewModel: self,
            blockId: block.id
        )
        undoManager.perform(command)
        autoSave()

        // If the playhead is currently in the deleted block's time range,
        // immediately seek past it to the next block.
        if playerVM.currentTime >= deletedStart && playerVM.currentTime < deletedEnd {
            // Find the next block after the deleted range
            let nextBlock = wordBlocks
                .sorted(by: { $0.mediaStart < $1.mediaStart })
                .first(where: { $0.mediaStart >= deletedEnd })
            if let next = nextBlock {
                playerVM.seek(to: next.mediaStart)
            } else if let lastBlock = wordBlocks.last {
                playerVM.seek(to: lastBlock.mediaStart)
            }
        }
    }

    /// Trim a word block's start/end times.
    func trimBlock(_ blockId: UUID, newStart: Double, newEnd: Double) {
        guard let index = wordBlocks.firstIndex(where: { $0.id == blockId }) else { return }
        let oldStart = wordBlocks[index].mediaStart
        let oldEnd = wordBlocks[index].mediaEnd
        let command = TrimWordCommand(
            viewModel: self,
            blockId: blockId,
            oldStart: oldStart,
            oldEnd: oldEnd,
            newStart: newStart,
            newEnd: newEnd
        )
        undoManager.perform(command)
        autoSave()
    }

    /// Reorder word blocks by moving from one index to another.
    func moveBlock(from source: IndexSet, to destination: Int) {
        let command = ReorderWordsCommand(
            viewModel: self,
            source: source,
            destination: destination
        )
        undoManager.perform(command)
        autoSave()
    }

    /// Batch-delete all filler words.
    func deleteAllFillers() {
        let fillerIds = wordBlocks.filter { $0.isFiller }.map(\.id)
        guard !fillerIds.isEmpty else { return }
        let command = BatchDeleteCommand(viewModel: self, blockIds: fillerIds)
        undoManager.perform(command)
        autoSave()

        // If playhead is now in a gap, seek to the nearest remaining block
        playerVM.seekPastDeletedRangeIfNeeded()
    }

    /// Build the timeline segments for export (all remaining blocks in order).
    func buildTimeline() -> [TimelineSegment] {
        wordBlocks
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { TimelineSegment(mediaStart: $0.mediaStart, mediaEnd: $0.mediaEnd) }
    }

    // MARK: - Local Auto-Save

    /// Save the current timeline to the local .vidoc bundle (no API call).
    private func autoSave() {
        project?.wordBlocks = wordBlocks
        project?.autoSave()
    }

    // MARK: - Undo / Redo Notifications

    private func setupNotifications() {
        NotificationCenter.default.publisher(for: .editorUndo)
            .sink { [weak self] _ in
                self?.undoManager.undo()
                self?.autoSave()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .editorRedo)
            .sink { [weak self] _ in
                self?.undoManager.redo()
                self?.autoSave()
            }
            .store(in: &cancellables)
    }

    // MARK: - Internal Mutation (used by Commands)

    /// Physically remove a block from the array.
    func removeBlock(_ blockId: UUID) {
        wordBlocks.removeAll { $0.id == blockId }
        refreshSortOrders()
        playerVM.wordBlocks = wordBlocks
    }

    /// Re-insert a block at a specific index (for undo).
    func insertBlock(_ block: WordBlock, at index: Int) {
        let safeIndex = min(index, wordBlocks.count)
        wordBlocks.insert(block, at: safeIndex)
        refreshSortOrders()
        playerVM.wordBlocks = wordBlocks
    }

    func setBlockTrim(_ blockId: UUID, start: Double, end: Double) {
        if let index = wordBlocks.firstIndex(where: { $0.id == blockId }) {
            wordBlocks[index].mediaStart = start
            wordBlocks[index].mediaEnd = end
            playerVM.wordBlocks = wordBlocks
        }
    }

    func applyMove(from source: IndexSet, to destination: Int) {
        wordBlocks.move(fromOffsets: source, toOffset: destination)
        refreshSortOrders()
        playerVM.wordBlocks = wordBlocks
    }

    /// Update sortOrder on all blocks to match their current array position.
    private func refreshSortOrders() {
        for index in wordBlocks.indices {
            wordBlocks[index].sortOrder = index
        }
    }

    // MARK: - Helpers

    private func chooseBundleDirectory() -> URL? {
        // For simplicity, use the default directory.
        // A save panel could be shown here if desired.
        return nil
    }

    private func defaultProjectsDirectory() -> URL {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let vidocDir = documentsURL.appendingPathComponent("Vidoc")
        try? FileManager.default.createDirectory(at: vidocDir, withIntermediateDirectories: true)
        return vidocDir
    }
}
