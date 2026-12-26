// CubeSpaces – HUD.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Desktop-Namen und Einblendung nach dem Wechsel

func desktopName(_ index: Int) -> String? {
    let names = UserDefaults.standard.dictionary(forKey: "desktopNames") as? [String: String] ?? [:]
    let name = names[String(index + 1)]?.trimmingCharacters(in: .whitespaces) ?? ""
    return name.isEmpty ? nil : name
}

func desktopTitle(_ index: Int) -> String {
    if let name = desktopName(index) { return "\(index + 1) · \(name)" }
    return "Desktop \(index + 1)"
}

@MainActor
final class HUDView: NSView {
    var title = ""
    var count = 0
    var cols = 1
    var current = 0
    let tile = CGSize(width: 34, height: 20)
    let gap: CGFloat = 6

    var rows: Int { count == 0 ? 0 : (count + cols - 1) / cols }

    override var isFlipped: Bool { true }

    func preferredSize() -> NSSize {
        let titleWidth = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 22, weight: .semibold)]).width
        let gridWidth = CGFloat(cols) * tile.width + CGFloat(max(0, cols - 1)) * gap
        let gridHeight = CGFloat(rows) * tile.height + CGFloat(max(0, rows - 1)) * gap
        return NSSize(width: max(titleWidth, gridWidth) + 48, height: 30 + 22 + 14 + gridHeight + 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        let background = NSBezierPath(roundedRect: bounds, xRadius: 16, yRadius: 16)
        NSColor(calibratedWhite: 0.08, alpha: 0.82).setFill()
        background.fill()

        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 22, weight: .semibold),
                                                    .foregroundColor: NSColor.white]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: 22), withAttributes: attrs)

        let gridWidth = CGFloat(cols) * tile.width + CGFloat(max(0, cols - 1)) * gap
        let originX = (bounds.width - gridWidth) / 2
        let originY: CGFloat = 22 + size.height + 14
        for i in 0..<count {
            let r = NSRect(x: originX + CGFloat(i % cols) * (tile.width + gap),
                           y: originY + CGFloat(i / cols) * (tile.height + gap),
                           width: tile.width, height: tile.height)
            let path = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
            (i == current ? NSColor.controlAccentColor : NSColor(white: 1, alpha: 0.22)).setFill()
            path.fill()
        }
    }
}

@MainActor
final class HUD {
    static let shared = HUD()
    let panel: NSPanel
    let view = HUDView()
    var generation = 0

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // Über dem Würfel: Wer schnell weiterschaltet, sieht die Einblendung sanft ausgehen statt schlagartig verschwinden
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false   // NSPanel blendet sich sonst aus, solange CubeSpaces nicht aktiv ist
        panel.contentView = view
    }

    func show(index: Int, count: Int, cols: Int) {
        guard UserDefaults.standard.bool(forKey: "showHUD") else { return }
        present(title: desktopTitle(index), count: count, cols: cols, current: index, seconds: 0.9)
    }

    /// Kurze Meldung ohne Grid (z. B. „Monitor angeschlossen“)
    func showMessage(_ text: String) {
        present(title: text, count: 0, cols: 1, current: -1, seconds: 3.0)
    }

    func present(title: String, count: Int, cols: Int, current: Int, seconds: Double) {
        guard let screen = NSScreen.screens.first else { return }
        view.title = title
        view.count = count
        view.cols = max(1, cols)
        view.current = current
        let size = view.preferredSize()
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + screen.frame.height * 0.22,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        view.needsDisplay = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        log("Einblendung sichtbar: \(panel.isVisible), Fenster auf aktuellem Desktop: \(panel.isOnActiveSpace)")
        generation += 1
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            Task { @MainActor in
                let hud = HUD.shared
                guard hud.generation == mine else { return }
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.35
                    hud.panel.animator().alphaValue = 0
                }, completionHandler: {
                    Task { @MainActor in
                        if HUD.shared.generation == mine { HUD.shared.panel.orderOut(nil) }
                    }
                })
            }
        }
    }
}
