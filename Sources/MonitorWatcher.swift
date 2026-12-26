// CubeSpaces – MonitorWatcher.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Monitore anschließen / abziehen

@MainActor
final class MonitorWatcher {
    static let shared = MonitorWatcher()
    var known: Set<String> = []

    func start() {
        known = Set(NSScreen.screens.map { displayKey($0) })
    }

    func screensChanged() {
        let now = NSScreen.screens
        let keys = Set(now.map { displayKey($0) })
        let added = now.filter { !known.contains(displayKey($0)) }
        let removed = known.subtracting(keys).count
        known = keys
        guard !added.isEmpty || removed > 0 else { return }
        Controller.shared.lastAutoEqualize = ""

        log("--- Monitore geändert: \(added.count) neu, \(removed) entfernt")
        for screen in now {
            log("Monitor: \(screen.localizedName) einbezogen=\(isIncluded(screen)) frame=\(screen.frame) virtuell=\(isVirtualLike(screen))")
        }
        Controller.shared.clearThumbnails()
        if added.contains(where: { isIncluded($0) }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                Task { @MainActor in _ = await Controller.shared.autoEqualizeIfNeeded(reason: "Monitor angeschlossen") }
            }
        }
        if let screen = added.first {
            let state = isIncluded(screen) ? L("im Würfel einbezogen", "included in the cube") : L("nicht einbezogen (Einstellungen → Monitore)", "not included (Settings → Displays)")
            HUD.shared.showMessage(L("„\(screen.localizedName)“ angeschlossen – \(state)", "“\(screen.localizedName)” connected – \(state)"))
        } else {
            HUD.shared.showMessage(L("Monitor entfernt", "Display removed"))
        }
        Controller.shared.onSpaceChange?()
    }
}
