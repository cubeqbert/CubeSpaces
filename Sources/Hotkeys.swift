// CubeSpaces – Hotkeys.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Globale Tastenkürzel (Carbon)

var hotKeyRefs: [EventHotKeyRef?] = []

/// Zweistellige Desktop-Nummern (10–16): Ctrl+Opt gedrückt halten, dann z. B. 1 und 0 tippen.
/// Nur wenn es mehr als 9 Desktops gibt, wartet CubeSpaces nach der „1“ kurz auf eine zweite Ziffer –
/// sonst wechselt jede Ziffer sofort wie bisher. Die 0 allein öffnet weiter die große Übersicht.
@MainActor
enum DigitEntry {
    static var pending: (digit: Int, move: Bool, timer: Task<Void, Never>)?

    /// Höchste Desktop-Anzahl auf den einbezogenen Monitoren
    static var desktopCount: Int {
        includedScreens().map { spacesFor(screen: $0)?.spaces.count ?? 0 }.max() ?? 0
    }

    static func go(_ number: Int, move: Bool) {
        let command = Command.index(number - 1)
        if move { Controller.shared.handleMove(command) } else { Controller.shared.handle(command) }
    }

    static func digit(_ value: Int, move: Bool) {
        if let first = pending {
            first.timer.cancel()
            pending = nil
            let number = first.digit * 10 + value
            if number <= desktopCount {
                log("Zweistellig: Desktop \(number)")
                go(number, move: move)
            } else if value > 0 {
                go(value, move: move)          // kein solcher Desktop → zweite Ziffer allein zählt
            } else {
                go(first.digit, move: first.move)
            }
            return
        }
        if value == 0 {
            if !move { Overview.shared.toggle() }
            return
        }
        // „1“ kann der Anfang von 10–16 sein – nur dann kurz warten
        if value == 1 && desktopCount >= 10 {
            let wait = max(0.15, min(1.0, UserDefaults.standard.double(forKey: "digitDelay")))
            let timer = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if Task.isCancelled { return }
                guard let first = pending else { return }
                pending = nil
                go(first.digit, move: first.move)
            }
            pending = (value, move, timer)
            return
        }
        go(value, move: move)
    }
}

func registerHotkeys() {
    var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
        var hotKeyID = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                          nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
        let id = hotKeyID.id
        log("Kürzel empfangen: \(id)")
        Task { @MainActor in
            // 100–103: Pfeile · 1–9: Desktop-Nummer · 500: Ziffer 0 (Übersicht) · +1000: Fenster mitnehmen
            let move = id >= 1000
            let base = move ? id - 1000 : id
            let command: Command
            switch base {
            case 100: command = .left
            case 101: command = .right
            case 102: command = .up
            case 103: command = .down
            case 500: DigitEntry.digit(0, move: move); return
            case 600: Controller.shared.goBack(move: move); return
            default: DigitEntry.digit(Int(base), move: move); return
            }
            if move { Controller.shared.handleMove(command) } else { Controller.shared.handle(command) }
        }
        return noErr
    }, 1, &eventSpec, nil, nil)
    log("Event-Handler installiert: \(status)")

    // Pfeile: Ctrl+Opt+Cmd.  Zahlen: Ctrl+Opt (Ctrl+Opt+Cmd+Zahl ist im Finder „Sortieren nach“ belegt)
    let arrowModifiers = UInt32(controlKey | optionKey | cmdKey)
    let numberModifiers = UInt32(controlKey | optionKey)
    func register(_ keyCode: Int, _ id: UInt32, _ name: String, _ modifiers: UInt32) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4355_4245), id: id) // 'CUBE'
        let result = RegisterEventHotKey(UInt32(keyCode), modifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        if result != noErr { log("Kürzel \(name) konnte nicht registriert werden (Fehler \(result)) – evtl. von einer anderen App belegt?") }
        hotKeyRefs.append(ref)
    }
    register(kVK_LeftArrow, 100, "Links", arrowModifiers)
    register(kVK_RightArrow, 101, "Rechts", arrowModifiers)
    register(kVK_UpArrow, 102, "Hoch", arrowModifiers)
    register(kVK_DownArrow, 103, "Runter", arrowModifiers)
    let numbers = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                   kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    for (index, code) in numbers.enumerated() {
        register(code, UInt32(index + 1), "Ctrl+Opt+\(index + 1)", numberModifiers)
    }
    // dieselben Zahlen auf dem Ziffernblock
    let keypad = [kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4, kVK_ANSI_Keypad5,
                  kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9]
    for (index, code) in keypad.enumerated() {
        register(code, UInt32(index + 1), "Ctrl+Opt+Ziffernblock \(index + 1)", numberModifiers)
    }
    // Große Übersicht: Ctrl+Opt+0
    register(kVK_ANSI_0, 500, "Übersicht", numberModifiers)
    register(kVK_ANSI_Keypad0, 500, "Übersicht Ziffernblock", numberModifiers)
    // Zurück zum letzten Desktop: Ctrl+Opt+Tab
    register(kVK_Tab, 600, "Zurück (Ctrl+Opt+Tab)", numberModifiers)

    // Fenster mitnehmen: zusätzlich Shift
    let moveModifiers = UInt32(controlKey | optionKey | shiftKey)
    register(kVK_LeftArrow, 1100, "Mitnehmen Links", moveModifiers)
    register(kVK_RightArrow, 1101, "Mitnehmen Rechts", moveModifiers)
    register(kVK_UpArrow, 1102, "Mitnehmen Hoch", moveModifiers)
    register(kVK_DownArrow, 1103, "Mitnehmen Runter", moveModifiers)
    for (index, code) in numbers.enumerated() {
        register(code, UInt32(1001 + index), "Mitnehmen \(index + 1)", moveModifiers)
    }
    for (index, code) in keypad.enumerated() {
        register(code, UInt32(1001 + index), "Mitnehmen Ziffernblock \(index + 1)", moveModifiers)
    }
    // Ziffer 0 auch beim Mitnehmen (nur als zweite Ziffer: Desktop 10)
    register(kVK_ANSI_0, 1500, "Mitnehmen 0", moveModifiers)
    register(kVK_ANSI_Keypad0, 1500, "Mitnehmen Ziffernblock 0", moveModifiers)
    register(kVK_Tab, 1600, "Mitnehmen zurück", moveModifiers)
    log("Kürzel registriert: \(hotKeyRefs.compactMap { $0 }.count) von \(hotKeyRefs.count)")

}
