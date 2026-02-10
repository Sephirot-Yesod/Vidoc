import SwiftUI

/// The main dual-pane editor layout: video player on the left, magnetic text strip on the right.
struct EditorSplitView: View {
    @EnvironmentObject var editorVM: EditorViewModel

    var body: some View {
        HSplitView {
            // Left pane: Video Player
            VStack(spacing: 0) {
                VideoPlayerView(viewModel: editorVM.playerVM)

                // Processing overlay
                if editorVM.isProcessing {
                    VStack(spacing: 12) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text(editorVM.processingStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(8)
                }
            }
            .frame(minWidth: 400)

            // Right pane: Magnetic Text Strip Editor
            VStack(spacing: 0) {
                // Toolbar
                EditorToolbar()
                    .environmentObject(editorVM)

                Divider()

                // Word block list
                MagneticTextStripView()
                    .environmentObject(editorVM)
            }
            .frame(minWidth: 300)
        }
    }
}

/// Toolbar above the text strip with action buttons.
struct EditorToolbar: View {
    @EnvironmentObject var editorVM: EditorViewModel

    var body: some View {
        HStack(spacing: 12) {
            Button(action: { editorVM.undoManager.undo() }) {
                Label("撤销", systemImage: "arrow.uturn.backward")
            }
            .disabled(!editorVM.undoManager.canUndo)
            .help("撤销 (Cmd+Z)")

            Button(action: { editorVM.undoManager.redo() }) {
                Label("重做", systemImage: "arrow.uturn.forward")
            }
            .disabled(!editorVM.undoManager.canRedo)
            .help("重做 (Shift+Cmd+Z)")

            Divider()
                .frame(height: 20)

            Button(action: { editorVM.deleteAllFillers() }) {
                Label("删除语气词", systemImage: "wand.and.stars")
            }
            .help("一键隐藏语气词（呃、那个等）")

            Spacer()

            // Auto-save indicator (local-first: saves automatically)
            if editorVM.hasProject {
                Label("自动保存", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .buttonStyle(.borderless)
    }
}
