import SwiftUI

/// The magnetic text strip: a scrollable list of draggable word blocks.
struct MagneticTextStripView: View {
    @EnvironmentObject var editorVM: EditorViewModel

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(editorVM.wordBlocks) { block in
                    WordBlockView(
                        block: block,
                        isSelected: editorVM.selectedBlockId == block.id,
                        isActive: editorVM.playerVM.activeWordBlockId == block.id,
                        onSelect: { editorVM.selectBlock(block) },
                        onDelete: { editorVM.deleteBlock(block) },
                        onRestore: { editorVM.restoreBlock(block) },
                        onTrim: { newStart, newEnd in
                            editorVM.trimBlock(block.id, newStart: newStart, newEnd: newEnd)
                        },
                        onPreview: { editorVM.playerVM.loopPlayWordBlock(block) },
                        onStopPreview: { editorVM.playerVM.stopLoop() }
                    )
                    .id(block.id)
                    .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                    .listRowSeparator(.hidden)
                }
                .onMove { source, destination in
                    editorVM.moveBlock(from: source, to: destination)
                }
            }
            .listStyle(.plain)
            .onChange(of: editorVM.playerVM.activeWordBlockId) { _, newId in
                if let id = newId {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
    }
}
