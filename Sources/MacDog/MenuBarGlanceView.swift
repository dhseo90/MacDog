import AppKit

@MainActor
final class MenuBarGlanceView: NSView {
    private static let height = max(MenuBarIconRenderer.imageSize.height, 22)
    private var image: NSImage?
    private var label: NSAttributedString?
    private var placement = MenuBarWeeklyRemainingLabel.placement(
        percentText: nil, imageSize: .zero, height: MenuBarGlanceView.height
    )

    /// Returns true only when the status item may need resizing.
    @discardableResult
    func update(percentText: String?, image: NSImage?) -> Bool {
        let textChanged = label?.string != percentText
        guard textChanged || self.image !== image else { return false }
        let geometryChanged = textChanged || self.image?.size != image?.size
        self.image = image
        if textChanged {
            label = percentText.map(MenuBarWeeklyRemainingLabel.attributedPercent)
            setAccessibilityLabel(percentText)
        }
        if geometryChanged {
            placement = MenuBarWeeklyRemainingLabel.placement(
                percentText: percentText, imageSize: image?.size ?? .zero, height: Self.height
            )
            invalidateIntrinsicContentSize()
        }
        needsDisplay = true
        return geometryChanged
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: placement.width, height: Self.height)
    }

    // AppKit snapshots a status item repeatedly if laying out child controls
    // invalidates its contents. Keep drawing side-effect free and use one view.
    override func draw(_ dirtyRect: NSRect) {
        let offset = ((bounds.height - Self.height) / 2).rounded()
        if let label, let rect = placement.percent {
            label.draw(at: NSPoint(
                x: rect.minX + MenuBarWeeklyRemainingLabel.percentFieldHorizontalPadding / 2,
                y: rect.minY + offset + MenuBarWeeklyRemainingLabel.percentFieldVerticalPadding / 2
            ))
        }
        image?.draw(in: placement.image.offsetBy(dx: 0, dy: offset))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
