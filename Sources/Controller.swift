// CubeSpaces – Controller.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Steuerung

enum Command {
    case left, right, up, down
    case index(Int) // 0-basiert
}

struct Job {
    let screen: NSScreen
    let uuid: String
    let fromIndex: Int
    let targetIndex: Int
    let direction: Direction // für die Animation
}

@MainActor
final class Controller {
    static let shared = Controller()
    var busy = false

    /// Ein einzelner Monitor mit ausgeschalteten „verschiedenen Spaces“: Auf dem Mac mini machte die Wischgeste
    /// dann Hintergrund und Menüleiste schwarz (24.12.) → dort immer per Tastenkürzel wechseln.
    var gestureUnsafe: Bool { NSScreen.screens.count == 1 && !NSScreen.screensHaveSeparateSpaces }
    var gestureHintShown = false
    var lastMotionDuration: Double = 0
    var lastMotionStart: CFTimeInterval = 0   // Bewegungsbeginn des letzten Würfels (für die Messung)

    func showGestureHintIfNeeded() {
        guard gestureUnsafe, !gestureHintShown else { return }
        gestureHintShown = true
        log("Schutz: ein Monitor ohne verschiedene Spaces → sicherer Wechsel per Tastenkürzel")
        HUD.shared.showMessage(L("Sicherer Wechsel aktiv – Tipp: „verschiedene Spaces“ einschalten (Einstellungen → Monitore)",
                                 "Safe switching active – tip: turn on “separate Spaces” (Settings → Displays)"))
    }
    var cachedContent: SCShareableContent?
    var thumbnails: [Int: CGImage] = [:]   // Vorschaubilder der Desktops (Index → Bild)
    var faceImages: [Int: CGImage] = [:]   // größere Bilder für die Würfelseiten (nur im Speicher)
    var loggedColorInfo = false            // Farbraum der Aufnahmen einmal ins Protokoll
    var lastCaptureBlack = false           // letzte Aufnahme blieb schwarz (Dock hängt nach der Wischgeste?)
    var blackCaptureCount = 0              // wie oft hintereinander
#if DIAGNOSE
    // Diagnose: Bilder der nächsten Wechsel speichern (defaults write de.qbert.CubeSpaces debugSwitches -int 1)
    var debugSwitchesLeft = UserDefaults.standard.integer(forKey: "debugSwitches")
    var debugCounter = 0
    var debugContent: SCShareableContent?
    var debugStamp: String { "wechsel\(debugCounter)" }
#endif

    func clearThumbnails() {
        thumbnails = [:]
        faceImages = [:]
        try? FileManager.default.removeItem(at: thumbnailFolder)
        log("Vorschaubilder zurückgesetzt (Monitore geändert)")
    }

    /// Wie storeThumbnail, aber das Verkleinern und Schreiben läuft im Hintergrund.
    func storeThumbnailInBackground(_ source: CGImage, index: Int) async {
        let wantFace = (UserDefaults.standard.string(forKey: "cubeShape") ?? "cube") != "cube"
        let (thumb, face) = await Task.detached(priority: .utility) { () -> (CGImage?, CGImage?) in
            let thumb = makeThumbnail(source)
            let face = wantFace ? makeThumbnail(source, width: min(1920, source.width)) : nil
            if let thumb { saveThumbnail(thumb, index: index) }
            return (thumb, face)
        }.value
        if let thumb { thumbnails[index] = thumb }
        if let face { faceImages[index] = face }
    }

    func storeThumbnail(_ source: CGImage, index: Int) {
        guard let thumb = makeThumbnail(source) else { return }
        thumbnails[index] = thumb
        saveThumbnail(thumb, index: index)
        // Für „Würfel mit Nachbarn“ / „Prisma“ eine schärfere Fassung für die Würfelseiten behalten
        if (UserDefaults.standard.string(forKey: "cubeShape") ?? "cube") != "cube",
           let face = makeThumbnail(source, width: min(1920, source.width)) {
            faceImages[index] = face
        }
    }

    /// Fotografiert den aktuellen Desktop für die Übersicht (z. B. beim Öffnen des Menüs).
    func refreshCurrentThumbnail() async -> Bool {
        if busy { return false }
        let screens = includedScreens()
        guard let main = screens.first, let index = spacesFor(screen: main)?.currentIndex else { return false }
        let group = bigCubeGroup(screens)
        let combined = !NSScreen.screensHaveSeparateSpaces && UserDefaults.standard.bool(forKey: "bigCube") && group.count > 1
        let targets = combined ? group : [main]
        let images = await captureAll(targets, overlayWindows: [])
        guard !images.contains(where: { $0 == nil }) else { return false }
        let scene = targets.reduce(CGRect.null) { $0.union($1.frame) }
        let parts: [ScreenImage] = targets.indices.map { (frame: targets[$0].frame, image: images[$0]!) }
        guard let source = compositeImage(parts, scene: scene) else { return false }
        storeThumbnail(source, index: index)
        return true
    }
    var onSpaceChange: (@MainActor () -> Void)?

    func makeJobs(_ command: Command) -> [Job] {
        let info = readDisplaySpaces()
        var jobs: [Job] = []
        for screen in includedScreens() {
            guard let uuid = screen.displayUUID,
                  let ds = spacesFor(screen: screen, in: info),
                  let current = ds.currentIndex else {
                log("Monitor \(screen.localizedName): keine Space-Information")
                continue
            }
            let count = ds.spaces.count
            let cols = max(1, gridColumns(uuid: uuid, spaceCount: count))
            let col = current % cols
            let rowStart = current - col
            let lastRowStart = ((count - 1) / cols) * cols
            let wrap = UserDefaults.standard.bool(forKey: "wrapAround")
            var target: Int?
            switch command {
            case .left:
                if col > 0 { target = current - 1 }
                else if wrap { target = min(rowStart + cols - 1, count - 1) }
            case .right:
                if col < cols - 1 && current + 1 < count { target = current + 1 }
                else if wrap { target = rowStart }
            case .up:
                if current - cols >= 0 { target = current - cols }
                else if wrap { let t = lastRowStart + col; target = t < count ? t : t - cols }
            case .down:
                if current + cols < count { target = current + cols }
                else if wrap { target = col }
            case .index(let i): target = i < count ? i : nil
            }
            guard let t = target, t != current else { continue }
            let direction: Direction
            switch command {
            case .left: direction = .left      // auch beim Rundlauf in die gedrückte Richtung drehen
            case .right: direction = .right
            case .up: direction = .up
            case .down: direction = .down
            case .index:
                if t / cols == current / cols {
                    direction = t > current ? .right : .left
                } else {
                    direction = t > current ? .down : .up
                }
            }
            jobs.append(Job(screen: screen, uuid: ds.uuid, fromIndex: current, targetIndex: t, direction: direction))
        }
        return jobs
    }

    /// Wechselt den Desktop und nimmt das aktive Fenster mit (Titelleiste festhalten → wechseln → loslassen).
    func handleMove(_ command: Command) {
        if busy { log("Ignoriert – Wechsel läuft noch"); return }
        busy = true
        Task {
            _ = await waitUntil(timeout: 1.5) { !modifiersHeld() }
            let movingWindow = focusedStandardWindow()
            let spacesBefore = movingWindow.map { spaceIDs(of: $0) } ?? []
            guard let frame = focusedWindowFrame() else {
                log("Fenster mitnehmen: kein aktives Fenster gefunden")
                NSSound.beep()
                busy = false
                return
            }
            let jobs = makeJobs(command)
            if jobs.isEmpty {
                log("Fenster mitnehmen: nichts zu tun für \(command)")
                NSSound.beep()
                busy = false
                return
            }
            let grab = CGPoint(x: frame.midX, y: frame.minY + 6)
            log("--- Fenster mitnehmen: Rahmen \(frame), Griff \(grab)")
            let mouseBefore = mouseLocation()
            setCursorHidden(true)
            moveMouse(to: grab)
            try? await Task.sleep(nanoseconds: 30_000_000)
            postMouse(.leftMouseDown, at: grab)
            try? await Task.sleep(nanoseconds: 60_000_000)
            postMouse(.leftMouseDragged, at: CGPoint(x: grab.x + 1, y: grab.y))
            try? await Task.sleep(nanoseconds: 30_000_000)
            postMouse(.leftMouseDragged, at: grab)
            try? await Task.sleep(nanoseconds: 30_000_000)

            await run(jobs, grabPoint: grab)

            postMouse(.leftMouseUp, at: grab) // sicherheitshalber
            moveMouse(to: mouseBefore)
            setCursorHidden(false)
            if let window = movingWindow {
                let spacesAfter = spaceIDs(of: window)
                let target = jobs.first.flatMap { spacesFor(uuid: $0.uuid)?.current } ?? 0
                let moved = spacesAfter.contains(target)
                log("Fenster-Desktop vorher \(spacesBefore), nachher \(spacesAfter), Ziel \(target) → \(moved ? "MITGENOMMEN" : "NICHT mitgenommen")")
            }
            busy = false
            onSpaceChange?()
            showHUD(for: jobs)
        }
    }

    func showHUD(for jobs: [Job]) {
        guard let job = jobs.first else { return }
        let count = spacesFor(uuid: job.uuid)?.spaces.count ?? (job.targetIndex + 1)
        let index = spacesFor(uuid: job.uuid)?.currentIndex ?? job.targetIndex
        log("Einblendung: \(desktopTitle(index)) (Ziel war \(job.targetIndex + 1))")
        // kurz warten, bis der Desktop-Wechsel von macOS ganz abgeschlossen ist
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            Task { @MainActor in
                HUD.shared.show(index: index, count: count,
                                cols: gridColumns(uuid: job.uuid, spaceCount: count))
            }
        }
    }

    // „Zurück zum letzten Desktop“ (Ctrl+Option+Tab): merkt sich den vorherigen Desktop des Hauptmonitors –
    // egal ob über CubeSpaces, Mission Control oder Trackpad gewechselt wurde.
    var knownIndex: Int?
    var previousIndex: Int?

    /// Bei jedem Desktopwechsel aufrufen
    func noteSpaceChange() {
        let screen = includedScreens().first(where: { $0 == NSScreen.screens.first }) ?? includedScreens().first
        guard let screen, let index = spacesFor(screen: screen)?.currentIndex else { return }
        if index != knownIndex {
            if knownIndex != nil { previousIndex = knownIndex }
            knownIndex = index
        }
    }

    /// Zum vorherigen Desktop zurück (mit Shift: aktives Fenster mitnehmen)
    func goBack(move: Bool) {
        noteSpaceChange()
        guard let target = previousIndex, target != knownIndex else {
            log("Zurück: kein vorheriger Desktop bekannt")
            NSSound.beep()
            return
        }
        log("Zurück zum letzten Desktop \(target + 1)")
        if move { handleMove(.index(target)) } else { handle(.index(target)) }
    }

    func handle(_ command: Command) {
        if busy { log("Ignoriert – Wechsel läuft noch"); return }
        if UserDefaults.standard.bool(forKey: "autoEqualize"), let signature = desktopCountMismatch(), signature != lastAutoEqualize {
            Task {
                _ = await autoEqualizeIfNeeded(reason: "vor dem Wechsel")
                try? await Task.sleep(nanoseconds: 300_000_000)
                handle(command)
            }
            return
        }
        checkDesktopCounts()
        let jobs = makeJobs(command)
        if jobs.isEmpty {
            log("Nichts zu tun für \(command)")
            NSSound.beep()
            return
        }
        busy = true
        Task {
            await run(jobs)
            busy = false
            onSpaceChange?()
            showHUD(for: jobs)
            showGestureHintIfNeeded()
            prewarmCapWallpaper()   // Deckelbild für den nächsten Wechsel schon bereitlegen
        }
    }

    func waitUntil(timeout: Double, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return condition()
    }

    func shareableContent(refresh: Bool = false) async -> SCShareableContent? {
        if !refresh, let content = cachedContent { return content }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            cachedContent = content
            return content
        } catch {
            log("Bildschirmaufnahme nicht möglich (Recht fehlt?): \(error)")
            return nil
        }
    }

    /// Fotografiert alle Monitore parallel. Eigene Fenster (Overlays) werden ausgeblendet.
    /// Nimmt alle Monitore auf. Kommt ein (fast) schwarzes Bild zurück – macOS hat den Desktop
    /// gerade noch nicht fertig gezeichnet –, wird dieser Monitor kurz darauf erneut aufgenommen.
    func captureAll(_ screens: [NSScreen], overlayWindows: [Int]) async -> [CGImage?] {
        var images = await captureOnce(screens, overlayWindows: overlayWindows)
        var dark: [Int] = []
        for attempt in 1...3 {
            dark = images.indices.filter { i in images[i].map { averageBrightness($0) < 4 } ?? false }
            if dark.isEmpty { break }
            for i in dark {
                if let image = images[i] {
                    log("Aufnahme schwarz (\(screens[i].localizedName)), Versuch \(attempt): Helligkeit \(String(format: "%.1f", averageBrightness(image))), \(image.width)x\(image.height), Alpha \(image.alphaInfo.rawValue), \(image.bitsPerPixel) Bit, Farbraum \((image.colorSpace?.name as String?) ?? "ohne")")
                }
            }
            if attempt == 3 { break }
            try? await Task.sleep(nanoseconds: 60_000_000)
            let again = await captureOnce(dark.map { screens[$0] }, overlayWindows: overlayWindows)
            for (k, i) in dark.enumerated() where again[k] != nil { images[i] = again[k] }
        }
        // Weiter schwarz: lieber ohne Würfel wechseln als ein schwarzes Bild zeigen
        for i in dark { images[i] = nil }
        lastCaptureBlack = !dark.isEmpty
        return images
    }

    func captureOnce(_ screens: [NSScreen], overlayWindows: [Int]) async -> [CGImage?] {
        guard var content = await shareableContent() else { return screens.map { _ in nil } }
        var me = content.applications.filter { $0.processID == getpid() }
        if me.isEmpty && !overlayWindows.isEmpty {
            // eigene App nicht gefunden → frisch holen und Fenster einzeln ausblenden
            if let fresh = await shareableContent(refresh: true) { content = fresh }
            me = content.applications.filter { $0.processID == getpid() }
        }
        // Einstellungen und Hilfe gehören mit aufs Bild (sonst verschwinden sie schlagartig, sobald die
        // Abdeckung erscheint). Würfel, Einblendung und Übersicht bleiben ausgeblendet (rahmenlose Fenster).
        let ownIDs = Set(NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }.map { CGWindowID($0.windowNumber) })
        if !ownIDs.isSubset(of: Set(content.windows.map { $0.windowID })), let fresh = await shareableContent(refresh: true) {
            content = fresh
            me = content.applications.filter { $0.processID == getpid() }
        }
        let ownWindows = content.windows.filter { ownIDs.contains($0.windowID) }
        let excludedWindows = me.isEmpty ? content.windows.filter { overlayWindows.contains(Int($0.windowID)) } : []

        var requests: [(Int, SCContentFilter, SCStreamConfiguration)] = []
        for (index, screen) in screens.enumerated() {
            guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else {
                log("Monitor \(screen.localizedName) nicht in ScreenCaptureKit gefunden")
                continue
            }
            let filter = me.isEmpty
                ? SCContentFilter(display: display, excludingWindows: excludedWindows)
                : SCContentFilter(display: display, excludingApplications: me, exceptingWindows: ownWindows)
            let config = SCStreamConfiguration()
            // Höchstens 3840 Pixel breit aufnehmen: Retina-Bildschirme lieferten sonst Riesenbilder
            // (z. B. 6016 × 3384, ~80 MB), die nicht immer rechtzeitig angezeigt werden → schwarze Seiten.
            // ScreenCaptureKit verkleinert dabei selbst auf der Grafikkarte.
            let fullWidth = CGFloat(display.width) * screen.backingScaleFactor
            let scale = screen.backingScaleFactor * min(1, 3840 / max(1, fullWidth))
            config.width = Int((CGFloat(display.width) * scale).rounded())
            config.height = Int((CGFloat(display.height) * scale).rounded())
            config.showsCursor = false
            requests.append((index, filter, config))
        }

        let count = screens.count
        // Farbprofil jedes Monitors: Aufnahmen kommen als rohe Gerätewerte (DeviceRGB). Mit dem Profil
        // des Monitors versehen, rechnet macOS beim Zusammensetzen richtig um – sonst wirkt ein
        // Teilbild mit anderem Profil dunkler oder heller (Streifen an den Kanten der Würfelseiten).
        let displaySpaces = screens.map { $0.colorSpace?.cgColorSpace }
        let rawImages = await withTaskGroup(of: (Int, CGImage?).self, returning: [CGImage?].self) { group in
            for (index, filter, config) in requests {
                group.addTask {
                    do {
                        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                        return (index, image)
                    } catch {
                        log("Aufnahme fehlgeschlagen (Monitor \(index + 1)): \(error)")
                        return (index, nil)
                    }
                }
            }
            var result = [CGImage?](repeating: nil, count: count)
            for await (index, image) in group { result[index] = image }
            return result
        }
        // Gemessen (5.77): Ohne Kennzeichnung behandelt macOS die rohen Werte beim Anzeigen im Würfel wie
        // sRGB und rechnet sie auf das Monitorprofil um – die Mitteltöne wurden dadurch bis zu 10 % dunkler
        // als der echte Desktop (fällt bei dunkleren Bildern auf). Mit dem Profil des Monitors versehen,
        // zeigt der Würfel die Werte unverändert an. (Nur Kennzeichnung, die Pixel werden nicht umgerechnet.)
        let images: [CGImage?] = rawImages.enumerated().map { index, image in
            guard let image, let space = displaySpaces[index] else { return image }
            return image.copy(colorSpace: space) ?? image
        }
        if images.contains(where: { $0 == nil }) { cachedContent = nil }
        if !loggedColorInfo, images.count > 1 {
            loggedColorInfo = true
            for (index, image) in images.enumerated() {
                guard let image else { continue }
                let raw = (rawImages[index]?.colorSpace?.name as String?) ?? "ohne"
                let profile = screens[index].colorSpace?.localizedName ?? "?"
                let name = (image.colorSpace?.name as String?) ?? profile
                log("Aufnahme \(screens[index].localizedName): \(image.width)x\(image.height), Rohfarbraum \(raw), Monitorprofil „\(profile)“ → \(name), Helligkeit \(String(format: "%.0f", averageBrightness(image)))")
            }
        }
        return images
    }

    /// Wechselt einen Monitor auf den Ziel-Desktop. Sofort per Geste, sonst per Tastatur.
    /// Das Dock hat die Wischgeste nicht angenommen (24.12.: Wechsel 6→1 dauerte dadurch 8 s, weil es danach
    /// Desktop für Desktop weiterging). Reihenfolge jetzt: Grund festhalten, offenes Dock-Menü schließen,
    /// Geste wiederholen, dann in EINEM Schritt per macOS-Kürzel „Zu Schreibtisch N wechseln“.
    func rescueSwitch(_ job: Job) async -> Bool {
        let target = job.targetIndex
        func arrived() -> Bool { currentIndex(uuid: job.uuid) == target }
        let menu = openDockMenu()
        let button = CGEventSource.buttonState(.combinedSessionState, button: .left)
        let overview = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
            .map { axFind(AXUIElementCreateApplication($0.processIdentifier), identifier: "mc") != nil } ?? false
        log("Geste nicht angenommen (Dock-Menü offen: \(menu != nil), Maustaste gedrückt: \(button), Mission Control offen: \(overview), Tasten gehalten: \(modifiersHeld()), Maus \(mouseLocation()))")
        if let menu { AXUIElementPerformAction(menu, "AXCancel" as CFString) }
        try? await Task.sleep(nanoseconds: 60_000_000)
        guard let current = currentIndex(uuid: job.uuid) else { return false }
        if current == target { return true }
        postInstantSwipe(target > current ? .right : .left, steps: abs(target - current))
        if await waitUntil(timeout: 0.3, arrived) { log("Rettung: zweite Geste hat gewirkt"); return true }
        _ = await waitUntil(timeout: 1.0) { !modifiersHeld() }
        if postDesktopShortcut(index: target), await waitUntil(timeout: 1.2, arrived) {
            log("Rettung: Direktsprung hat gewirkt")
            return true
        }
        return false
    }

    /// Offenes Kontextmenü eines Dock-Symbols (solange es offen ist, wechselt das Dock keinen Desktop)
    func openDockMenu() -> AXUIElement? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        func children(_ element: AXUIElement) -> [AXUIElement] {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &value)
            return value as? [AXUIElement] ?? []
        }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.3)
        for list in children(root) {
            for item in children(list) {
                for child in children(item) {
                    var role: CFTypeRef?
                    AXUIElementCopyAttributeValue(child, "AXRole" as CFString, &role)
                    if role as? String == "AXMenu" { return child }
                }
            }
        }
        return nil
    }

    func switchScreen(_ job: Job, keyboardOnly: Bool = false) async -> Bool {
        if !mouseIsOn(job.screen) {
            setCursorHidden(true)
            moveMouse(to: job.screen.cgCenter)
            try? await Task.sleep(nanoseconds: 8_000_000)
        }
        for _ in 0..<12 {
            guard let ds = spacesFor(uuid: job.uuid), let current = ds.currentIndex else { return false }
            if current == job.targetIndex { return true }
            let dir: Direction = job.targetIndex > current ? .right : .left
            let steps = abs(job.targetIndex - current)
            let before = ds.current
            if keyboardOnly {
                _ = await waitUntil(timeout: 1.5) { !modifiersHeld() }
                // Beim Fenster-Mitnehmen: wenn möglich direkt springen (macOS-Kürzel „Zu Schreibtisch N wechseln“)
                if steps > 1, postDesktopShortcut(index: job.targetIndex) {
                    let target = job.targetIndex
                    if await waitUntil(timeout: 2.0, { currentIndex(uuid: job.uuid) == target }) { continue }
                    log("Direktsprung zu Desktop \(target + 1) hat nicht gewirkt → Schritt für Schritt")
                }
                // sonst Schritt für Schritt per Ctrl+Pfeil
                postArrow(dir)
                _ = await waitUntil(timeout: 1.2) { currentSpaceID(uuid: job.uuid) != before }
                continue
            }
            postInstantSwipe(dir, steps: steps)
            let changed = await waitUntil(timeout: 0.35) { currentSpaceID(uuid: job.uuid) != before }
            if !changed {
                log("Monitor \(job.screen.localizedName): Geste ohne Wirkung → Tastatur")
                _ = await waitUntil(timeout: 1.5) { !modifiersHeld() }
                postArrow(dir)
                _ = await waitUntil(timeout: 1.5) { currentSpaceID(uuid: job.uuid) != before }
                continue
            }
            if let now = currentIndex(uuid: job.uuid),
               abs(job.targetIndex - now) > abs(job.targetIndex - current) {
                let inverted = !UserDefaults.standard.bool(forKey: "invertSwipe")
                UserDefaults.standard.set(inverted, forKey: "invertSwipe")
                log("Geste lief in falsche Richtung → invertSwipe=\(inverted)")
            }
        }
        return currentIndex(uuid: job.uuid) == job.targetIndex
    }

    /// Übrige Würfelseiten mit Desktops belegen (Würfel mit Nachbarn / Prisma):
    /// Die Vorschaubilder gehören zum großen Würfel bzw. – ohne ihn – zum ersten Monitor.
    func makeRing(_ jobs: [Job]) -> RingInfo? {
        let defaults = UserDefaults.standard
        guard (defaults.string(forKey: "cubeShape") ?? "cube") != "cube",
              let count = spacesFor(uuid: jobs[0].uuid)?.spaces.count, count > 1 else { return nil }
        var pictures = thumbnails
        for (key, value) in faceImages { pictures[key] = value }
        log("Würfelform: \(defaults.string(forKey: "cubeShape") ?? "cube"), \(count) Desktops, \(pictures.count) Vorschaubilder")
        return RingInfo(from: jobs[0].fromIndex, target: jobs[0].targetIndex, count: count,
                        cols: gridColumns(uuid: jobs[0].uuid, spaceCount: count), images: pictures)
    }

    /// grabPoint: Wenn gesetzt, wird gerade ein Fenster an diesem Punkt festgehalten und mitgenommen.
    func run(_ jobs: [Job], grabPoint: CGPoint? = nil) async {
        let defaults = UserDefaults.standard
#if DIAGNOSE
        if debugSwitchesLeft > 0 { debugCounter += 1 }
#endif
        let duration = defaults.double(forKey: "cubeDuration")
        let settle = defaults.double(forKey: "settleDelay")
        let perspective = max(0.6, defaults.double(forKey: "perspective"))
        let t0 = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
        let t0Media = CACurrentMediaTime()

        log("--- Wechsel (\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?")): " + jobs.map { "\($0.screen.localizedName) \($0.fromIndex + 1)→\($0.targetIndex + 1) (\($0.direction.rawValue))" }.joined(separator: ", "))

        // 1. Alte Bilder
        let oldImages = await captureAll(jobs.map { $0.screen }, overlayWindows: [])
        let withAnimation = !oldImages.contains { $0 == nil }
        log("Alte Bilder: \(withAnimation ? "ok" : "FEHLT") nach \(ms()) ms")

        // 2. Overlays – großer Würfel über den Hauptmonitor und die bündig danebenstehenden Monitore,
        //    alle übrigen (z. B. versetztes iPad) bekommen je einen eigenen Würfel
        let group = bigCubeGroup(jobs.map { $0.screen })
        let groupIndices = Set(jobs.indices.filter { i in group.contains { $0 === jobs[i].screen } })
        let bigCube = defaults.bool(forKey: "bigCube") && groupIndices.count > 1
            && Set(jobs.map { $0.direction }).count == 1
        let sceneRect = group.reduce(CGRect.null) { $0.union($1.frame) }
        var overlays: [Overlay] = []
        var useBig = bigCube
        var oldComposite: CGImage?
        var oldThumbSource: CGImage?     // Vorschaubild des alten Desktops – erst später speichern (kostet Zeit)
        var thumbJobs: [(CGImage, Int)] = []   // Vorschaubilder, die nach dem Würfel gespeichert werden
        if withAnimation {
            let groupOld: [ScreenImage] = groupIndices.sorted().map { (frame: jobs[$0].screen.frame, image: oldImages[$0]!) }
            oldComposite = useBig ? compositeImage(groupOld, scene: sceneRect) : nil
            if useBig && oldComposite == nil { useBig = false; log("Zusammensetzen fehlgeschlagen → Würfel pro Monitor") }
            oldThumbSource = oldComposite ?? oldImages[0]
#if DIAGNOSE
            if let source = oldThumbSource, debugSwitchesLeft > 0 {
                saveDebugImage(source, name: "\(debugStamp)-1-alt-zusammengesetzt")
            }
#endif
            let mainFrame = NSScreen.screens.first?.frame ?? sceneRect
            // Großer Würfel ohne getrennte Spaces: EIN Fenster über alle beteiligten Monitore. Dann wird
            // jedes Bild nur einmal gerechnet und beide Hälften passen an der Grenze genau zusammen.
            let spanBig = useBig && !NSScreen.screensHaveSeparateSpaces && defaults.bool(forKey: "spanWindow")
            let firstInGroup = groupIndices.min()
            if spanBig { log("Großer Würfel in einem gemeinsamen Fenster über \(groupIndices.count) Monitore") }
            for (index, job) in jobs.enumerated() {
                let inBig = useBig && groupIndices.contains(index)
                let scene = inBig ? sceneRect : job.screen.frame
                let focusPoint = inBig && defaults.bool(forKey: "centerOnMain")
                    ? CGPoint(x: mainFrame.midX, y: mainFrame.midY)
                    : CGPoint(x: scene.midX, y: scene.midY)
                let spans = inBig && spanBig
                let shared = spans && index == firstInGroup
                let overlay = Overlay(frame: shared ? sceneRect : job.screen.frame, scene: scene, focus: focusPoint)
                // übrige Monitore der Gruppe: nur ein Standbild als Abdeckung UNTER dem gemeinsamen Fenster
                // (falls macOS das gemeinsame Fenster dort einen Moment später zeigt, blitzt nichts auf)
                overlay.passive = spans && !shared
                overlay.showStatic(inBig ? oldComposite! : oldImages[index]!)
                overlays.append(overlay)
            }
        }
        log("Fenster angelegt nach \(ms()) ms")
        let others = jobs.count - (useBig ? groupIndices.count : 0)
        log("Modus: \(useBig ? "ein großer Würfel über \(groupIndices.count) Monitore" + (others > 0 ? " + \(others) einzeln" : "") : "ein Würfel pro Monitor"), Zoom \(defaults.double(forKey: "zoomAmount")), Transparenz \(defaults.double(forKey: "transparency")), \(jobs.map { String($0.screen.maximumFramesPerSecond) }.joined(separator: "/")) Hz")

        if withAnimation { CATransaction.flush() }   // Standbilder schon einmal auf den Weg bringen
        // 2b. Warten, bis die Overlays wirklich auf dem Bildschirm sind (sonst sieht man den Wechsel kurz)
        func waitOverlaysVisible() async {
            CATransaction.flush()
            let begin = ms()
            let visible = await waitUntil(timeout: 0.15) {
                // Abdeckungen unter dem gemeinsamen Fenster sind verdeckt und melden nie „sichtbar“
                overlays.allSatisfy { $0.passive || $0.window.occlusionState.contains(.visible) }
            }
            let waited = ms() - begin
            try? await Task.sleep(nanoseconds: UInt64(UserDefaults.standard.double(forKey: "overlayDelay") * 1_000_000_000))
            log("Overlays sichtbar nach \(ms()) ms (gewartet \(waited) ms, \(visible ? "gemeldet" : "Zeitlimit"))")
        }

        // 2c. Schneller Start: Der Würfel beginnt SOFORT mit dem alten Bild herauszuzoomen.
        //     Gewechselt und fotografiert wird währenddessen darunter; die neue Seite zeigt so lange das
        //     Vorschaubild und bekommt das scharfe Foto, sobald es da ist (meist bevor sie ins Bild dreht).
        let transitionName = defaults.string(forKey: "transition") ?? "cube"
        // gilt für alle Würfelformen – nur nicht für Umblättern/Schieben/Überblenden
        let early = withAnimation && defaults.bool(forKey: "earlyStart")
            && !["flip", "slide", "fade"].contains(transitionName)
        // „Ruhig“ (6.09): Der Würfel steht als Standbild, bis Wechsel, Foto und alle Bilder fertig sind, und fährt erst
        // dann los. So fällt nichts Aufwendiges mehr in die Bewegung – unabhängig davon, wie schnell der Mac ist.
        let calm = early && defaults.string(forKey: "startMode") != "fast"
        struct ReadyPicture { let picture: CGImage; let preview: CGImage?; let previewSurface: IOSurface?; let surface: IOSurface? }
        var ready: [Int: ReadyPicture] = [:]
        var earlyStartTime: CFTimeInterval = 0
        // Reihenfolge (seit 5.92): erst die Standbilder sichtbar machen, dann SOFORT wechseln und den Würfel
        // aufbauen, während macOS den Wechsel verarbeitet. Das Stocken durch den Wechsel fällt so in die
        // Aufbauzeit statt in eine eigene Pause – der Würfel startet rund 0,15 s früher.
        func startCube() {
            let ring = makeRing(jobs)
            let placeholder = faceImages[jobs[0].targetIndex] ?? thumbnails[jobs[0].targetIndex]
            let zoomAmount = defaults.double(forKey: "zoomAmount")
            // Aufbau und Start in EINEM Stück übergeben: kein Bild kann einen halbfertigen Zustand zeigen
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (index, overlay) in overlays.enumerated() {
                let inBig = useBig && groupIndices.contains(index)
                let ringOwner = useBig ? inBig : index == 0
                let stand: CGImage = (ringOwner ? placeholder : nil) ?? (inBig ? oldComposite! : oldImages[index]!)
                overlay.prepare(to: stand, direction: jobs[index].direction,
                                perspective: perspective, zoomAmount: zoomAmount,
                                transparencyAmount: defaults.double(forKey: "transparency"),
                                rotationTime: duration, zoomTime: defaults.double(forKey: "zoomTime"),
                                ring: ringOwner ? ring : nil)
                if let r = ready[index] { overlay.updateNewImage(r.picture, preview: r.preview, previewSurface: r.previewSurface) }
            }
            log("Würfel vorbereitet nach \(ms()) ms")
            // Vorlauf: Die Bewegung beginnt erst, wenn die Wischgeste (nach „switchLead“) gesendet und das kurze
            // Stocken durch den Wechsel vorbei ist (gemessen: bis ~120 ms nach der Geste)
            // („Ruhig“: alles erledigt, nur kurz warten, bis der aufgebaute Würfel wirklich auf dem Bildschirm ist)
            let hold = calm ? 0.10 : max(0.03, min(0.4, defaults.double(forKey: "earlyHold")))
            earlyStartTime = CACurrentMediaTime() + hold
            lastMotionStart = earlyStartTime
            for overlay in overlays { overlay.start(at: earlyStartTime) }
            CATransaction.commit()
            CATransaction.flush()
            lastMotionDuration = overlays.filter { !$0.passive }.map { $0.totalDuration }.max() ?? duration
#if DIAGNOSE
            if debugSwitchesLeft > 0 {
                // stehender Würfel kurz vor der Bewegung: muss genau so aussehen wie der Desktop
                let stamp = debugStamp
                let screensToShoot = jobs.map { $0.screen }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    await self.saveDebugScreens(screensToShoot, name: "\(stamp)-3-vor-bewegung")
                }
            }
#endif
            log("Würfel gestartet nach \(ms()) ms (\(calm ? "ruhig, neues Bild \(ready.isEmpty ? "FEHLT" : "schon da")" : "Platzhalter: \(placeholder != nil ? "Vorschaubild" : "altes Bild")"))")
        }
        if withAnimation { await waitOverlaysVisible() }
        if early {
            // Würfel zuerst aufbauen und (mit Vorlauf) starten, dann erst wechseln. Gemessen auf dem Mac mini:
            // Kam die Geste direkt nach „Overlays sichtbar“, war die Abdeckung dort noch nicht wirklich auf dem
            // Bildschirm – man sah kurz das Wischen von macOS. Ein kleiner Abstand vor der Geste verhindert das.
            if !calm { startCube() }
            let lead = max(0, min(0.3, defaults.double(forKey: "switchLead")))
            try? await Task.sleep(nanoseconds: UInt64(lead * 1_000_000_000))
        }

        // 3. Unter dem Overlay wechseln
        let mouseBefore = mouseLocation()
        // 3a. Schnell: alle Monitore direkt hintereinander anstoßen, dann gemeinsam warten.
        // Der Monitor unter der Maus kommt zuerst (dort muss die Maus nicht springen).
        // Bei gemeinsamen Spaces teilen sich alle Monitore einen Eintrag → nur einmal wechseln.
        let ordered = jobs.filter { mouseIsOn($0.screen) } + jobs.filter { !mouseIsOn($0.screen) }
        var seen = Set<String>()
        let drivers = ordered.filter { seen.insert($0.uuid).inserted }
        let beforeIDs = drivers.map { currentSpaceID(uuid: $0.uuid) }
        var mouseMoved = false
        let dragging = grabPoint != nil
        // Beim Fenster-Mitnehmen zuerst nur der Monitor mit dem festgehaltenen Fenster
        // (die Maus darf sich nicht bewegen, sonst wird das Fenster verschoben)
        let firstDrivers = dragging ? drivers.filter { mouseIsOn($0.screen) } : drivers
        let laterDrivers = dragging ? drivers.filter { !mouseIsOn($0.screen) } : []
        let safeSwitch = UserDefaults.standard.bool(forKey: "safeSwitch") || gestureUnsafe
        for job in (dragging ? [] : firstDrivers) {
            if safeSwitch {
                // Sicherer Wechsel per macOS-Kürzel statt nachgemachter Wischgeste
                _ = await switchScreen(job, keyboardOnly: true)
                continue
            }
            if !mouseIsOn(job.screen) {
                setCursorHidden(true)
                moveMouse(to: job.screen.cgCenter)
                mouseMoved = true
                try? await Task.sleep(nanoseconds: 12_000_000)
            }
            postInstantSwipe(job.targetIndex > job.fromIndex ? .right : .left,
                             steps: abs(job.targetIndex - job.fromIndex))
            try? await Task.sleep(nanoseconds: 12_000_000)
        }
        if !dragging { _ = await waitUntil(timeout: 0.35) {
            drivers.indices.allSatisfy { i in
                !firstDrivers.contains { $0.uuid == drivers[i].uuid } || currentSpaceID(uuid: drivers[i].uuid) != beforeIDs[i]
            }
        } }
        // 3b. Absicherung: wer sein Ziel nicht erreicht hat, wird einzeln nachgezogen
        for job in firstDrivers where currentIndex(uuid: job.uuid) != job.targetIndex {
            if !dragging && !safeSwitch, await rescueSwitch(job) { continue }
            if !dragging { log("Monitor \(job.screen.localizedName): schneller Weg nicht erreicht → einzeln") }
            let ok = await switchScreen(job, keyboardOnly: dragging)
            if !ok { log("Monitor \(job.screen.localizedName): Ziel nicht erreicht") }
        }
        // 3c. Fenster loslassen, danach die übrigen Monitore wechseln
        if let grab = grabPoint {
            postMouse(.leftMouseUp, at: grab)
            try? await Task.sleep(nanoseconds: 60_000_000)
            for job in laterDrivers where currentIndex(uuid: job.uuid) != job.targetIndex {
                let ok = await switchScreen(job)
                if !ok { log("Monitor \(job.screen.localizedName): Ziel nicht erreicht") }
            }
        }
        if mouseMoved || cursorHidden {
            moveMouse(to: mouseBefore)
            setCursorHidden(false)
        }
        log("Gewechselt nach \(ms()) ms (Maus bewegt: \(mouseMoved))\(safeSwitch ? " – sicherer Wechsel per Tastenkürzel" : "")"
            + (early && !calm ? String(format: ", %.0f ms nach Würfelstart", (CACurrentMediaTime() - earlyStartTime) * 1000) : ""))
        // Beim Tastenkürzel läuft unter dem Overlay noch die macOS-Animation → etwas länger warten
        try? await Task.sleep(nanoseconds: UInt64(max(0, settle + (safeSwitch ? 0.4 : 0)) * 1_000_000_000))

        guard withAnimation else { return }

        // 4. Neue Bilder
        let newImages = await captureAll(jobs.map { $0.screen }, overlayWindows: overlays.map { $0.window.windowNumber })
        log("Neue Bilder: \(newImages.contains { $0 == nil } ? "FEHLT" : "ok") nach \(ms()) ms"
            + (early && !calm ? String(format: ", %.0f ms nach Würfelstart", (CACurrentMediaTime() - earlyStartTime) * 1000) : ""))
        // Selbstheilung: Ist der Desktop nach dem Wechsel per Wischgeste wirklich schwarz, hängt das Dock
        // (beobachtet auf dem Mac mini M4). Dann dauerhaft auf den sicheren Wechsel umstellen und das Dock neu starten.
        // Nur eingreifen, wenn es bei zwei Wechseln hintereinander passiert – ein einzelnes schwarzes Foto
        // kann auch ein zu früher Moment sein (Mac mini, 24.12.: einmal schwarz, danach alles normal)
        if lastCaptureBlack { blackCaptureCount += 1 } else { blackCaptureCount = 0 }
        if lastCaptureBlack && blackCaptureCount < 2 {
            log("Hinweis: Aufnahme nach dem Wechsel schwarz (\(blackCaptureCount)×) – noch kein Eingriff")
        }
        if lastCaptureBlack && blackCaptureCount >= 2 && !safeSwitch {
            blackCaptureCount = 0
            UserDefaults.standard.set(true, forKey: "safeSwitch")
            log("WARNUNG: Desktop nach Wischgeste schwarz → sicherer Wechsel per Tastenkürzel eingeschaltet, Dock wird neu gestartet")
            let restart = Process()
            restart.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            restart.arguments = ["Dock"]
            try? restart.run()
            let spanning = !NSScreen.screensHaveSeparateSpaces
            HUD.shared.showMessage(spanning
                ? L("Wischgeste klappt hier nicht – CubeSpaces wechselt jetzt per Tastenkürzel. Tipp: „Monitore verwenden verschiedene Spaces“ wieder einschalten (Einstellungen → Monitore). Fehlt die Menüleiste: neu starten.",
                    "Swipe gesture fails here – CubeSpaces now switches via keyboard shortcut. Tip: turn “Displays have separate Spaces” back on (Settings → Displays). If the menu bar is missing: restart.")
                : L("Wischgeste klappt auf diesem Mac nicht – CubeSpaces wechselt jetzt per Tastenkürzel. Fehlt die Menüleiste, bitte einmal neu starten.",
                    "Swipe gesture fails on this Mac – CubeSpaces now switches via keyboard shortcut. If the menu bar is missing, please restart once."))
            SettingsWindow.shared.reloadIfVisible()
            closeOverlays(overlays)
            return
        }

        // 5. Würfel auf allen Monitoren gleichzeitig
        if !newImages.contains(where: { $0 == nil }) || early {
            let complete = !newImages.contains(where: { $0 == nil })
            if let first = newImages.first ?? nil { log("Bildgröße: \(first.width)x\(first.height)") }
            let allNew: [ScreenImage] = complete ? jobs.indices.map { (frame: jobs[$0].screen.frame, image: newImages[$0]!) } : []
            let zoomAmount = defaults.double(forKey: "zoomAmount")
            let groupNew: [ScreenImage] = complete ? groupIndices.sorted().map { allNew[$0] } : []
            // Zusammensetzen im Hintergrund (der Haupt-Thread bleibt frei, der Würfel läuft ruckelfrei weiter)
            let newComposite: CGImage? = (useBig && complete)
                ? await Task.detached(priority: calm ? .userInitiated : .utility) { compositeImage(groupNew, scene: sceneRect) }.value
                : nil
            let startTime: CFTimeInterval
            if early {
                if calm {
                    // a) ruhiger Start: alle Bilder fertig in die Grafikkarte legen, DANN losfahren
                    if complete {
                        for (index, overlay) in overlays.enumerated() where !overlay.passive {
                            let picture = (useBig && groupIndices.contains(index) ? newComposite : nil) ?? newImages[index]!
                            async let sharp = Task.detached(priority: .userInitiated) { uploadedSurfaceFor(picture, pause: 0) }.value
                            let (preview, previewSurface) = await Task.detached(priority: .userInitiated) { () -> (CGImage?, IOSurface?) in
                                let preview = picture.width > 2560 ? makeThumbnail(picture, width: 2048) : nil
                                return (preview, preview.flatMap { uploadedSurfaceFor($0, pause: 0) })
                            }.value
                            ready[index] = ReadyPicture(picture: picture, preview: preview, previewSurface: previewSurface, surface: await sharp)
                        }
                    }
                    startCube()
                    for (index, overlay) in overlays.enumerated() {
                        guard let r = ready[index], r.preview != nil else { continue }
                        let started = earlyStartTime
                        let due = started + overlay.sharpSwapDelay
                        Task { @MainActor in
                            let wait = due - CACurrentMediaTime()
                            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                            overlay.setSharpFace(r.surface, image: r.picture)
                            log(String(format: "Scharfes Bild eingesetzt %.0f ms nach Würfelstart", (CACurrentMediaTime() - started) * 1000))
                        }
                    }
                } else if complete {
                // b) schneller Start: nur das scharfe Bild in die laufenden Würfel einsetzen
                    for (index, overlay) in overlays.enumerated() {
                        if overlay.passive { continue }
                        let inBig = useBig && groupIndices.contains(index)
                        let picture = (inBig ? newComposite : nil) ?? newImages[index]!
                        // im Hintergrund: mittlere Fassung (sofort) und volle Auflösung im Grafikspeicher (später)
                        let previewInMemory = defaults.bool(forKey: "surfacePreview")
                        let (preview, previewSurface) = await Task.detached(priority: .userInitiated) { () -> (CGImage?, IOSurface?) in
                            let preview = picture.width > 2560 ? makeThumbnail(picture, width: 2048) : nil
                            return (preview, previewInMemory ? preview.flatMap { uploadedSurfaceFor($0, pause: 2000) } : nil)
                        }.value
                        overlay.updateNewImage(picture, preview: preview, previewSurface: previewSurface)
                        if preview != nil {
                            let started = earlyStartTime
                            let due = started + overlay.sharpSwapDelay
                            Task { @MainActor in
                                // erst jetzt, in Ruhe und in kleinen Stücken: die volle Auflösung vorbereiten
                                let surface = await Task.detached(priority: .utility) { uploadedSurfaceFor(picture) }.value
                                let wait = due - CACurrentMediaTime()
                                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                                overlay.setSharpFace(surface, image: picture)
                                log(String(format: "Scharfes Bild eingesetzt %.0f ms nach Würfelstart", (CACurrentMediaTime() - started) * 1000))
                            }
                        }
                    }
                    log("Neues Bild eingesetzt nach \(ms()) ms")
                }
                startTime = earlyStartTime
            } else {
                // a) Würfel auf allen Monitoren vorbereiten und an den Bildschirm-Server schicken,
                //    damit die großen Bilder schon hochgeladen sind, bevor die Drehung beginnt
                let ring = makeRing(jobs)
                for (index, overlay) in overlays.enumerated() {
                    let inBig = useBig && groupIndices.contains(index)
                    let ringHere = (useBig ? inBig : index == 0) ? ring : nil
                    overlay.prepare(to: (inBig ? newComposite : nil) ?? newImages[index]!, direction: jobs[index].direction,
                                    perspective: perspective, zoomAmount: zoomAmount,
                                    transparencyAmount: defaults.double(forKey: "transparency"),
                                    rotationTime: duration, zoomTime: defaults.double(forKey: "zoomTime"),
                                    ring: ringHere)
                }
                CATransaction.flush()
                try? await Task.sleep(nanoseconds: UInt64(UserDefaults.standard.double(forKey: "syncLead") * 1_000_000_000))
                // b) Gemeinsame Startzeit leicht in der Zukunft → alle Monitore starten im selben Moment
                startTime = CACurrentMediaTime() + 0.03
                let limit = (overlays.filter { !$0.passive }.map { $0.totalDuration }.max() ?? duration) + 1.5
                let byTimeout = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    // Sicherheitsnetz: Meldet Core Animation das Ende nicht, werden die schwarzen
                    // Overlay-Fenster spätestens nach Ablauf der Animation + 1,5 s trotzdem geschlossen.
                    let once = ResumeOnce(continuation)
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    CATransaction.setCompletionBlock { once.resume(false) }
                    for overlay in overlays { overlay.start(at: startTime) }
                    CATransaction.commit()
                    DispatchQueue.main.asyncAfter(deadline: .now() + limit) { once.resume(true) }
                }
                if byTimeout { log("WARNUNG: Animationsende nicht gemeldet → Overlays per Zeitlimit geschlossen") }
                log(String(format: "Übergang lief von %.0f bis %.0f ms", (startTime - t0Media) * 1000, (CACurrentMediaTime() - t0Media) * 1000))
            }
#if DIAGNOSE
            if debugSwitchesLeft > 0, let composite = newComposite ?? newImages.first ?? nil {
                saveDebugImage(composite, name: "\(debugStamp)-2-neu-zusammengesetzt")
                // Während der Animation beide Monitorteile MIT den eigenen Fenstern fotografieren
                let total = overlays.filter { !$0.passive }.map { $0.totalDuration }.max() ?? duration
                let stamp = debugStamp
                let screensToShoot = bigCubeGroup(jobs.map { $0.screen })
                Task { @MainActor in
                    for fraction in [0.05, 0.12, 0.2, 0.3, 0.5, 0.7, 0.8, 0.88, 0.93, 0.97] {
                        let wait = startTime + total * fraction - CACurrentMediaTime()
                        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) } else { continue }
                        await self.saveDebugScreens(screensToShoot, name: "\(stamp)-4-animation-\(Int(fraction * 100))")
                    }
                }
            }
#endif
            // Vorschaubilder erst NACH dem Würfel speichern: Verkleinern und Schreiben großer Bilder während
            // der Bewegung kostete gemessen jedes Mal ein Bild (Mikroruckler kurz nach dem Herauszoomen)
            if let source = oldThumbSource { thumbJobs.append((source, jobs[0].fromIndex)) }
            if let source = newComposite ?? newImages.first ?? nil { thumbJobs.append((source, jobs[0].targetIndex)) }
            // bis zum Ende der Animation warten
            let remaining = startTime + (overlays.filter { !$0.passive }.map { $0.totalDuration }.max() ?? duration) - CACurrentMediaTime() + 0.03
            if remaining > 0 { try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) }
#if DIAGNOSE
            if debugSwitchesLeft > 0 {
                // letztes Würfelbild (noch mit Overlay) festhalten – zum Vergleich mit dem echten Desktop
                await saveDebugScreens(bigCubeGroup(jobs.map { $0.screen }), name: "\(debugStamp)-5-ende-mit-wuerfel")
            }
#endif
        }
        closeOverlays(overlays)
        log("Fertig nach \(ms()) ms")
        for (source, index) in thumbJobs { await storeThumbnailInBackground(source, index: index) }
#if DIAGNOSE
        if debugSwitchesLeft > 0 {
            debugSwitchesLeft -= 1
            UserDefaults.standard.set(debugSwitchesLeft, forKey: "debugSwitches")
            log("Diagnosebilder gespeichert: ~/Library/Logs/CubeSpaces-Diagnose/\(debugStamp)-*")
        }
#endif
        // Vorschaubild des neuen Desktops in Ruhe neu aufnehmen (für die übrigen Würfelseiten)
        if (defaults.string(forKey: "cubeShape") ?? "cube") != "cube" {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                _ = await Controller.shared.refreshCurrentThumbnail()
            }
        }
    }

    /// Fügt auf jedem Monitor `count` Desktops hinzu (count > 0) oder entfernt die letzten (count < 0).
    func changeDesktops(by count: Int) async {
        if busy || count == 0 { return }
        busy = true
        defer { busy = false; onSpaceChange?() }
        guard let dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else {
            log("Dock nicht gefunden")
            return
        }
        let dock = AXUIElementCreateApplication(dockPID)
        log("--- Desktops ändern um \(count) pro Monitor")
        toggleMissionControl()
        var mc: AXUIElement?
        let opened = await waitUntil(timeout: 2.5) {
            mc = axFind(dock, identifier: "mc")
            return mc != nil
        }
        guard opened, let missionControl = mc else {
            log("Mission Control ließ sich nicht öffnen / nicht finden")
            return
        }
        try? await Task.sleep(nanoseconds: 450_000_000) // Mission-Control-Animation abwarten

        var displays = axFindAll(missionControl, identifier: "mc.display")
        // nur einbezogene Monitore ändern
        let includedIDs = Set(includedScreens().map { $0.displayID })
        displays = displays.filter { display in
            guard let id = axAttribute(display, "AXDisplayID") as? NSNumber else { return true }
            return includedIDs.contains(id.uint32Value)
        }
        log("Mission Control: \(displays.count) Monitor-Bereiche gefunden")
        // Gemeinsame Spaces: alle Bereiche zeigen dieselben Desktops → nur einmal ändern
        if !NSScreen.screensHaveSeparateSpaces || readDisplaySpaces().count == 1 {
            displays = Array(displays.prefix(1))
            log("Gemeinsame Spaces → nur ein Bereich wird geändert")
        }
        if let first = displays.first { log("mc.display Attribute: \(axAttributeNames(first))") }

        for display in displays {
            guard let spaces = axFind(display, identifier: "mc.spaces") else {
                log("mc.spaces nicht gefunden")
                continue
            }
            if count > 0 {
                guard let addButton = axFind(spaces, identifier: "mc.spaces.add") else {
                    log("+-Knopf nicht gefunden")
                    continue
                }
                for _ in 0..<count {
                    let r = AXUIElementPerformAction(addButton, kAXPressAction as CFString)
                    log("Desktop hinzugefügt: \(r.rawValue)")
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
            } else {
                for _ in 0..<(-count) {
                    guard let list = axFind(spaces, identifier: "mc.spaces.list") else {
                        log("Desktop-Liste nicht gefunden")
                        break
                    }
                    let buttons = axChildren(list)
                    guard buttons.count > 1, let last = buttons.last else {
                        log("Nur noch ein Desktop – nichts entfernt")
                        break
                    }
                    let actions = axActionNames(last)
                    let action = actions.first { $0.contains("Remove") } ?? "AXRemoveDesktop"
                    let r = AXUIElementPerformAction(last, action as CFString)
                    log("Desktop entfernt (\(action)): \(r.rawValue), Aktionen: \(actions)")
                    try? await Task.sleep(nanoseconds: 350_000_000)
                }
            }
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        toggleMissionControl()
        try? await Task.sleep(nanoseconds: 500_000_000)
        cachedContent = nil
        for ds in readDisplaySpaces() { log("Jetzt \(ds.spaces.count) Desktops auf \(ds.uuid)") }
    }

    /// Gleicht die Desktop-Anzahl an: jeder einbezogene Monitor bekommt so viele Desktops wie der mit den meisten.
    /// (nur nötig bei getrennten Spaces – sonst teilen sich alle Monitore dieselben Desktops)
    /// toMain: Ziel ist die Anzahl des Hauptmonitors (für den Automatikbetrieb), sonst die größte Anzahl.
    func equalizeDesktops(toMain: Bool = false, quiet: Bool = false) async {
        if busy { return }
        let screens = includedScreens()
        let counts = screens.map { (screen: $0, count: spacesFor(screen: $0)?.spaces.count ?? 0) }
        let reference = toMain ? counts.first?.count : counts.map({ $0.count }).max()
        guard let target = reference, target > 0, counts.contains(where: { $0.count < target }) else {
            if !quiet { HUD.shared.showMessage(L("Alle Monitore haben schon gleich viele Desktops", "All displays already have the same number of desktops")) }
            return
        }
        guard let dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else { return }
        busy = true
        defer { busy = false; onSpaceChange?() }
        log("--- Desktops angleichen auf \(target): " + counts.map { "\($0.screen.localizedName)=\($0.count)" }.joined(separator: ", "))
        let dock = AXUIElementCreateApplication(dockPID)
        toggleMissionControl()
        var mc: AXUIElement?
        guard await waitUntil(timeout: 2.5, { mc = axFind(dock, identifier: "mc"); return mc != nil }), let missionControl = mc else {
            log("Mission Control ließ sich nicht öffnen")
            return
        }
        try? await Task.sleep(nanoseconds: 450_000_000)
        for display in axFindAll(missionControl, identifier: "mc.display") {
            guard let idNumber = axAttribute(display, "AXDisplayID") as? NSNumber,
                  let entry = counts.first(where: { $0.screen.displayID == idNumber.uint32Value }),
                  entry.count < target,
                  let spaces = axFind(display, identifier: "mc.spaces"),
                  let add = axFind(spaces, identifier: "mc.spaces.add") else { continue }
            for _ in 0..<(target - entry.count) {
                AXUIElementPerformAction(add, kAXPressAction as CFString)
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            log("\(entry.screen.localizedName): \(target - entry.count) Desktop(s) hinzugefügt")
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        toggleMissionControl()
        try? await Task.sleep(nanoseconds: 500_000_000)
        cachedContent = nil
        HUD.shared.showMessage(L("Alle Monitore haben jetzt \(target) Desktops", "All displays now have \(target) desktops"))
    }

    /// Vor dem Umstellen auf gemeinsame Spaces: Zusatzmonitore auf einen Desktop reduzieren.
    /// (macOS hängt deren Desktops sonst an die des Hauptmonitors an – aus 6/6/6 würden 16.)
    func reduceSecondaryDesktops() async {
        guard NSScreen.screensHaveSeparateSpaces, !busy,
              let mainID = NSScreen.screens.first?.displayID,
              let dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        else { return }
        let extra = NSScreen.screens.dropFirst().map { (spacesFor(screen: $0)?.spaces.count ?? 1) - 1 }.reduce(0, +)
        guard extra > 0 else { return }
        busy = true
        defer { busy = false; onSpaceChange?() }
        log("--- Zusatzmonitore auf je einen Desktop reduzieren (\(extra) Desktops)")
        let dock = AXUIElementCreateApplication(dockPID)
        toggleMissionControl()
        var mc: AXUIElement?
        guard await waitUntil(timeout: 2.5, { mc = axFind(dock, identifier: "mc"); return mc != nil }), let missionControl = mc else {
            log("Mission Control ließ sich nicht öffnen")
            return
        }
        try? await Task.sleep(nanoseconds: 450_000_000)
        for display in axFindAll(missionControl, identifier: "mc.display") {
            guard let idNumber = axAttribute(display, "AXDisplayID") as? NSNumber, idNumber.uint32Value != mainID,
                  let spaces = axFind(display, identifier: "mc.spaces") else { continue }
            for _ in 0..<20 {
                guard let list = axFind(spaces, identifier: "mc.spaces.list") else { break }
                let buttons = axChildren(list)
                guard buttons.count > 1, let last = buttons.last else { break }
                AXUIElementPerformAction(last, "AXRemoveDesktop" as CFString)
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        toggleMissionControl()
        try? await Task.sleep(nanoseconds: 500_000_000)
        log("Zusatzmonitore reduziert: " + NSScreen.screens.map { "\($0.localizedName)=\(spacesFor(screen: $0)?.spaces.count ?? 0)" }.joined(separator: ", "))
    }

    /// Anzahl der Desktops festlegen (bei getrennten Spaces auf allen einbezogenen Monitoren).
    func setDesktopCount(_ target: Int) async {
        guard target >= 1, let main = includedScreens().first, let current = spacesFor(screen: main)?.spaces.count else { return }
        log("--- Desktop-Anzahl festlegen: \(current) → \(target)")
        if target != current { await changeDesktops(by: target - current) }
        if NSScreen.screensHaveSeparateSpaces { await equalizeDesktops(toMain: true, quiet: true) }
        UserDefaults.standard.removeObject(forKey: "expectedDesktopCount")
        HUD.shared.showMessage(L("Jetzt \(spacesFor(screen: main)?.spaces.count ?? target) Desktops", "Now \(spacesFor(screen: main)?.spaces.count ?? target) desktops"))
    }

    /// Unterschiedliche Desktop-Anzahl bei getrennten Spaces? (Signatur z. B. "6/1/1", sonst nil)
    func desktopCountMismatch() -> String? {
        guard NSScreen.screensHaveSeparateSpaces else { return nil }
        let screens = includedScreens()
        guard screens.count > 1 else { return nil }
        let counts = screens.map { spacesFor(screen: $0)?.spaces.count ?? 0 }
        guard let main = counts.first, counts.contains(where: { $0 < main }) else { return nil }
        return counts.map(String.init).joined(separator: "/")
    }

    /// Automatisch angleichen (Option „Desktop-Anzahl automatisch angleichen“), pro Konstellation nur ein Versuch.
    var lastAutoEqualize = ""
    func autoEqualizeIfNeeded(reason: String) async -> Bool {
        guard UserDefaults.standard.bool(forKey: "autoEqualize"), !busy,
              let signature = desktopCountMismatch(), signature != lastAutoEqualize else { return false }
        lastAutoEqualize = signature
        log("Automatisch angleichen (\(reason)): \(signature)")
        await equalizeDesktops(toMain: true, quiet: true)
        return true
    }

    /// Warnt (einmal pro Konstellation), wenn bei getrennten Spaces die Desktop-Anzahl auseinanderläuft.
    var warnedMismatch = ""
    func checkDesktopCounts() {
        guard NSScreen.screensHaveSeparateSpaces, !UserDefaults.standard.bool(forKey: "autoEqualize") else { return }
        let screens = includedScreens()
        let counts = screens.map { spacesFor(screen: $0)?.spaces.count ?? 0 }
        guard let maxCount = counts.max(), let minCount = counts.min(), maxCount != minCount else { return }
        let signature = counts.map(String.init).joined(separator: "/")
        if signature == warnedMismatch { return }
        warnedMismatch = signature
        let detail = zip(screens, counts).map { "\($0.localizedName): \($1)" }.joined(separator: ", ")
        log("Ungleiche Desktop-Anzahl bei getrennten Spaces: \(detail)")
        HUD.shared.showMessage(L("Ungleiche Desktop-Anzahl – ⧉ → angleichen", "Unequal desktop count – ⧉ → equalize"))
    }

    /// Menüpunkt „Geste testen“: probiert die Wischgeste auf dem Hauptmonitor und protokolliert das Ergebnis.
    func gestureSelfTest() async {
        guard let screen = NSScreen.screens.first, let uuid = screen.displayUUID else { return }
        log("=== Gestentest auf \(screen.localizedName), invertSwipe=\(UserDefaults.standard.bool(forKey: "invertSwipe"))")
        let mouseBefore = CGEvent(source: nil)?.location ?? .zero
        moveMouse(to: screen.cgCenter)
        try? await Task.sleep(nanoseconds: 300_000_000)
        for dir in [Direction.right, Direction.left] {
            let before = currentIndex(uuid: uuid) ?? -1
            postInstantSwipe(dir, steps: 1)
            try? await Task.sleep(nanoseconds: 600_000_000)
            let after = currentIndex(uuid: uuid) ?? -1
            log("Geste \(dir.rawValue): Desktop \(before + 1) → \(after + 1)")
        }
        moveMouse(to: mouseBefore)
        log("=== Gestentest Ende")
    }
}

/// Mittlere Helligkeit eines Bildes (0–255), grob über ein 16×16-Abbild – nur fürs Protokoll.
func averageBrightness(_ image: CGImage) -> Double {
    let size = 16
    // Kontext mit eigenem Speicher anlegen und danach auslesen (ein Zeiger auf ein Swift-Array
    // wäre nur während des Aufrufs gültig – das ergab zuvor falsche „schwarz“-Meldungen)
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let data = ctx.data else { return -1 }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: size * size * 4)
    var sum = 0.0
    for i in stride(from: 0, to: pixels.count, by: 4) {
        sum += 0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])
    }
    return sum / Double(size * size)
}

// MARK: - Diagnose: Bilder in ~/Library/Logs/CubeSpaces-Diagnose (nur im Entwickler-Bau, siehe build.sh)

#if DIAGNOSE
let debugFolder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/CubeSpaces-Diagnose", isDirectory: true)

func saveDebugImage(_ image: CGImage, name: String) {
    try? FileManager.default.createDirectory(at: debugFolder, withIntermediateDirectories: true)
    let url = debugFolder.appendingPathComponent(name.replacingOccurrences(of: " ", with: "_") + ".jpg")
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    CGImageDestinationFinalize(dest)
}

extension Controller {
    /// Fotografiert alle Monitore GLEICHZEITIG samt aller Fenster (auch der eigenen Würfel-Fenster)
    /// und fügt sie nach ihrer Lage zu einem Bild zusammen.
    func saveDebugScreens(_ screens: [NSScreen], name: String) async {
        var found = debugContent
        if found == nil {
            found = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
        guard let content = found else { return }
        debugContent = content
        var requests: [(Int, SCContentFilter, SCStreamConfiguration)] = []
        for (index, screen) in screens.enumerated() {
            guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { continue }
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * screen.backingScaleFactor)
            config.height = Int(CGFloat(display.height) * screen.backingScaleFactor)
            config.showsCursor = false
            requests.append((index, SCContentFilter(display: display, excludingWindows: []), config))
        }
        let images = await withTaskGroup(of: (Int, CGImage?).self, returning: [Int: CGImage].self) { group in
            for (index, filter, config) in requests {
                group.addTask { (index, try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)) }
            }
            var result: [Int: CGImage] = [:]
            for await (index, image) in group { if let image { result[index] = image } }
            return result
        }
        let parts: [ScreenImage] = images.keys.sorted().map { (frame: screens[$0].frame, image: images[$0]!) }
        let scene = parts.reduce(CGRect.null) { $0.union($1.frame) }
        if let stitched = compositeImage(parts, scene: scene) {
            saveDebugImage(stitched, name: name)
        }
    }
}
#endif


/// Erst die Abdeckungen (Standbild unter dem gemeinsamen Fenster) schließen, dann die übrigen –
/// sonst ist auf Dell (2) für einen Moment das alte Standbild zu sehen (Aufblitzen/Versatz am Ende).
@MainActor func closeOverlays(_ overlays: [Overlay]) {
    // Erst ALLE Fenster ausblenden (fast gleichzeitig auf allen Monitoren), danach in Ruhe abbauen –
    // sonst bleibt ein Monitor sichtbar, während ein anderer noch aufgeräumt wird
    for overlay in overlays where overlay.passive { overlay.hide() }
    for overlay in overlays where !overlay.passive { overlay.hide() }
    for overlay in overlays { overlay.close() }
}

/// Setzt eine Continuation genau einmal fort (Animationsende oder Zeitlimit – was zuerst kommt).
final class ResumeOnce: @unchecked Sendable {
    private var continuation: CheckedContinuation<Bool, Never>?
    private let lock = NSLock()
    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }
    func resume(_ value: Bool) {
        lock.lock(); let c = continuation; continuation = nil; lock.unlock()
        c?.resume(returning: value)
    }
}
