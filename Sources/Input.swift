// CubeSpaces – Input.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Eingaben simulieren

enum Direction: String { case left, right, up, down }

func moveMouse(to point: CGPoint) {
    CGWarpMouseCursorPosition(point)
    CGAssociateMouseAndMouseCursorPosition(1)
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
            mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
}

typealias CGSSetConnectionPropertyFn = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
let cgsSetConnectionProperty = lookupSymbol("CGSSetConnectionProperty", as: CGSSetConnectionPropertyFn.self)
    ?? lookupSymbol("SLSSetConnectionProperty", as: CGSSetConnectionPropertyFn.self)

var cursorHidden = false

/// Blendet den Mauszeiger aus/ein – auch wenn CubeSpaces im Hintergrund läuft.
func setCursorHidden(_ hidden: Bool) {
    guard hidden != cursorHidden else { return }
    if hidden, let set = cgsSetConnectionProperty, let main = cgsMainConnectionID {
        let cid = main()
        _ = set(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
    if hidden { CGDisplayHideCursor(CGMainDisplayID()) } else { CGDisplayShowCursor(CGMainDisplayID()) }
    cursorHidden = hidden
}

func mouseLocation() -> CGPoint {
    CGEvent(source: nil)?.location ?? .zero
}

func mouseIsOn(_ screen: NSScreen) -> Bool {
    CGDisplayBounds(screen.displayID).contains(mouseLocation())
}

func eventField(_ raw: UInt32) -> CGEventField {
    unsafeBitCast(raw, to: CGEventField.self)
}

/// Eine simulierte „Dock-Swipe“-Geste (Technik von InstantSpaceSwitcher, MIT).
func postDockSwipeEvent(phase: Int64, progress: Double, velocity: Double) {
    guard let event = CGEvent(source: nil) else { return }
    event.setIntegerValueField(eventField(55), value: 30)    // Event-Typ: DockControl
    event.setIntegerValueField(eventField(110), value: 23)   // HID-Typ: DockSwipe
    event.setIntegerValueField(eventField(132), value: phase) // Phase
    event.setDoubleValueField(eventField(124), value: progress)
    event.setIntegerValueField(eventField(123), value: 1)    // horizontal
    event.setDoubleValueField(eventField(129), value: velocity)
    event.setDoubleValueField(eventField(130), value: velocity)
    event.setIntegerValueField(.eventSourceUserData, value: cubeSpacesEventMarker)   // eigene Geste (Trackpad-Würfel lässt sie durch)
    event.post(tap: .cgSessionEventTap)
    // Hinweis: Ein zusätzliches „Begleit-Ereignis“ (Typ 29) und Pausen zwischen den Phasen
    // (Version 5.21–5.37) haben den Wechsel auf dem Hackintosh gelegentlich scheitern lassen
    // und beim Mac mini nicht geholfen (Ursache dort: „Monitore verwenden verschiedene Spaces“ aus).
}

/// Sofortiger Wechsel um `steps` Desktops auf dem Monitor unter der Maus.
func postInstantSwipe(_ direction: Direction, steps: Int) {
    if UserDefaults.standard.bool(forKey: "testGestureFail") { return }   // nur für den Testlauf: Geste bleibt wirkungslos
    var sign: Double = direction == .right ? 1 : -1
    if UserDefaults.standard.bool(forKey: "invertSwipe") { sign = -sign }
    let velocity = 2000.0 * Double(max(1, steps)) * sign
    for _ in 0..<max(1, steps) {
        for phase: Int64 in [1, 2, 4] { // Began, Changed, Ended
            postDockSwipeEvent(phase: phase, progress: sign * 0.000016, velocity: velocity)
        }
    }
}

/// Ausweichlösung: Ctrl+Fn+Pfeil (macOS-Kürzel, mit Animation).
func postArrow(_ direction: Direction) {
    let keyCode: CGKeyCode = direction == .right ? 124 : 123
    let flags: CGEventFlags = [.maskControl, .maskSecondaryFn]
    let source = CGEventSource(stateID: .hidSystemState)
    for keyDown in [true, false] {
        if let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown) {
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }
}

/// Maus-Ereignis ohne Modifier-Tasten (sonst würde z. B. Ctrl+Klick zum Rechtsklick)
func postMouse(_ type: CGEventType, at point: CGPoint) {
    guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { return }
    event.flags = []
    event.post(tap: .cghidEventTap)
}

typealias AXGetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
let axGetWindow: AXGetWindowFn? = {
    guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(pointer, to: AXGetWindowFn.self)
}()
typealias CGSCopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
let cgsCopySpacesForWindows = lookupSymbol("CGSCopySpacesForWindows", as: CGSCopySpacesForWindowsFn.self)

/// Das aktive Fenster als AX-Element – nur echte Fenster (nicht der Schreibtisch).
func focusedStandardWindow() -> AXUIElement? {
    let system = AXUIElementCreateSystemWide()
    var appRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(system, "AXFocusedApplication" as CFString, &appRef) == .success,
          let appValue = appRef else { return nil }
    let app = appValue as! AXUIElement
    var winRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, "AXFocusedWindow" as CFString, &winRef) == .success,
          let winValue = winRef else { return nil }
    let window = winValue as! AXUIElement
    var subroleRef: CFTypeRef?
    AXUIElementCopyAttributeValue(window, "AXSubrole" as CFString, &subroleRef)
    let subrole = subroleRef as? String ?? "?"
    guard subrole == "AXStandardWindow" else {
        log("Aktives Element ist kein normales Fenster (Subrole \(subrole))")
        return nil
    }
    return window
}

/// Auf welchem Desktop (Space-ID) liegt das Fenster?
func spaceIDs(of window: AXUIElement) -> [UInt64] {
    guard let getWindow = axGetWindow, let copySpaces = cgsCopySpacesForWindows, let main = cgsMainConnectionID else { return [] }
    var windowID: CGWindowID = 0
    guard getWindow(window, &windowID) == .success, windowID != 0 else { return [] }
    guard let result = copySpaces(main(), 7, [NSNumber(value: windowID)] as CFArray)?.takeRetainedValue() as? [NSNumber] else { return [] }
    return result.map { $0.uint64Value }
}

/// Rahmen des aktiven Fensters (globale Koordinaten, Ursprung oben links)
func focusedWindowFrame() -> CGRect? {
    guard let window = focusedStandardWindow() else { return nil }
    var posRef: CFTypeRef?, sizeRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window, "AXPosition" as CFString, &posRef) == .success,
          AXUIElementCopyAttributeValue(window, "AXSize" as CFString, &sizeRef) == .success,
          let posValue = posRef, let sizeValue = sizeRef else { return nil }
    var position = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(posValue as! AXValue, .cgPoint, &position)
    AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
    guard size.width > 50, size.height > 30 else { return nil }
    return CGRect(origin: position, size: size)
}

/// Sendet das macOS-Kürzel „Zu Schreibtisch N wechseln“, falls es in den Systemeinstellungen eingeschaltet ist.
/// (Symbolische Kürzel 118 = Schreibtisch 1 … 133 = Schreibtisch 16)
func postDesktopShortcut(index: Int) -> Bool {
    guard index >= 0, index < 16,
          let hotkeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
          let entry = hotkeys[String(118 + index)] as? [String: Any],
          (entry["enabled"] as? NSNumber)?.boolValue == true,
          let value = entry["value"] as? [String: Any],
          let parameters = value["parameters"] as? [NSNumber], parameters.count >= 3 else {
        return false
    }
    let keyCode = CGKeyCode(parameters[1].intValue)
    let flags = CGEventFlags(rawValue: parameters[2].uint64Value)
    let source = CGEventSource(stateID: .hidSystemState)
    for keyDown in [true, false] {
        if let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown) {
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }
    log("Direktsprung per Kürzel zu Desktop \(index + 1) (Taste \(keyCode), Modifier \(flags.rawValue))")
    return true
}

/// Sind die macOS-Kürzel „Zu Schreibtisch N wechseln“ eingeschaltet? (für den Hinweis im Menü)
func desktopShortcutsEnabled() -> Bool {
    guard let hotkeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
          let entry = hotkeys["119"] as? [String: Any] else { return false }
    return (entry["enabled"] as? NSNumber)?.boolValue == true
}

func modifiersHeld() -> Bool {
    let flags = CGEventSource.flagsState(.combinedSessionState)
    return flags.contains(.maskControl) || flags.contains(.maskAlternate)
        || flags.contains(.maskCommand) || flags.contains(.maskShift)
}
