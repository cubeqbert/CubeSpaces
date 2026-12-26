// CubeSpaces – Overview.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Große Übersicht (Ctrl+Option+0)

final class OverviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class OverviewView: NSView {
    var count = 0
    var cols = 1
    var current: Int?
    var selected = 0
    var hover: Int?
    var aspect: CGFloat = 16 / 9
    var thumbs: [Int: CGImage] = [:]
    var onPick: ((Int) -> Void)?
    var onCancel: (() -> Void)?
    let gap: CGFloat = 28

    var rows: Int { count == 0 ? 0 : (count + cols - 1) / cols }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var tileSize: CGSize {
        let area = bounds.insetBy(dx: 90, dy: 110)
        var w = (area.width - CGFloat(cols - 1) * gap) / CGFloat(cols)
        var h = w / aspect
        let maxH = (area.height - CGFloat(max(0, rows - 1)) * (gap + 26)) / CGFloat(max(1, rows))
        if h > maxH { h = maxH; w = h * aspect }
        return CGSize(width: w, height: h)
    }

    func tileRect(_ i: Int) -> NSRect {
        let size = tileSize
        let gridW = CGFloat(cols) * size.width + CGFloat(cols - 1) * gap
        let gridH = CGFloat(rows) * size.height + CGFloat(max(0, rows - 1)) * (gap + 26)
        let x0 = (bounds.width - gridW) / 2
        let y0 = (bounds.height - gridH) / 2
        return NSRect(x: x0 + CGFloat(i % cols) * (size.width + gap),
                      y: y0 + CGFloat(i / cols) * (size.height + gap + 26),
                      width: size.width, height: size.height)
    }

    func index(at p: NSPoint) -> Int? { (0..<count).first { tileRect($0).contains(p) } }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0, alpha: 0.78).setFill()
        bounds.fill()
        let hint = L("Klicken, Pfeiltasten + Return oder Zahl wählen · Esc schließt", "Click, arrow keys + Return or a number · Esc closes") as NSString
        let hintAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15),
                                                        .foregroundColor: NSColor(white: 1, alpha: 0.6)]
        let hs = hint.size(withAttributes: hintAttrs)
        hint.draw(at: NSPoint(x: (bounds.width - hs.width) / 2, y: bounds.height - 60), withAttributes: hintAttrs)

        for i in 0..<count {
            let r = tileRect(i)
            let path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            NSColor(calibratedWhite: 0.18, alpha: 1).setFill()
            r.fill()
            if let image = thumbs[i] {
                NSImage(cgImage: image, size: .zero).draw(in: r, from: .zero, operation: .sourceOver,
                                                          fraction: 1, respectFlipped: true, hints: nil)
            }
            if i == hover || i == selected {
                NSColor(white: 1, alpha: 0.10).setFill()
                r.fill()
            }
            NSGraphicsContext.restoreGraphicsState()

            if i == current {
                NSColor.controlAccentColor.setStroke(); path.lineWidth = 5
            } else if i == selected || i == hover {
                NSColor.white.setStroke(); path.lineWidth = 3
            } else {
                NSColor(white: 1, alpha: 0.25).setStroke(); path.lineWidth = 1
            }
            path.stroke()

            let title = desktopTitle(i) as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 16, weight: .semibold),
                                                        .foregroundColor: NSColor.white]
            let ts = title.size(withAttributes: attrs)
            title.draw(at: NSPoint(x: r.midX - ts.width / 2, y: r.maxY + 6), withAttributes: attrs)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways], owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let h = index(at: convert(event.locationInWindow, from: nil))
        if h != hover { hover = h; needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if let i = index(at: convert(event.locationInWindow, from: nil)) { onPick?(i) } else { onCancel?() }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onCancel?()                                        // Esc
        case 36, 76: onPick?(selected)                              // Return / Enter
        case 123: if selected % cols > 0 { selected -= 1 }          // ←
        case 124: if selected % cols < cols - 1 && selected + 1 < count { selected += 1 } // →
        case 126: if selected - cols >= 0 { selected -= cols }      // ↑
        case 125: if selected + cols < count { selected += cols }   // ↓
        default:
            if let c = event.charactersIgnoringModifiers, let n = Int(c), n >= 1, n <= count { onPick?(n - 1) }
        }
        needsDisplay = true
    }
}

@MainActor
final class Overview {
    static let shared = Overview()
    var panel: OverviewPanel?
    var view: OverviewView?

    func toggle() {
        if panel != nil { close() } else { open() }
    }

    func open() {
        guard let screen = NSScreen.screens.first else { return }
        let info = readDisplaySpaces()
        guard let ds = spacesFor(screen: screen, in: info) else { return }
        let count = ds.spaces.count
        let uuid = screen.displayUUID ?? ""
        let included = bigCubeGroup(includedScreens())
        let union = included.reduce(CGRect.null) { $0.union($1.frame) }
        let shared = !NSScreen.screensHaveSeparateSpaces && UserDefaults.standard.bool(forKey: "bigCube")
            && included.count > 1
        let aspectRect = shared ? union : screen.frame

        let v = OverviewView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.count = count
        v.cols = max(1, gridColumns(uuid: uuid, spaceCount: count))
        v.current = ds.currentIndex
        v.selected = ds.currentIndex ?? 0
        v.aspect = aspectRect.width / max(1, aspectRect.height)
        v.thumbs = Controller.shared.thumbnails
        v.onPick = { [weak self] index in
            self?.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                Task { @MainActor in Controller.shared.handle(.index(index)) }
            }
        }
        v.onCancel = { [weak self] in self?.close() }

        let p = OverviewPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        p.level = .screenSaver
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.contentView = v
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(v)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            p.animator().alphaValue = 1
        }
        panel = p
        view = v
        log("Übersicht geöffnet")

        // aktuellen Desktop frisch fotografieren (eigene Fenster werden dabei ausgeblendet)
        Task { @MainActor [weak v] in
            if await Controller.shared.refreshCurrentThumbnail(), let v = v {
                v.thumbs = Controller.shared.thumbnails
                v.needsDisplay = true
            }
        }
    }

    func close() {
        guard let p = panel else { return }
        panel = nil
        view = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            p.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in p.orderOut(nil) }
        })
    }
}
