// CubeSpaces – EdgeSwitcher.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Wechsel am Bildschirmrand und aktive Ecken

enum HotZone: Equatable {
    case edgeLeft, edgeRight
    case corner(String)   // "tl", "tr", "bl", "br"
}

/// Was in einer aktiven Ecke passieren soll (Schlüssel "corner.tl" usw.)
let cornerActions: [(key: String, title: String)] = [
    ("none", L("Nichts", "Nothing")),
    ("overview", L("Große Übersicht", "Overview")),
    ("left", L("Desktop links", "Desktop left")),
    ("right", L("Desktop rechts", "Desktop right")),
    ("up", L("Reihe hoch", "Row up")),
    ("down", L("Reihe runter", "Row down")),
    ("first", "Desktop 1"),
]

@MainActor
final class EdgeSwitcher {
    static let shared = EdgeSwitcher()
    var monitors: [Any] = []
    var armed = true
    var pending: HotZone?
    var generation = 0
    var lastZone: HotZone?
    var zoneEnteredAt = Date.distantPast

    /// Wurde gerade getippt? Dann keinen Wechsel am Rand auslösen – eine am Rand „geparkte“ Maus,
    /// die beim Tippen minimal wackelt, ließ sonst den Desktop von selbst umspringen (gemessen 22.12.).
    func recentlyTyped() -> Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 1.5
    }

    func start() {
        let handler: (NSEvent) -> Void = { _ in
            Task { @MainActor in EdgeSwitcher.shared.mouseMoved() }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: handler) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { e in handler(e); return e }) { monitors.append(m) }
    }

    func cornerAction(_ corner: String) -> String {
        UserDefaults.standard.string(forKey: "corner." + corner) ?? "none"
    }

    /// In welcher Zone ist die Maus gerade? Ecken haben Vorrang vor Rändern.
    /// Ein Rand zählt dort, wo der Zeiger wirklich nicht weiter kann: am Rand SEINES Monitors, wenn auf
    /// dieser Höhe kein anderer Monitor anschließt. (Vorher galt nur der äußerste Rand aller Monitore –
    /// mit dem ScreenPad rechts oben waren dann der rechte Rand und die Ecke unten rechts am Dell tot.)
    func zone(at p: NSPoint) -> HotZone? {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) ?? NSScreen.screens.first
        else { return nil }
        let f = screen.frame
        let others = NSScreen.screens.filter { $0 != screen }
        func neighbor(leftSide: Bool) -> Bool {
            others.contains { o in
                let touches = leftSide ? abs(o.frame.maxX - f.minX) < 2 : abs(o.frame.minX - f.maxX) < 2
                return touches && p.y >= o.frame.minY && p.y < o.frame.maxY
            }
        }
        let left = p.x <= f.minX + 1 && !neighbor(leftSide: true)
        let right = p.x >= f.maxX - 2 && !neighbor(leftSide: false)
        let top = p.y >= f.maxY - 2, bottom = p.y <= f.minY + 1
        if top && left { return .corner("tl") }
        if top && right { return .corner("tr") }
        if bottom && left { return .corner("bl") }
        if bottom && right { return .corner("br") }
        if left { return .edgeLeft }
        if right { return .edgeRight }
        return nil
    }

    func isActive(_ zone: HotZone) -> Bool {
        switch zone {
        case .edgeLeft, .edgeRight: return UserDefaults.standard.bool(forKey: "edgeSwitch")
        case .corner(let c): return cornerAction(c) != "none"
        }
    }

    func mouseMoved() {
        let location = NSEvent.mouseLocation
        let here = zone(at: location)
        if here != lastZone {                 // Zone gerade betreten (oder verlassen)
            lastZone = here
            zoneEnteredAt = Date()
        }
        guard let current = here, isActive(current) else {
            // Maus hat die Zone verlassen → nach etwas Abstand wieder scharf schalten
            if let screen = NSScreen.screens.first(where: { NSMouseInRect(location, $0.frame, false) }) {
                let f = screen.frame
                if location.x > f.minX + 30 && location.x < f.maxX - 30 { armed = true }
                if location.y < f.maxY - 30 && location.y > f.minY + 30 { armed = true }
            }
            pending = nil
            return
        }
        guard armed, NSEvent.pressedMouseButtons == 0 else { return }
        if pending == current { return }     // Timer läuft schon
        // Nur auslösen, wenn die Maus gerade an den Rand GEFÜHRT wurde – nicht, wenn sie dort schon
        // länger liegt und nur leicht wackelt – und nicht während getippt wird.
        if Date().timeIntervalSince(zoneEnteredAt) > 1.0 { return }
        if recentlyTyped() { return }
        pending = current
        generation += 1
        let mine = generation
        let key: String
        if case .corner = current { key = "cornerDelay" } else { key = "edgeDelay" }
        let delay = max(0.1, UserDefaults.standard.double(forKey: key))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            Task { @MainActor in
                let me = EdgeSwitcher.shared
                guard me.generation == mine, let zone = me.pending else { return }
                me.pending = nil
                guard me.zone(at: NSEvent.mouseLocation) == zone else { return }
                if me.recentlyTyped() {
                    log("Bildschirmrand: Wechsel übersprungen, weil gerade getippt wurde")
                    return
                }
                me.armed = false
                me.trigger(zone)
            }
        }
    }

    func trigger(_ zone: HotZone) {
        switch zone {
        case .edgeLeft:
            log("Bildschirmrand links → Wechsel")
            Controller.shared.handle(.left)
        case .edgeRight:
            log("Bildschirmrand rechts → Wechsel")
            Controller.shared.handle(.right)
        case .corner(let c):
            let action = cornerAction(c)
            log("Aktive Ecke \(c) → \(action)")
            switch action {
            case "overview": Overview.shared.toggle()
            case "left": Controller.shared.handle(.left)
            case "right": Controller.shared.handle(.right)
            case "up": Controller.shared.handle(.up)
            case "down": Controller.shared.handle(.down)
            case "first": Controller.shared.handle(.index(0))
            default: break
            }
        }
    }
}
