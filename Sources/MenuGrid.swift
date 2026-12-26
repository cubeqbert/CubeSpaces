// CubeSpaces – MenuGrid.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Grafische Desktop-Übersicht im Menü

/// Verkleinert ein Bildschirmfoto für die Vorschau-Kacheln.
func makeThumbnail(_ image: CGImage, width: Int = 480) -> CGImage? {
    let height = max(1, Int(Double(width) * Double(image.height) / Double(max(1, image.width))))
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    ctx.interpolationQuality = .medium
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()
}

let thumbnailFolder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/CubeSpaces/Vorschau", isDirectory: true)

func saveThumbnail(_ image: CGImage, index: Int) {
    try? FileManager.default.createDirectory(at: thumbnailFolder, withIntermediateDirectories: true)
    let url = thumbnailFolder.appendingPathComponent("desktop-\(index + 1).png")
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

func loadThumbnails() -> [Int: CGImage] {
    var result: [Int: CGImage] = [:]
    for n in 1...16 {
        let url = thumbnailFolder.appendingPathComponent("desktop-\(n).png")
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            result[n - 1] = image
        }
    }
    return result
}

@MainActor
final class GridView: NSView {
    static let width: CGFloat = 380
    let count: Int
    let cols: Int
    let current: Int?
    let aspect: CGFloat
    var thumbs: [Int: CGImage]
    var hover: Int?
    var onPick: ((Int) -> Void)?
    var onColumns: ((Int) -> Void)?
    var onDesktops: ((Int) -> Void)?

    let pad: CGFloat = 14
    let gap: CGFloat = 8
    let titleHeight: CGFloat = 24
    let controlsHeight: CGFloat = 40

    var rows: Int { count == 0 ? 0 : (count + cols - 1) / cols }

    var tileSize: CGSize {
        let available = GridView.width - 2 * pad - CGFloat(cols - 1) * gap
        var w = available / CGFloat(cols)
        var h = w / aspect
        let maxHeight: CGFloat = 110
        if h > maxHeight { h = maxHeight; w = h * aspect }
        return CGSize(width: w, height: h)
    }

    var gridOrigin: CGPoint {
        let size = tileSize
        let gridWidth = CGFloat(cols) * size.width + CGFloat(cols - 1) * gap
        return CGPoint(x: (GridView.width - gridWidth) / 2, y: titleHeight)
    }

    init(count: Int, cols: Int, current: Int?, aspect: CGFloat, thumbs: [Int: CGImage]) {
        self.count = count
        self.cols = max(1, cols)
        self.current = current
        self.aspect = max(0.3, aspect)
        self.thumbs = thumbs
        super.init(frame: .zero)
        let size = tileSize
        let gridHeight = CGFloat(rows) * size.height + CGFloat(max(0, rows - 1)) * gap
        frame = NSRect(x: 0, y: 0, width: GridView.width, height: titleHeight + gridHeight + controlsHeight + 4)
        addControls(y: titleHeight + gridHeight + 8)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override var isFlipped: Bool { true }

    func makeButton(_ title: String, _ action: Selector, x: CGFloat, y: CGFloat, width: CGFloat) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        button.frame = NSRect(x: x, y: y, width: width, height: 24)
        addSubview(button)
        return button
    }

    func addControls(y: CGFloat) {
        let label = NSTextField(labelWithString: L("Spalten: \(cols)", "Columns: \(cols)"))
        label.font = NSFont.systemFont(ofSize: 12)
        label.frame = NSRect(x: pad, y: y + 4, width: 70, height: 17)
        addSubview(label)
        _ = makeButton("−", #selector(columnsMinus), x: pad + 70, y: y, width: 34)
        _ = makeButton("+", #selector(columnsPlus), x: pad + 106, y: y, width: 34)
        _ = makeButton("− Desktop", #selector(desktopMinus), x: GridView.width - pad - 196, y: y, width: 94)
        _ = makeButton("+ Desktop", #selector(desktopPlus), x: GridView.width - pad - 98, y: y, width: 98)
    }

    @objc func columnsMinus() { onColumns?(-1) }
    @objc func columnsPlus() { onColumns?(1) }
    @objc func desktopMinus() { onDesktops?(-1) }
    @objc func desktopPlus() { onDesktops?(1) }

    func tileRect(_ index: Int) -> NSRect {
        let size = tileSize
        let origin = gridOrigin
        let row = index / cols, col = index % cols
        return NSRect(x: origin.x + CGFloat(col) * (size.width + gap),
                      y: origin.y + CGFloat(row) * (size.height + gap),
                      width: size.width, height: size.height)
    }

    func index(at point: NSPoint) -> Int? {
        (0..<count).first { tileRect($0).contains(point) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let title = L("Desktops – Klick wechselt alle Monitore", "Desktops – click switches all displays") as NSString
        title.draw(at: NSPoint(x: pad, y: 5), withAttributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.8)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)

        for i in 0..<count {
            let rect = tileRect(i)
            let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            NSColor(calibratedWhite: 0.2, alpha: 1).setFill()
            rect.fill()
            if let image = thumbs[i] {
                NSImage(cgImage: image, size: .zero).draw(in: rect, from: .zero, operation: .sourceOver,
                                                          fraction: 1, respectFlipped: true, hints: nil)
            } else {
                let hint = L("noch keine Vorschau", "no preview yet") as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10),
                                                            .foregroundColor: NSColor(white: 1, alpha: 0.35)]
                let size = hint.size(withAttributes: attrs)
                hint.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attrs)
            }
            if i == hover {
                NSColor(white: 1, alpha: 0.12).setFill()
                rect.fill()
            }
            NSGraphicsContext.restoreGraphicsState()

            (desktopTitle(i).replacingOccurrences(of: "Desktop ", with: "") as NSString).draw(at: NSPoint(x: rect.minX + 7, y: rect.minY + 4), withAttributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .bold),
                .foregroundColor: NSColor.white,
                .shadow: shadow,
            ])

            if i == current {
                NSColor.controlAccentColor.setStroke()
                path.lineWidth = 3
            } else if i == hover {
                NSColor(white: 1, alpha: 0.8).setStroke()
                path.lineWidth = 2
            } else {
                NSColor(white: 0.5, alpha: 0.5).setStroke()
                path.lineWidth = 1
            }
            path.stroke()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let newHover = index(at: convert(event.locationInWindow, from: nil))
        if newHover != hover { hover = newHover; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        hover = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if let i = index(at: convert(event.locationInWindow, from: nil)) { onPick?(i) }
    }
}
