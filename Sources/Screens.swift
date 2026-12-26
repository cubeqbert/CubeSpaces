// CubeSpaces – Screens.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Monitor-Hilfen

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    var displayUUID: String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
    /// Mittelpunkt in globalen Koordinaten (Ursprung oben links), wie CGEvent sie erwartet
    var cgCenter: CGPoint {
        let bounds = CGDisplayBounds(displayID)
        return CGPoint(x: bounds.midX, y: bounds.midY)
    }
}

// MARK: - Welche Monitore sind einbezogen?

/// Stabiler Schlüssel pro Monitor (UUID, sonst Name + Größe)
func displayKey(_ screen: NSScreen) -> String {
    screen.displayUUID ?? "\(screen.localizedName)-\(Int(screen.frame.width))x\(Int(screen.frame.height))"
}

/// iPad (Sidecar, ScreenPad …) und andere virtuelle Bildschirme erkennen – die sind standardmäßig ausgenommen.
func isVirtualLike(_ screen: NSScreen) -> Bool {
    let name = screen.localizedName.lowercased()
    return ["ipad", "sidecar", "screenpad", "virtual", "airplay", "duet", "luna", "spacedesk", "deskreen", "dummy"]
        .contains { name.contains($0) }
}

func isIncluded(_ screen: NSScreen) -> Bool {
    let defaults = UserDefaults.standard
    let key = displayKey(screen)
    if (defaults.stringArray(forKey: "excludedDisplays") ?? []).contains(key) { return false }
    if (defaults.stringArray(forKey: "includedDisplays") ?? []).contains(key) { return true }
    return !isVirtualLike(screen)   // Standard: echte Monitore ja, iPad & Co. nein
}

func setIncluded(_ screen: NSScreen, _ include: Bool) {
    let defaults = UserDefaults.standard
    let key = displayKey(screen)
    var excluded = defaults.stringArray(forKey: "excludedDisplays") ?? []
    var included = defaults.stringArray(forKey: "includedDisplays") ?? []
    excluded.removeAll { $0 == key }
    included.removeAll { $0 == key }
    if include { included.append(key) } else { excluded.append(key) }
    defaults.set(excluded, forKey: "excludedDisplays")
    defaults.set(included, forKey: "includedDisplays")
    log("Monitor \(screen.localizedName): einbezogen = \(include)")
}

/// Die Monitore, auf denen CubeSpaces arbeitet (mindestens der Hauptmonitor)
func includedScreens() -> [NSScreen] {
    let screens = NSScreen.screens.filter { isIncluded($0) }
    return screens.isEmpty ? Array(NSScreen.screens.prefix(1)) : screens
}

/// Die Monitore, über die sich der große Würfel spannt: der Hauptmonitor und alle Monitore,
/// die mit gleicher Höhe lückenlos links/rechts daneben stehen. Andere (z. B. ein versetztes iPad)
/// bekommen ihren eigenen Würfel.
func bigCubeGroup(_ screens: [NSScreen]) -> [NSScreen] {
    guard let main = screens.first(where: { $0 == NSScreen.screens.first }) ?? screens.first else { return [] }
    let row = screens.filter {
        abs($0.frame.minY - main.frame.minY) < 1 && abs($0.frame.height - main.frame.height) < 1
    }
    var group = [main]
    var grown = true
    while grown {
        grown = false
        for screen in row where !group.contains(screen) {
            let u = group.reduce(CGRect.null) { $0.union($1.frame) }
            if abs(screen.frame.minX - u.maxX) < 1 || abs(screen.frame.maxX - u.minX) < 1 {
                group.append(screen)
                grown = true
            }
        }
    }
    return group.sorted { $0.frame.minX < $1.frame.minX }
}

