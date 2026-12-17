import AppKit

/// A small dark pill above the pointer. It names the layout that was just activated, or shows a hint.
@MainActor
final class LayoutBadge {
    private let panel: NSPanel
    private let pill = NSView()
    private let label = NSTextField(labelWithString: "")
    private var hideTask: Task<Void, Never>?
    private let horizontalPadding: CGFloat = 28

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        pill.wantsLayer = true
        pill.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        pill.layer?.borderWidth = 1
        pill.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        label.alignment = .center
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
        ])
        panel.contentView = pill
    }

    /// Shows `text` above the pointer. A nil `hideAfter` keeps it up until `dismiss()`.
    func show(_ text: String, near point: NSPoint, fontSize: CGFloat = 22, hideAfter delay: TimeInterval? = 1.0) {
        hideTask?.cancel()
        label.stringValue = text
        label.font = .systemFont(ofSize: fontSize, weight: .semibold)

        let textSize = label.intrinsicContentSize
        let size = NSSize(
            width: max(fontSize * 4, ceil(textSize.width) + horizontalPadding * 2),
            height: (fontSize * 3).rounded()
        )
        pill.layer?.cornerRadius = size.height / 2
        panel.setFrame(NSRect(origin: placement(for: size, near: point), size: size), display: false)
        panel.orderFrontRegardless()

        guard let delay else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }

    func dismiss() {
        hideTask?.cancel()
        panel.orderOut(nil)
    }

    /// Centers the badge a little above the pointer, keeping it on the same screen.
    private func placement(for size: NSSize, near point: NSPoint) -> NSPoint {
        let visible = (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(origin: .zero, size: NSSize(width: size.width * 3, height: size.height * 3))
        let x = min(max(point.x - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        let y = min(max(point.y + 22, visible.minY + 8), visible.maxY - size.height - 8)
        return NSPoint(x: x, y: y)
    }
}
