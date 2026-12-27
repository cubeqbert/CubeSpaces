// CubeSpaces – AppDelegate.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var menuController: MenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            "cubeDuration": 0.4,
            "settleDelay": 0.12,
            "overlayDelay": 0.05,
            "syncLead": 0.03,
            "bigCube": true,
            "centerOnMain": true,
            "zoomAmount": 0.35,
            "zoomTime": 0.4,
            "transparency": 0.0,
            "glassEdges": false,
            "transition": "cube",
            "showHUD": true,
            "wrapAround": false,
            "autoEqualize": true,
            "edgeSwitch": false,
            "trackpadCube": false,   // Wischen mit 3/4 Fingern abfangen und per Würfel wechseln
            "trackpadVertical": false, // dazu auch hoch/runter (ersetzt Mission Control / App-Exposé per Geste)
            "edgeDelay": 0.6,
            "cornerDelay": 0.3,
            "reflection": false,
            "spanWindow": true,      // gemeinsames Fenster über mehrere Monitore (ein Bild für alle Teile)
            "startMode": "calm",     // „calm“: erst fotografieren, dann bewegen · „fast“: sofort losfahren
            "earlyStart": true,      // Würfel sofort starten, neuen Desktop nachreichen
            "digitDelay": 0.45,      // so lange wartet „1“ auf eine zweite Ziffer (nur bei mehr als 9 Desktops)
            "gpuUpload": true,       // neues Bild vorab in den Speicher der Grafikkarte legen
            "earlyHold": 0.26,       // Vorlauf vor der ersten Bewegung: der Wechsel (nach „switchLead“) und sein Stocken sind dann vorbei
            "switchLead": 0.07,      // Abstand zwischen sichtbarer Abdeckung und Wischgeste (Mac mini brauchte das)
            "reflectionStrength": 0.25,
            "perspective": 1.8,
            "tilt": 0.0,
            "swing": 0.0,
            "capStyle": "none",
            "clearCover": true,          // Abdeckung durchsichtig, bis ihr Inhalt da ist (kein schwarzes Aufblitzen)
            "surfacePreview": true,      // Foto des neuen Desktops ohne Hochladen einsetzen (kein Ruckler am Anfang)
            "cubeShape": "cube",
            "innerVisibility": 0.4,
            "invertSwipe": false,
            "safeSwitch": false,
            "followApps": true,          // Klick ins Dock/Cmd+Tab: Würfel zum Desktop des Programms (nur wenn macOS nicht selbst wischt)
        ])
        trimLogIfNeeded()
        removeObsoleteSettings()
        log("=== CubeSpaces 6.15 startet – \(ProcessInfo.processInfo.operatingSystemVersionString)")
        log("Getrennte Spaces pro Monitor: \(NSScreen.screensHaveSeparateSpaces)")
        log("SkyLight-Funktionen: \(cgsMainConnectionID != nil && cgsCopyManagedDisplaySpaces != nil)")

        let accessibility = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        log("Bedienungshilfen erlaubt: \(accessibility)")
        let capture = CGPreflightScreenCaptureAccess()
        log("Bildschirmaufnahme erlaubt: \(capture)")
        if !capture { CGRequestScreenCaptureAccess() }

        initialGridColumnsIfNeeded()
        Controller.shared.thumbnails = loadThumbnails()
        log("Vorschaubilder geladen: \(Controller.shared.thumbnails.count)")
        for screen in NSScreen.screens {
            let uuid = screen.displayUUID ?? "?"
            let ds = spacesFor(screen: screen)
            log("Monitor: \(screen.localizedName) einbezogen=\(isIncluded(screen)) uuid=\(uuid) frame=\(screen.frame) spaces=\(ds?.spaces.count ?? -1) grid-spalten=\(gridColumns(uuid: uuid, spaceCount: ds?.spaces.count ?? 0))")
        }

        registerHotkeys()
        EdgeSwitcher.shared.start()
        TrackpadSwipe.shared.update()
        AppFollower.shared.start()
        Controller.shared.noteSpaceChange()   // Ausgangs-Desktop für „Zurück“ merken
        prewarmCapWallpaper()
#if DIAGNOSE
        log("!!! ENTWICKLER-BAU mit Testmodus – nicht weitergeben")
        TestRun.startIfRequested()   // nur mit --test
#endif
        if !UserDefaults.standard.bool(forKey: "helpShown") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                Task { @MainActor in HelpWindow.shared.show() }
            }
        }

        let menu = MenuController()
        menuController = menu
        Controller.shared.onSpaceChange = { [weak menu] in
            menu?.updateTitle()
            SettingsWindow.shared.reloadIfVisible()
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                AppFollower.shared.lastSpaceChange = Date()
                Controller.shared.noteSpaceChange()
                Controller.shared.onSpaceChange?()
                prewarmCapWallpaper()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                Controller.shared.cachedContent = nil
                MonitorWatcher.shared.screensChanged()
            }
        }
        MonitorWatcher.shared.start()
        // nach dem Umstellen auf gemeinsame Spaces: mehr Desktops als vorher?
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            Task { @MainActor in
                let expected = UserDefaults.standard.integer(forKey: "expectedDesktopCount")
                guard expected > 0, !NSScreen.screensHaveSeparateSpaces,
                      let main = NSScreen.screens.first, let count = spacesFor(screen: main)?.spaces.count else { return }
                if count > expected {
                    log("Nach dem Umstellen \(count) statt \(expected) Desktops")
                    HUD.shared.showMessage(L("\(count) statt \(expected) Desktops – ⧉ → Überzählige entfernen", "\(count) instead of \(expected) desktops – ⧉ → remove extra ones"))
                } else {
                    UserDefaults.standard.removeObject(forKey: "expectedDesktopCount")
                }
            }
        }
        // nach dem Anmelden (z. B. nach dem Umstellen auf getrennte Spaces) ggf. angleichen
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            Task { @MainActor in _ = await Controller.shared.autoEqualizeIfNeeded(reason: "Start") }
        }

        // Bildschirmaufnahme-Liste vorab laden, damit der erste Wechsel schnell ist
        Task { @MainActor in
            if let content = await Controller.shared.shareableContent() {
                let found = content.applications.contains { $0.processID == getpid() }
                log("ScreenCaptureKit bereit, eigene App gefunden: \(found)")
            }
        }
    }
}

/// Einstellungen, die es nicht mehr gibt (frühere Versuche, SceneKit, fremde Testversionen 5.60–5.66),
/// einmalig aus den gespeicherten Einstellungen entfernen.
@MainActor
func removeObsoleteSettings() {
    let defaults = UserDefaults.standard
    let obsolete = ["sceneKit", "swapMaxWidth", "swapFullLater", "surfaceSwap", "colorTag", "newFaceMips",
                    "swapDelay", "singleWindow", "zoomPhase"]
    let present = obsolete.filter { defaults.object(forKey: $0) != nil }
    guard !present.isEmpty else { return }
    for key in present { defaults.removeObject(forKey: key) }
    log("Alte Einstellungen entfernt: \(present.joined(separator: ", "))")
}

