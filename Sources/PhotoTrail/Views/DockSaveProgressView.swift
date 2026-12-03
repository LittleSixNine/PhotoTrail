import AppKit

@MainActor
final class DockSaveProgressView: NSView {
    private let appIcon = NSApp.applicationIconImage
    private(set) var fraction = 0.0

    static func update(_ fraction: Double?) {
        let tile = NSApp.dockTile
        if let fraction {
            if let view = tile.contentView as? DockSaveProgressView {
                view.fraction = fraction
            } else {
                let view = DockSaveProgressView(frame: NSRect(origin: .zero, size: tile.size))
                view.autoresizingMask = [.width, .height]
                view.fraction = fraction
                tile.contentView = view
            }
        } else {
            guard tile.contentView is DockSaveProgressView else { return }
            tile.contentView = nil
        }
        tile.display()
    }

    override func draw(_ dirtyRect: NSRect) {
        appIcon?.draw(in: bounds)

        let track = NSRect(x: bounds.minX + bounds.width * 0.18,
                           y: bounds.minY + bounds.height * 0.13,
                           width: bounds.width * 0.64, height: bounds.height * 0.075)
        let radius = track.height / 2
        NSColor.black.withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius).fill()

        let fill = NSRect(x: track.minX, y: track.minY, width: track.width * fraction, height: track.height)
        if fill.width > 0 {
            NSColor.systemBlue.setFill()
            NSBezierPath(roundedRect: fill, xRadius: min(radius, fill.width / 2), yRadius: radius).fill()
        }
    }
}
