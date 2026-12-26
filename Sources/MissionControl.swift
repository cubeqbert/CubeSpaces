// CubeSpaces – MissionControl.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Mission Control fernsteuern (Desktops hinzufügen/entfernen)

typealias CoreDockSendNotificationFn = @convention(c) (CFString, Int32) -> Void
let coreDockSendNotification: CoreDockSendNotificationFn? = {
    guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else { return nil }
    return unsafeBitCast(pointer, to: CoreDockSendNotificationFn.self)
}()

func toggleMissionControl() {
    if let send = coreDockSendNotification {
        send("com.apple.expose.awake" as CFString, 0)
    } else {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
    }
}

func axAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return result == .success ? value : nil
}

func axChildren(_ element: AXUIElement) -> [AXUIElement] {
    (axAttribute(element, "AXChildren") as? [AXUIElement]) ?? []
}

func axIdentifier(_ element: AXUIElement) -> String? {
    axAttribute(element, "AXIdentifier") as? String
}

func axAttributeNames(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    AXUIElementCopyAttributeNames(element, &names)
    return (names as? [String]) ?? []
}

func axActionNames(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    AXUIElementCopyActionNames(element, &names)
    return (names as? [String]) ?? []
}

/// Sucht (Breitensuche) alle Elemente mit dieser AXIdentifier.
func axFindAll(_ root: AXUIElement, identifier: String, maxDepth: Int = 6) -> [AXUIElement] {
    var found: [AXUIElement] = []
    var level: [AXUIElement] = [root]
    for _ in 0..<maxDepth {
        var next: [AXUIElement] = []
        for element in level {
            for child in axChildren(element) {
                if axIdentifier(child) == identifier { found.append(child) } else { next.append(child) }
            }
        }
        if next.isEmpty { break }
        level = next
    }
    return found
}

func axFind(_ root: AXUIElement, identifier: String) -> AXUIElement? {
    axFindAll(root, identifier: identifier).first
}
