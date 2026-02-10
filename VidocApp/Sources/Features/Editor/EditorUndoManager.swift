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

/// Delete (logically) a single word block.
struct DeleteWordCommand: EditCommand {
    let viewModel: EditorViewModel
    let blockId: UUID

    func execute() {
        viewModel.setBlockDeleted(blockId, deleted: true)
    }

    func undo() {
        viewModel.setBlockDeleted(blockId, deleted: false)
    }
}

/// Restore a logically deleted word block.
struct RestoreWordCommand: EditCommand {
    let viewModel: EditorViewModel
    let blockId: UUID

    func execute() {
        viewModel.setBlockDeleted(blockId, deleted: false)
    }

    func undo() {
        viewModel.setBlockDeleted(blockId, deleted: true)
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

/// Batch-delete all filler words.
struct BatchDeleteFillersCommand: EditCommand {
    let viewModel: EditorViewModel
    let blockIds: [UUID]

    func execute() {
        viewModel.setBatchDeleted(blockIds, deleted: true)
    }

    func undo() {
        viewModel.setBatchDeleted(blockIds, deleted: false)
    }
}
