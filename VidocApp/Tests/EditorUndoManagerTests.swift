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

        // Delete — block is physically removed
        vm.deleteBlock(vm.wordBlocks[0])
        XCTAssertEqual(vm.wordBlocks.count, 1)
        XCTAssertNil(vm.wordBlocks.first(where: { $0.id == blockId }))

        // Undo — block is re-inserted
        vm.undoManager.undo()
        XCTAssertEqual(vm.wordBlocks.count, 2)
        XCTAssertNotNil(vm.wordBlocks.first(where: { $0.id == blockId }))

        // Redo — block is removed again
        vm.undoManager.redo()
        XCTAssertEqual(vm.wordBlocks.count, 1)
        XCTAssertNil(vm.wordBlocks.first(where: { $0.id == blockId }))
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

        // Delete all fillers — physically removed
        vm.deleteAllFillers()
        XCTAssertEqual(vm.wordBlocks.count, 2)
        XCTAssertFalse(vm.wordBlocks.contains(where: { $0.isFiller }))

        // Undo should restore all fillers
        vm.undoManager.undo()
        XCTAssertEqual(vm.wordBlocks.count, 4)
        XCTAssertEqual(vm.wordBlocks.filter(\.isFiller).count, 2)
    }

    func testBuildTimeline_AllRemainingBlocks() {
        let vm = EditorViewModel()
        vm.wordBlocks = [
            WordBlock(text: "A", mediaStart: 0, mediaEnd: 1, sortOrder: 0),
            WordBlock(text: "C", mediaStart: 2, mediaEnd: 3, sortOrder: 1),
        ]

        let timeline = vm.buildTimeline()
        XCTAssertEqual(timeline.count, 2)
        XCTAssertEqual(timeline[0].mediaStart, 0)
        XCTAssertEqual(timeline[1].mediaStart, 2)
    }
}
