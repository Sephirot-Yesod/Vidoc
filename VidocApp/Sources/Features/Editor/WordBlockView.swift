import SwiftUI

/// A single word block in the magnetic text strip.
/// Supports selection, trimming, preview, delete, and drag reorder.
struct WordBlockView: View {
    let block: WordBlock
    let isSelected: Bool
    let isActive: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void
    let onRestore: () -> Void
    let onTrim: (Double, Double) -> Void
    let onPreview: () -> Void
    let onStopPreview: () -> Void

    @State private var isHovering = false
    @State private var isDraggingLeft = false
    @State private var isDraggingRight = false
    @State private var trimOffsetLeft: CGFloat = 0
    @State private var trimOffsetRight: CGFloat = 0
    @State private var isLooping = false

    /// Pixels per second for the trim handle conversion.
    private let pixelsPerSecond: CGFloat = 100.0

    var body: some View {
        HStack(spacing: 0) {
            // Left trim handle
            trimHandle(edge: .leading)

            // Main content area
            HStack(spacing: 8) {
                // Speaker label
                if let speaker = block.speakerLabel {
                    Text(speaker)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(.quaternary)
                        .cornerRadius(4)
                }

                // Word text
                Text(block.text)
                    .font(.body)
                    .strikethrough(block.isDeleted)
                    .foregroundStyle(block.isDeleted ? .tertiary : .primary)

                Spacer()

                // Time display
                Text(formatTimeRange(block.mediaStart, block.mediaEnd))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.tertiary)

                // Action buttons (visible on hover)
                if isHovering || isSelected {
                    HStack(spacing: 4) {
                        // Preview / loop button
                        Button(action: {
                            if isLooping {
                                isLooping = false
                                onStopPreview()
                            } else {
                                isLooping = true
                                onPreview()
                            }
                        }) {
                            Image(systemName: isLooping ? "stop.fill" : "play.fill")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .help("试听该片段")

                        // Delete / restore button
                        if block.isDeleted {
                            Button(action: onRestore) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("恢复")
                        } else {
                            Button(action: onDelete) {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("删除")
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            // Right trim handle
            trimHandle(edge: .trailing)
        }
        .background(backgroundColor)
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(borderColor, lineWidth: isSelected ? 2 : (isActive ? 1.5 : 0))
        )
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture {
            onSelect()
        }
        .opacity(block.isDeleted ? 0.5 : 1.0)
        // Filler word indicator
        .overlay(alignment: .topLeading) {
            if block.isFiller && !block.isDeleted {
                Circle()
                    .fill(.orange)
                    .frame(width: 6, height: 6)
                    .offset(x: -2, y: -2)
            }
        }
    }

    // MARK: - Trim Handle

    @ViewBuilder
    private func trimHandle(edge: HorizontalEdge) -> some View {
        let isDragging = edge == .leading ? isDraggingLeft : isDraggingRight

        Rectangle()
            .fill(isDragging ? Color.accentColor : Color.clear)
            .frame(width: 6)
            .overlay {
                if isHovering || isDragging {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.secondary)
                        .frame(width: 2, height: 16)
                }
            }
            .contentShape(Rectangle())
            .cursor(.resizeLeftRight)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if edge == .leading {
                            isDraggingLeft = true
                            trimOffsetLeft = value.translation.width
                        } else {
                            isDraggingRight = true
                            trimOffsetRight = value.translation.width
                        }
                    }
                    .onEnded { _ in
                        // Convert pixel offset to time offset
                        let timeOffsetLeft = Double(trimOffsetLeft) / pixelsPerSecond
                        let timeOffsetRight = Double(trimOffsetRight) / pixelsPerSecond

                        let newStart = max(0, block.mediaStart + timeOffsetLeft)
                        let newEnd = block.mediaEnd + timeOffsetRight

                        if newStart < newEnd {
                            onTrim(newStart, newEnd)
                        }

                        isDraggingLeft = false
                        isDraggingRight = false
                        trimOffsetLeft = 0
                        trimOffsetRight = 0
                    }
            )
    }

    // MARK: - Styling

    private var backgroundColor: Color {
        if isActive {
            return Color.accentColor.opacity(0.15)
        } else if isSelected {
            return Color.accentColor.opacity(0.1)
        } else if isHovering {
            return Color.primary.opacity(0.05)
        }
        return Color.clear
    }

    private var borderColor: Color {
        if isSelected {
            return .accentColor
        } else if isActive {
            return .accentColor.opacity(0.5)
        }
        return .clear
    }

    private func formatTimeRange(_ start: Double, _ end: Double) -> String {
        "\(formatTime(start))-\(formatTime(end))"
    }

    private func formatTime(_ seconds: Double) -> String {
        let m = Int(seconds) / 60
        let s = Int(seconds) % 60
        let ms = Int((seconds.truncatingRemainder(dividingBy: 1)) * 10)
        return String(format: "%d:%02d.%d", m, s, ms)
    }
}

// MARK: - Cursor Extension

extension View {
    func cursor(_ cursor: NSCursor) -> some View {
        onHover { inside in
            if inside {
                cursor.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}
