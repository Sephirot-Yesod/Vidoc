import XCTest
@testable import VidocApp

/// Unit tests for the EditorUndoManager and edit commands.
final class EditorUndoManagerTests: XCTestCase {

    func testUndoRedo_DeleteWord() {
        let vm = EditorViewModel()
        vm.wordBlocks = [
            WordBlock(text: "你好", mediaStart: 0.0, mediaEnd: 1.0, sortOrder: 0),
            WordBlock(text: "世界", mediaStart: 1.0, mediaEnd: 2.0, sortOrder: 1),
        ]

        let blockId = vm.wordBlocks[0].id

        // Delete
        vm.deleteBlock(vm.wordBlocks[0])
        XCTAssertTrue(vm.wordBlocks[0].isDeleted)

        // Undo
        vm.undoManager.undo()
        XCTAssertFalse(vm.wordBlocks.first(where: { $0.id == blockId })!.isDeleted)

        // Redo
        vm.undoManager.redo()
        XCTAssertTrue(vm.wordBlocks.first(where: { $0.id == blockId })!.isDeleted)
    }

    func testUndoRedo_TrimWord() {
        let vm = EditorViewModel()
        vm.wordBlocks = [
            WordBlock(text: "测试", mediaStart: 1.0, mediaEnd: 2.0, sortOrder: 0),
        ]

        let blockId = vm.wordBlocks[0].id

        // Trim
        vm.trimBlock(blockId, newStart: 1.2, newEnd: 1.8)
        XCTAssertEqual(vm.wordBlocks[0].mediaStart, 1.2, accuracy: 0.001)
        XCTAssertEqual(vm.wordBlocks[0].mediaEnd, 1.8, accuracy: 0.001)

        // Undo
        vm.undoManager.undo()
        XCTAssertEqual(vm.wordBlocks[0].mediaStart, 1.0, accuracy: 0.001)
        XCTAssertEqual(vm.wordBlocks[0].mediaEnd, 2.0, accuracy: 0.001)
    }

    func testBatchDeleteFillers() {
        let vm = EditorViewModel()
        vm.wordBlocks = [
            WordBlock(text: "大家好", mediaStart: 0, mediaEnd: 1, sortOrder: 0),
            WordBlock(text: "呃", mediaStart: 1, mediaEnd: 1.5, isFiller: true, sortOrder: 1),
            WordBlock(text: "今天", mediaStart: 1.5, mediaEnd: 2, sortOrder: 2),
            WordBlock(text: "那个", mediaStart: 2, mediaEnd: 2.5, isFiller: true, sortOrder: 3),
        ]

        vm.deleteAllFillers()

        let deletedCount = vm.wordBlocks.filter(\.isDeleted).count
        XCTAssertEqual(deletedCount, 2)

        // Undo should restore all fillers
        vm.undoManager.undo()
        let deletedAfterUndo = vm.wordBlocks.filter(\.isDeleted).count
        XCTAssertEqual(deletedAfterUndo, 0)
    }

    func testBuildTimeline_ExcludesDeleted() {
        let vm = EditorViewModel()
        vm.wordBlocks = [
            WordBlock(text: "A", mediaStart: 0, mediaEnd: 1, sortOrder: 0),
            WordBlock(text: "B", mediaStart: 1, mediaEnd: 2, isDeleted: true, sortOrder: 1),
            WordBlock(text: "C", mediaStart: 2, mediaEnd: 3, sortOrder: 2),
        ]

        let timeline = vm.buildTimeline()
        XCTAssertEqual(timeline.count, 2)
        XCTAssertEqual(timeline[0].mediaStart, 0)
        XCTAssertEqual(timeline[1].mediaStart, 2)
    }
}
