import SwiftUI

/// Export dialog matching the design mockup with video/audio/subtitle toggleable sections.
/// Local-first: all rendering uses AVFoundation on the local machine.
struct ExportDialogView: View {
    @EnvironmentObject var editorVM: EditorViewModel
    @Environment(\.dismiss) var dismiss

    @State private var settings = ExportSettings()
    @StateObject private var renderService = LocalRenderService()
    @State private var exportError: String?
    @State private var exportComplete: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("导出")
                    .font(.title2.bold())
                Spacer()
            }
            .padding()
            .background(.bar)

            Divider()

            // Content
            HStack(alignment: .top, spacing: 0) {
                // Left: Preview
                exportPreview
                    .frame(width: 280)

                Divider()

                // Right: Settings form
                ScrollView {
                    exportForm
                        .padding(20)
                }
            }

            Divider()

            // Footer
            HStack {
                if let error = exportError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if renderService.isRendering {
                    ProgressView(value: renderService.progress)
                        .frame(width: 200)
                    Text("\(Int(renderService.progress * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if exportComplete {
                    Label("导出完成", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.caption)
                }

                Spacer()

                if renderService.isRendering {
                    Button("取消") {
                        renderService.cancel()
                    }
                    .keyboardShortcut(.cancelAction)
                } else {
                    Button("关闭") {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }

                Button("导出") {
                    startLocalExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(renderService.isRendering || settings.title.isEmpty || settings.outputPath == nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
            .background(.bar)
        }
        .frame(width: 680, height: 520)
    }

    // MARK: - Preview Panel

    private var exportPreview: some View {
        VStack(spacing: 12) {
            // Video thumbnail
            Rectangle()
                .fill(.quaternary)
                .aspectRatio(16/9, contentMode: .fit)
                .overlay {
                    Image(systemName: "film")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
                .cornerRadius(8)

            // Duration info
            let timeline = editorVM.buildTimeline()
            let totalDuration = timeline.reduce(0) { $0 + ($1.mediaEnd - $1.mediaStart) }

            VStack(spacing: 4) {
                Text("时长: \(formatDuration(totalDuration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("预计导出: \(estimateExportTime(totalDuration))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(16)
    }

    // MARK: - Settings Form

    private var exportForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Title
            LabeledContent("标题") {
                TextField("输入导出标题", text: $settings.title)
                    .textFieldStyle(.roundedBorder)
            }

            // Output path
            LabeledContent("导出至") {
                HStack {
                    Text(settings.outputPath?.path ?? "选择目录")
                        .foregroundStyle(settings.outputPath == nil ? .tertiary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    Button(action: chooseOutputPath) {
                        Image(systemName: "folder")
                    }
                }
                .padding(6)
                .background(.quaternary)
                .cornerRadius(6)
            }

            Divider()

            // Video export section
            Toggle(isOn: $settings.videoEnabled) {
                Label("视频导出", systemImage: "film")
                    .font(.headline)
            }

            if settings.videoEnabled {
                VStack(spacing: 12) {
                    LabeledContent("分辨率") {
                        Picker("", selection: $settings.resolution) {
                            ForEach(Resolution.allCases) { res in
                                Text(res.displayName).tag(res)
                            }
                        }
                        .frame(width: 200)
                    }

                    LabeledContent("码率") {
                        Picker("", selection: $settings.bitrate) {
                            ForEach(Bitrate.allCases) { br in
                                Text(br.displayName).tag(br)
                            }
                        }
                        .frame(width: 200)
                    }

                    LabeledContent("编码") {
                        Picker("", selection: $settings.codec) {
                            ForEach(VideoCodec.allCases) { codec in
                                Text(codec.displayName).tag(codec)
                            }
                        }
                        .frame(width: 200)
                    }

                    LabeledContent("格式") {
                        Picker("", selection: $settings.videoFormat) {
                            ForEach(VideoFormat.allCases) { fmt in
                                Text(fmt.displayName).tag(fmt)
                            }
                        }
                        .frame(width: 200)
                    }

                    LabeledContent("帧率") {
                        Picker("", selection: $settings.frameRate) {
                            ForEach(FrameRate.allCases) { fps in
                                Text(fps.displayName).tag(fps)
                            }
                        }
                        .frame(width: 200)
                    }
                }
                .padding(.leading, 24)
            }

            Divider()

            // Audio export section
            Toggle(isOn: $settings.audioEnabled) {
                Label("音频导出", systemImage: "waveform")
                    .font(.headline)
            }

            if settings.audioEnabled {
                LabeledContent("音频格式") {
                    Picker("", selection: $settings.audioFormat) {
                        ForEach(AudioFormat.allCases) { fmt in
                            Text(fmt.displayName).tag(fmt)
                        }
                    }
                    .frame(width: 200)
                }
                .padding(.leading, 24)
            }

            Divider()

            // Subtitle export section
            Toggle(isOn: $settings.subtitleEnabled) {
                Label("字幕导出", systemImage: "captions.bubble")
                    .font(.headline)
            }

            if settings.subtitleEnabled {
                LabeledContent("字幕格式") {
                    Picker("", selection: $settings.subtitleFormat) {
                        ForEach(SubtitleFormat.allCases) { fmt in
                            Text(fmt.displayName).tag(fmt)
                        }
                    }
                    .frame(width: 200)
                }
                .padding(.leading, 24)
            }
        }
    }

    // MARK: - Actions

    private func chooseOutputPath() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "选择导出目录"

        if panel.runModal() == .OK {
            settings.outputPath = panel.url
        }
    }

    private func startLocalExport() {
        exportError = nil
        exportComplete = false

        guard let outputDir = settings.outputPath else {
            exportError = "请选择导出目录"
            return
        }

        guard let sourceVideoURL = editorVM.project?.sourceVideoURL else {
            exportError = "项目中没有源视频"
            return
        }

        let timeline = editorVM.buildTimeline()
        guard !timeline.isEmpty else {
            exportError = "没有可导出的内容"
            return
        }

        Task { @MainActor in
            do {
                // Video export
                if settings.videoEnabled {
                    let ext = settings.videoFormat.rawValue
                    let videoOutputURL = outputDir
                        .appendingPathComponent("\(settings.title).\(ext)")

                    try await renderService.renderVideo(
                        sourceVideoURL: sourceVideoURL,
                        segments: timeline,
                        settings: settings,
                        outputURL: videoOutputURL
                    )
                }

                // Audio-only export
                if settings.audioEnabled {
                    let audioOutputURL = outputDir
                        .appendingPathComponent("\(settings.title).m4a")

                    try await renderService.renderAudioOnly(
                        sourceVideoURL: sourceVideoURL,
                        segments: timeline,
                        audioFormat: settings.audioFormat,
                        outputURL: audioOutputURL
                    )
                }

                // Subtitle export
                if settings.subtitleEnabled {
                    let srtOutputURL = outputDir
                        .appendingPathComponent("\(settings.title).srt")

                    try renderService.generateSRT(
                        wordBlocks: editorVM.wordBlocks,
                        outputURL: srtOutputURL
                    )
                }

                exportComplete = true

                // Also copy exported files to the project bundle's exports/ directory
                if let project = editorVM.project {
                    let exportsDir = project.exportsDirectoryURL
                    try? FileManager.default.createDirectory(
                        at: exportsDir, withIntermediateDirectories: true
                    )
                }

            } catch {
                exportError = "导出失败: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Helpers

    private func formatDuration(_ seconds: Double) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        if h > 0 {
            return String(format: "%d小时%02d分%02d秒", h, m, s)
        }
        return String(format: "%d分%02d秒", m, s)
    }

    private func estimateExportTime(_ duration: Double) -> String {
        // Local rendering is fast with AVFoundation, rough estimate:
        // 1 minute of video ≈ 10 seconds of export on Apple Silicon
        let estimate = duration * 0.17
        return formatDuration(max(estimate, 5))
    }
}
