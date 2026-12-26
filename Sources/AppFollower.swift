// CubeSpaces – AppFollower.swift
//
// Klick auf ein Programm im Dock (oder Cmd+Tab), dessen Fenster auf einem anderen Desktop liegt:
// Normalerweise wischt macOS selbst dorthin. Ist dieses Wischen in den Systemeinstellungen ausgeschaltet
// (Schreibtisch & Dock → Mission Control → „Beim Wechsel zu einem Programm einen Space auswählen …“),
// übernimmt CubeSpaces und dreht den Würfel zum Desktop des Programms.

import AppKit
import ApplicationServices

@MainActor
final class AppFollower {
    static let shared = AppFollower()

    private var clickMonitor: Any?
    private var lastApp: NSRunningApplication?
    private var inFlight = false
    var lastSpaceChange = Date.distantPast

    /// Wischt macOS beim Programmwechsel noch selbst? (macOS-Standard: ja)
    static var systemSwipes: Bool {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        let global = CFPreferencesCopyAppValue("AppleSpacesSwitchOnActivate" as CFString, kCFPreferencesAnyApplication) as? NSNumber
        let dock = CFPreferencesCopyAppValue("workspaces-auto-swoosh" as CFString, "com.apple.dock" as CFString) as? NSNumber
        return (global?.boolValue ?? true) && (dock?.boolValue ?? true)
    }

    var enabled: Bool { UserDefaults.standard.bool(forKey: "followApps") && !Self.systemSwipes }

    func start() {
        lastApp = NSWorkspace.shared.frontmostApplication
        log("Zum Desktop des Programms drehen: \(enabled ? "an" : (Self.systemSwipes ? "aus (macOS wischt selbst)" : "aus"))")
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in
                let me = AppFollower.shared
                let previous = me.lastApp
                me.lastApp = app
                guard let app, me.enabled else { return }
                // Nachrücken ist keine Absicht: Wurde das vorige Programm beendet oder ausgeblendet oder gerade
                // der Desktop gewechselt, holt macOS nur das nächste Programm nach vorne
                if Date().timeIntervalSince(me.lastSpaceChange) < 0.8 { return }
                try? await Task.sleep(nanoseconds: 100_000_000)
                if let previous, previous.isTerminated || previous.isHidden { return }
                await me.follow(app, reason: "aktiviert")
            }
        }
        // Ist das Programm schon aktiv, meldet macOS beim Klick ins Dock nichts → den Klick selbst auswerten
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
            Task { @MainActor in
                let me = AppFollower.shared
                guard me.enabled, !Controller.shared.busy, let app = me.dockApp(at: mouseLocation()) else { return }
                try? await Task.sleep(nanoseconds: 150_000_000)
                await me.follow(app, reason: "Klick ins Dock")
            }
        }
    }

    /// Das laufende Programm, auf dessen Dock-Symbol der Punkt liegt
    private func dockApp(at point: CGPoint) -> NSRunningApplication? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &found) == .success, let item = found else { return nil }
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(item, "AXSubrole" as CFString, &subrole)
        guard subrole as? String == "AXApplicationDockItem" else { return nil }
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(item, "AXURL" as CFString, &value)
        guard let url = value as? URL else { return nil }
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
    }

    /// Nummer (0-basiert) des Desktops, auf dem das Programm Fenster hat – nil, wenn es hier schon eines hat oder gar keines.
    func desktopIndex(of app: NSRunningApplication) -> Int? {
        guard let copySpaces = cgsCopySpacesForWindows, let main = cgsMainConnectionID,
              let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let displays = readDisplaySpaces()
        let visible = Set(displays.map { $0.current })
        var target: Int?
        for window in list {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == app.processIdentifier,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let number = window[kCGWindowNumber as String] as? NSNumber,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width >= 100, rect.height >= 60 else { continue }
            // Geschlossene oder nur vorbereitete Fenster gehören zu keinem Desktop
            let spaces = (copySpaces(main(), 7, [number] as CFArray)?.takeRetainedValue() as? [NSNumber])?.map { $0.uint64Value } ?? []
            if spaces.contains(where: { visible.contains($0) }) { return nil }
            if target == nil {
                for display in displays {
                    if let index = display.spaces.firstIndex(where: { spaces.contains($0) }) { target = index; break }
                }
            }
        }
        return target
    }

    func follow(_ app: NSRunningApplication, reason: String) async {
        guard !inFlight, !Controller.shared.busy, app.processIdentifier != getpid(),
              app.activationPolicy == .regular, app.isFinishedLaunching, !app.isTerminated else { return }
        guard let index = desktopIndex(of: app) else { return }
        inFlight = true
        defer { inFlight = false }
        log("Programm \(app.localizedName ?? "?") (\(reason)) liegt auf Desktop \(index + 1) → Würfel")
        Controller.shared.handle(.index(index))
        guard Controller.shared.busy else { return }
        _ = await Controller.shared.waitUntil(timeout: 12) { !Controller.shared.busy }
        // Beim Ankommen gibt macOS gern dem zuletzt benutzten Programm dort den Vorrang → das gewünschte nach vorne
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.3)
        AXUIElementSetAttributeValue(element, "AXFrontmost" as CFString, kCFBooleanTrue)
        var windows: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXWindows" as CFString, &windows) == .success,
           let first = (windows as? [AXUIElement])?.first {
            AXUIElementPerformAction(first, "AXRaise" as CFString)
        }
        log("Programm \(app.localizedName ?? "?") nach vorne geholt: \(NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier)")
    }
}
