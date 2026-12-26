// CubeSpaces – System.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Private macOS-Funktionen (SkyLight) für Space-Informationen

typealias CGSMainConnectionIDFn = @convention(c) () -> Int32
typealias CGSCopyManagedDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

let skylightHandle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

func lookupSymbol<T>(_ name: String, as type: T.Type) -> T? {
    guard let handle = skylightHandle, let pointer = dlsym(handle, name) else { return nil }
    return unsafeBitCast(pointer, to: type)
}

let cgsMainConnectionID = lookupSymbol("CGSMainConnectionID", as: CGSMainConnectionIDFn.self)
let cgsCopyManagedDisplaySpaces = lookupSymbol("CGSCopyManagedDisplaySpaces", as: CGSCopyManagedDisplaySpacesFn.self)

struct DisplaySpaces {
    let uuid: String
    let spaces: [UInt64]
    let current: UInt64
    var currentIndex: Int? { spaces.firstIndex(of: current) }
}

func readDisplaySpaces() -> [DisplaySpaces] {
    guard let mainConn = cgsMainConnectionID, let copySpaces = cgsCopyManagedDisplaySpaces,
          let unmanaged = copySpaces(mainConn()) else { return [] }
    guard let list = unmanaged.takeRetainedValue() as? [[String: Any]] else { return [] }
    var result: [DisplaySpaces] = []
    for entry in list {
        guard let uuid = entry["Display Identifier"] as? String else { continue }
        let spaces = (entry["Spaces"] as? [[String: Any]] ?? []).compactMap {
            ($0["ManagedSpaceID"] as? NSNumber)?.uint64Value
        }
        let current = ((entry["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? NSNumber)?.uint64Value ?? 0
        result.append(DisplaySpaces(uuid: uuid, spaces: spaces, current: current))
    }
    return result
}

func spacesFor(uuid: String) -> DisplaySpaces? {
    readDisplaySpaces().first { $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame }
}

/// Space-Info für einen Monitor. Bei ausgeschalteten „verschiedenen Spaces“ gibt macOS
/// nur einen gemeinsamen Eintrag („Main“) für alle Monitore zurück.
func spacesFor(screen: NSScreen, in info: [DisplaySpaces]? = nil) -> DisplaySpaces? {
    let list = info ?? readDisplaySpaces()
    if let uuid = screen.displayUUID,
       let match = list.first(where: { $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame }) {
        return match
    }
    return list.count == 1 ? list.first : nil
}

func currentSpaceID(uuid: String) -> UInt64 {
    spacesFor(uuid: uuid)?.current ?? 0
}

func currentIndex(uuid: String) -> Int? {
    spacesFor(uuid: uuid)?.currentIndex
}

// MARK: - macOS-Einstellung „Monitore verwenden verschiedene Spaces“

/// Gespeicherte Einstellung (gilt erst nach erneuter Anmeldung). spans-displays = true bedeutet „getrennte Spaces AUS“.
func separateSpacesSetting() -> Bool {
    let spaces = UserDefaults(suiteName: "com.apple.spaces")
    if let value = spaces?.object(forKey: "spans-displays") as? NSNumber { return !value.boolValue }
    return true // macOS-Standard: getrennte Spaces an
}

func setSeparateSpacesSetting(_ separate: Bool) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
    process.arguments = ["write", "com.apple.spaces", "spans-displays", "-bool", separate ? "false" : "true"]
    do {
        try process.run()
        process.waitUntilExit()
        log("Getrennte Spaces gespeichert: \(separate) (Status \(process.terminationStatus))")
        return process.terminationStatus == 0
    } catch {
        log("Getrennte Spaces konnte nicht gespeichert werden: \(error)")
        return false
    }
}

/// Zeigt den normalen macOS-Abmelden-Dialog.
@MainActor
func requestLogout() {
    var error: NSDictionary?
    let script = NSAppleScript(source: "tell application \"loginwindow\" to «event aevtlogo»")
    script?.executeAndReturnError(&error)
    if let error = error {
        log("Abmelden fehlgeschlagen: \(error)")
        HUD.shared.showMessage(L("Bitte selbst abmelden: Apple-Menü  → Abmelden", "Please log out yourself: Apple menu  → Log Out"))
    }
}
