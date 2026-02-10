import Foundation

// MARK: - Command Protocol

/// Protocol for all editor edit commands supporting undo/redo.
protocol EditCommand {
    func execute()
    func undo()
}

// MARK: - Undo Manager

/// Custom undo/redo manager using the Command pattern.
final class EditorUndoManager: ObservableObject {
    @Published var canUndo: Bool = false
    @Published var canRedo: Bool = false

    private var undoStack: [EditCommand] = []
    private var redoStack: [EditCommand] = []

    /// Execute a command and push it onto the undo stack.
    func perform(_ command: EditCommand) {
        command.execute()
        undoStack.append(command)
        redoStack.removeAll()
        updateState()
    }

    /// Undo the last command.
    func undo() {
        guard let command = undoStack.popLast() else { return }
        command.undo()
        redoStack.append(command)
        updateState()
    }

    /// Redo the last undone command.
    func redo() {
        guard let command = redoStack.popLast() else { return }
        command.execute()
        undoStack.append(command)
        updateState()
    }

    /// Clear all history.
    func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
        updateState()
    }

    private func updateState() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }
}

// MARK: - Concrete Commands

/// Permanently delete a single word block (physically remove it from the array).
/// Stores the removed block and its index so undo can re-insert it.
struct DeleteWordCommand: EditCommand {
    let viewModel: EditorViewModel
    let blockId: UUID

    // Captured on init for undo
    private let removedBlock: WordBlock
    private let removedIndex: Int

    init(viewModel: EditorViewModel, blockId: UUID) {
        self.viewModel = viewModel
        self.blockId = blockId
        // Snapshot the block and its position before removal
        if let index = viewModel.wordBlocks.firstIndex(where: { $0.id == blockId }) {
            self.removedBlock = viewModel.wordBlocks[index]
            self.removedIndex = index
        } else {
            // Fallback — should never happen
            self.removedBlock = WordBlock(text: "", mediaStart: 0, mediaEnd: 0)
            self.removedIndex = 0
        }
    }

    func execute() {
        viewModel.removeBlock(blockId)
    }

    func undo() {
        viewModel.insertBlock(removedBlock, at: removedIndex)
    }
}

/// Batch-delete multiple word blocks (e.g. all filler words).
/// Stores all removed blocks and their indices for undo.
struct BatchDeleteCommand: EditCommand {
    let viewModel: EditorViewModel

    // Captured on init: blocks and their original indices, sorted descending by index
    private let removedEntries: [(index: Int, block: WordBlock)]

    init(viewModel: EditorViewModel, blockIds: [UUID]) {
        self.viewModel = viewModel
        // Capture blocks with their current indices, sorted descending so removal order is safe
        var entries: [(index: Int, block: WordBlock)] = []
        for id in blockIds {
            if let index = viewModel.wordBlocks.firstIndex(where: { $0.id == id }) {
                entries.append((index: index, block: viewModel.wordBlocks[index]))
            }
        }
        self.removedEntries = entries.sorted { $0.index > $1.index }
    }

    func execute() {
        // Remove in reverse index order to keep indices valid
        for entry in removedEntries {
            viewModel.removeBlock(entry.block.id)
        }
    }

    func undo() {
        // Re-insert in forward index order to restore original positions
        for entry in removedEntries.reversed() {
            viewModel.insertBlock(entry.block, at: entry.index)
        }
    }
}

/// Trim a word block's media start/end.
struct TrimWordCommand: EditCommand {
    let viewModel: EditorViewModel
    let blockId: UUID
    let oldStart: Double
    let oldEnd: Double
    let newStart: Double
    let newEnd: Double

    func execute() {
        viewModel.setBlockTrim(blockId, start: newStart, end: newEnd)
    }

    func undo() {
        viewModel.setBlockTrim(blockId, start: oldStart, end: oldEnd)
    }
}

/// Reorder word blocks (drag-and-drop).
struct ReorderWordsCommand: EditCommand {
    let viewModel: EditorViewModel
    let source: IndexSet
    let destination: Int

    // We store the full ordering to reverse
    private var previousOrder: [UUID] = []

    init(viewModel: EditorViewModel, source: IndexSet, destination: Int) {
        self.viewModel = viewModel
        self.source = source
        self.destination = destination
        self.previousOrder = viewModel.wordBlocks.map(\.id)
    }

    func execute() {
        viewModel.applyMove(from: source, to: destination)
    }

    func undo() {
        // Restore previous order
        let currentBlocks = viewModel.wordBlocks
        var reordered: [WordBlock] = []
        for id in previousOrder {
            if let block = currentBlocks.first(where: { $0.id == id }) {
                reordered.append(block)
            }
        }
        viewModel.wordBlocks = reordered
        for (index, _) in viewModel.wordBlocks.enumerated() {
            viewModel.wordBlocks[index].sortOrder = index
        }
        viewModel.playerVM.wordBlocks = viewModel.wordBlocks
    }
}
