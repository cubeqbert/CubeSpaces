// CubeSpaces – Gestures.swift
//
// Wischen mit drei/vier Fingern auf dem Trackpad abfangen und stattdessen mit Würfel wechseln.
// macOS meldet diese Geste dem Dock als „Dock-Swipe“-Ereignis (Typ 30, HID-Typ 23). Ein Event-Tap
// fängt diese Ereignisse ab, bevor das Dock sie bekommt, und löst am Ende der Geste den Wechsel
// über CubeSpaces aus. Die eigenen, nachgemachten Gesten (Sofort-Wechsel unter dem Würfel) tragen
// eine Markierung und werden durchgelassen.

import AppKit

/// Markierung für die eigenen, nachgemachten Gesten (in kCGEventSourceUserData)
let cubeSpacesEventMarker: Int64 = 0x4355_4245   // 'CUBE'

@MainActor
final class TrackpadSwipe {
    static let shared = TrackpadSwipe()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    // Zustand der laufenden Geste (nur im Event-Tap verwendet, läuft auf dem Haupt-Thread)
    nonisolated(unsafe) static var progress = 0.0
    nonisolated(unsafe) static var velocity = 0.0
    nonisolated(unsafe) static var axis: Int64 = 0
    nonisolated(unsafe) static var swallowing = false
    nonisolated(unsafe) static var tapRef: CFMachPort?
    nonisolated(unsafe) static var loggedSamples = 0

    /// Einstellungen lesen und den Event-Tap ein- oder ausschalten
    func update() {
        let wanted = UserDefaults.standard.bool(forKey: "trackpadCube")
        if wanted && tap == nil { start() }
        if !wanted && tap != nil { stop() }
    }

    private func start() {
        // Typ 29 (Gesten) und 30 (Dock-Steuerung)
        let mask = CGEventMask(1 << 29) | CGEventMask(1 << 30)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: trackpadTapCallback, userInfo: nil) else {
            log("Trackpad-Würfel: Event-Tap konnte nicht angelegt werden (Bedienungshilfen erlaubt?)")
            return
        }
        tap = port
        TrackpadSwipe.tapRef = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        TrackpadSwipe.loggedSamples = 0
        log("Trackpad-Würfel: eingeschaltet (Wischen mit 3/4 Fingern wechselt per Würfel)")
    }

    private func stop() {
        if let port = tap { CGEvent.tapEnable(tap: port, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        TrackpadSwipe.tapRef = nil
        log("Trackpad-Würfel: ausgeschaltet (macOS wechselt wieder selbst)")
    }

    /// Ende einer abgefangenen Geste: Richtung bestimmen und über CubeSpaces wechseln
    nonisolated static func finish() {
        let amount = progress
        let speed = velocity
        let vertical = axis != 1
        // Kurzes Antippen oder kaum bewegt → nichts tun
        let strong = abs(amount) >= 0.12 || abs(speed) >= 400
        let sign = abs(amount) >= 0.02 ? amount : speed
        log(String(format: "Trackpad-Würfel: Geste %@ beendet, Weg %.3f, Tempo %.0f → %@",
                   vertical ? "senkrecht" : "waagerecht", amount, speed, strong ? "Wechsel" : "zu kurz, ignoriert"))
        guard strong, sign != 0 else { return }
        Task { @MainActor in
            var forward = sign > 0
            if UserDefaults.standard.bool(forKey: "invertSwipe") { forward.toggle() }
            let command: Command = vertical ? (forward ? .down : .up) : (forward ? .right : .left)
            Controller.shared.handle(command)
        }
    }
}

/// Event-Tap: läuft auf dem Haupt-Thread (Run-Loop der App)
private func trackpadTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                 userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    // macOS schaltet den Tap ab, wenn er zu langsam war → sofort wieder einschalten
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = TrackpadSwipe.tapRef { CGEvent.tapEnable(tap: port, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    // Nur Dock-Swipe-Ereignisse (Typ 30 / HID 23) interessieren
    guard event.getIntegerValueField(eventField(55)) == 30,
          event.getIntegerValueField(eventField(110)) == 23 else {
        return Unmanaged.passUnretained(event)
    }
    // eigene, nachgemachte Gesten durchlassen
    if event.getIntegerValueField(.eventSourceUserData) == cubeSpacesEventMarker {
        return Unmanaged.passUnretained(event)
    }
    let phase = event.getIntegerValueField(eventField(132))
    let axis = event.getIntegerValueField(eventField(123))
    let progress = event.getDoubleValueField(eventField(124))
    let velocity = event.getDoubleValueField(eventField(129))
    if TrackpadSwipe.loggedSamples < 40 {
        TrackpadSwipe.loggedSamples += 1
        log(String(format: "Trackpad-Geste: Phase %lld, Achse %lld, Weg %.3f, Tempo %.0f", phase, axis, progress, velocity))
    }
    // Senkrecht (Mission Control / App-Exposé) nur abfangen, wenn ausdrücklich gewünscht
    let vertical = axis != 1
    if vertical && !UserDefaults.standard.bool(forKey: "trackpadVertical") {
        return Unmanaged.passUnretained(event)
    }
    switch phase {
    case 1:   // Beginn
        TrackpadSwipe.swallowing = true
        TrackpadSwipe.axis = axis
        TrackpadSwipe.progress = progress
        TrackpadSwipe.velocity = velocity
    case 2:   // Bewegung
        TrackpadSwipe.progress = progress
        if velocity != 0 { TrackpadSwipe.velocity = velocity }
    case 4:   // Ende
        TrackpadSwipe.progress = progress != 0 ? progress : TrackpadSwipe.progress
        if velocity != 0 { TrackpadSwipe.velocity = velocity }
        if TrackpadSwipe.swallowing { TrackpadSwipe.finish() }
        TrackpadSwipe.swallowing = false
    case 8:   // Abgebrochen
        TrackpadSwipe.swallowing = false
    default:
        break
    }
    return nil   // das Dock bekommt die Geste nicht – CubeSpaces wechselt selbst
}
