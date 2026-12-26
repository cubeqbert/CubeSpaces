// CubeSpaces – Menu.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Menüleiste

@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    let statusItem: NSStatusItem
    let menu = NSMenu()

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        menu.delegate = self
        statusItem.menu = menu
        updateTitle()
    }

    func mainInfo() -> DisplaySpaces? {
        guard let screen = NSScreen.screens.first else { return nil }
        return spacesFor(screen: screen)
    }

    weak var currentGrid: GridView?

    /// Menü schließen und mit neuem Aufbau gleich wieder öffnen.
    func reopenMenu() {
        menu.cancelTracking()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            Task { @MainActor in self?.statusItem.button?.performClick(nil) }
        }
    }

    func updateTitle() {
        if let index = mainInfo()?.currentIndex {
            statusItem.button?.title = "⧉ \(index + 1)"
        } else {
            statusItem.button?.title = "⧉"
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let info = readDisplaySpaces()
        let maxCount = info.map { $0.spaces.count }.max() ?? 0
        let current = mainInfo()?.currentIndex
        let uuid = NSScreen.screens.first?.displayUUID ?? ""
        let cols = max(1, gridColumns(uuid: uuid, spaceCount: maxCount))

        // Grafische Übersicht der Desktops
        let includedForGrid = bigCubeGroup(includedScreens())
        let union = includedForGrid.reduce(CGRect.null) { $0.union($1.frame) }
        let mainFrame = NSScreen.screens.first?.frame ?? union
        let shared = !NSScreen.screensHaveSeparateSpaces && UserDefaults.standard.bool(forKey: "bigCube")
            && includedForGrid.count > 1
        let aspectRect = shared ? union : mainFrame
        let grid = GridView(count: maxCount, cols: cols, current: current,
                            aspect: aspectRect.width / max(1, aspectRect.height),
                            thumbs: Controller.shared.thumbnails)
        grid.onPick = { [weak self] index in
            self?.menu.cancelTracking()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                Task { @MainActor in Controller.shared.handle(.index(index)) }
            }
        }
        grid.onColumns = { [weak self] delta in
            let newCols = max(1, min(9, cols + delta))
            UserDefaults.standard.set(newCols, forKey: "gridColumns")
            log("Grid-Spalten: \(newCols)")
            self?.reopenMenu()
        }
        grid.onDesktops = { [weak self] delta in
            self?.menu.cancelTracking()
            self?.runChange(delta)
        }
        let overviewItem = NSMenuItem()
        overviewItem.view = grid
        menu.addItem(overviewItem)
        currentGrid = grid
        // aktuellen Desktop frisch fotografieren und Kachel aktualisieren
        Task { @MainActor [weak grid] in
            if await Controller.shared.refreshCurrentThumbnail(), let grid = grid {
                grid.thumbs = Controller.shared.thumbnails
                grid.needsDisplay = true
            }
        }
        menu.addItem(.separator())

        // Warnung, wenn macOS nach dem Umstellen zu viele Desktops angehängt hat
        let expected = UserDefaults.standard.integer(forKey: "expectedDesktopCount")
        let mainCount = mainInfo()?.spaces.count ?? 0
        if expected > 0 && mainCount > expected && !NSScreen.screensHaveSeparateSpaces {
            let fix = NSMenuItem(title: L("⚠︎ \(mainCount) statt \(expected) Desktops – Überzählige entfernen …", "⚠︎ \(mainCount) instead of \(expected) desktops – remove extra ones …"),
                                 action: #selector(resetToExpected(_:)), keyEquivalent: "")
            fix.target = self
            fix.tag = expected
            menu.addItem(fix)
        }
        if let warning = Controller.shared.desktopCountMismatch() {
            let fix = NSMenuItem(title: L("⚠︎ Desktops ungleich (\(warning)) – angleichen", "⚠︎ Unequal desktops (\(warning)) – equalize"), action: #selector(equalizeDesktops(_:)), keyEquivalent: "")
            fix.target = self
            menu.addItem(fix)
        }

        let overviewEntry = NSMenuItem(title: L("Große Übersicht   (Ctrl+Opt+0)", "Overview   (Ctrl+Opt+0)"), action: #selector(openOverview(_:)), keyEquivalent: "")
        overviewEntry.target = self
        menu.addItem(overviewEntry)
        let settingsEntry = NSMenuItem(title: L("Einstellungen …", "Settings …"), action: #selector(openSettings(_:)), keyEquivalent: ",")
        settingsEntry.target = self
        menu.addItem(settingsEntry)
        if !desktopShortcutsEnabled() {
            let tip = NSMenuItem(title: L("Tipp: schneller Fenster mitnehmen …", "Tip: move windows faster …"), action: #selector(openHelp(_:)), keyEquivalent: "")
            tip.target = self
            menu.addItem(tip)
        }
        let help = NSMenuItem(title: L("Hilfe & Einrichtung …", "Help & Setup …"), action: #selector(openHelp(_:)), keyEquivalent: "")
        help.target = self
        menu.addItem(help)
        menu.addItem(.separator())
        // Versionsnummer (grau, nicht anklickbar), damit man immer sieht, welcher Stand installiert ist
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let versionItem = NSMenuItem(title: "CubeSpaces \(version)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        menu.addItem(NSMenuItem(title: L("Beenden", "Quit CubeSpaces"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc func openSettings(_ sender: NSMenuItem) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            Task { @MainActor in SettingsWindow.shared.show(menu: self) }
        }
    }

    @objc func resetToExpected(_ sender: NSMenuItem) {
        confirmSetCount(sender.tag)
    }

    @objc func askDesktopCount(_ sender: NSMenuItem) {
        let current = NSScreen.screens.first.flatMap { spacesFor(screen: $0)?.spaces.count } ?? 1
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Anzahl der Desktops festlegen", "Set number of desktops")
        alert.informativeText = L("Jetzt: \(current). Beim Verkleinern werden die letzten Desktops entfernt – Fenster darauf wandern auf einen anderen Desktop.", "Currently: \(current). When reducing, the last desktops are removed – their windows move to another desktop.")
        let field = NSTextField(string: String(current))
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Übernehmen", "Apply"))
        alert.addButton(withTitle: L("Abbrechen", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, let n = Int(field.stringValue.trimmingCharacters(in: .whitespaces)),
              n >= 1, n <= 16, n != current else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Task { @MainActor in await Controller.shared.setDesktopCount(n) }
        }
    }

    func confirmSetCount(_ n: Int) {
        let current = NSScreen.screens.first.flatMap { spacesFor(screen: $0)?.spaces.count } ?? 1
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Auf \(n) Desktops zurücksetzen?", "Reduce to \(n) desktops?")
        alert.informativeText = L("Die letzten \(current - n) Desktops werden entfernt. Fenster darauf wandern auf einen anderen Desktop.", "The last \(current - n) desktops will be removed. Their windows move to another desktop.")
        alert.addButton(withTitle: L("Zurücksetzen", "Reduce"))
        alert.addButton(withTitle: L("Abbrechen", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Task { @MainActor in await Controller.shared.setDesktopCount(n) }
        }
    }

    static func askToggleSeparateSpaces() {
        let saved = separateSpacesSetting()
        let newValue = !saved
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = newValue ? L("Getrennte Spaces einschalten?", "Turn on separate Spaces?") : L("Getrennte Spaces ausschalten?", "Turn off separate Spaces?")
        alert.informativeText = newValue
            ? L("Jeder Monitor bekommt eigene Desktops. Fenster können dann nicht mehr über mehrere Monitore reichen. "
              + "Damit alle Monitore gemeinsam wechseln, danach „Desktop-Anzahl angleichen“ wählen.\n\n"
              + "macOS übernimmt die Änderung erst nach dem Ab- und Wiederanmelden. Sichere vorher offene Arbeit.",
                "Each display gets its own desktops. Windows can then no longer span several displays. "
              + "To make all displays switch together, choose “Equalize desktop count” afterwards.\n\n"
              + "macOS applies the change only after logging out and back in. Save your open work first.")
            : L("Alle Monitore teilen sich dann einen Satz Desktops und wechseln immer gemeinsam. Fenster können über mehrere Monitore reichen. "
              + "Ausgenommene Monitore (z. B. iPad) wechseln dann ebenfalls mit – nur ohne Würfel.\n\n"
              + "Vorher reduziert CubeSpaces die Zusatzmonitore auf je einen Desktop (sonst hängt macOS deren Desktops an). "
              + "Fenster darauf wandern auf den verbleibenden Desktop des jeweiligen Monitors.\n\n"
              + "Achtung: Auf manchen Macs (beobachtet auf einem Mac mini M4) bringt der schnelle Wechsel das Dock mit dieser Einstellung durcheinander – "
              + "schwarzer Hintergrund, Menüleiste weg. CubeSpaces erkennt das und wechselt dann per Tastenkürzel. Besser ist es dann, diese Option wieder einzuschalten.\n\n"
              + "macOS übernimmt die Änderung erst nach dem Ab- und Wiederanmelden. Sichere vorher offene Arbeit.",
                "All displays then share one set of desktops and always switch together. Windows can span several displays. "
              + "Excluded displays (e.g. an iPad) switch along as well – just without the cube.\n\n"
              + "First CubeSpaces reduces the secondary displays to one desktop each (otherwise macOS appends their desktops). "
              + "Windows there move to the remaining desktop of that display.\n\n"
              + "Caution: On some Macs (seen on a Mac mini M4) fast switching confuses the Dock with this setting – "
              + "black wallpaper, missing menu bar. CubeSpaces detects this and then switches via keyboard shortcut. Better turn this option back on in that case.\n\n"
              + "macOS applies the change only after logging out and back in. Save your open work first.")
        alert.addButton(withTitle: L("Umstellen und abmelden", "Switch and log out"))
        alert.addButton(withTitle: L("Nur umstellen (später abmelden)", "Switch only (log out later)"))
        alert.addButton(withTitle: L("Abbrechen", "Cancel"))
        let answer = alert.runModal()
        guard answer != .alertThirdButtonReturn else { return }
        Task { @MainActor in
            if !newValue {
                // gemeinsame Spaces: erst die Zusatzmonitore auf einen Desktop bringen, Anzahl merken
                if let main = NSScreen.screens.first, let count = spacesFor(screen: main)?.spaces.count {
                    UserDefaults.standard.set(count, forKey: "expectedDesktopCount")
                }
                await Controller.shared.reduceSecondaryDesktops()
            } else {
                UserDefaults.standard.removeObject(forKey: "expectedDesktopCount")
            }
            guard setSeparateSpacesSetting(newValue) else {
                HUD.shared.showMessage(L("Umstellen fehlgeschlagen – bitte in den Systemeinstellungen ändern", "Switching failed – please change it in System Settings"))
                return
            }
            if answer == .alertFirstButtonReturn {
                requestLogout()
            } else {
                HUD.shared.showMessage(L("Gespeichert – gilt nach dem nächsten Abmelden", "Saved – takes effect after the next logout"))
            }
        }
    }

    @objc func equalizeDesktops(_ sender: NSMenuItem) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Task { @MainActor in await Controller.shared.equalizeDesktops() }
        }
    }

    @objc func openOverview(_ sender: NSMenuItem) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            Task { @MainActor in Overview.shared.open() }
        }
    }

    @objc func openHelp(_ sender: NSMenuItem) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            Task { @MainActor in HelpWindow.shared.show() }
        }
    }

    @objc func editNames(_ sender: NSMenuItem) {
        let count = readDisplaySpaces().map { $0.spaces.count }.max() ?? 0
        guard count > 0 else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Desktop-Namen", "Desktop names")
        alert.informativeText = L("Leer lassen = nur die Nummer anzeigen.", "Leave empty to show just the number.")
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        var fields: [NSTextField] = []
        for i in 0..<count {
            let label = NSTextField(labelWithString: "Desktop \(i + 1):")
            label.frame.size.width = 80
            let field = NSTextField(string: desktopName(i) ?? "")
            field.placeholderString = L("z. B. Mail, Arbeit, Musik", "e.g. Mail, Work, Music")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: 220).isActive = true
            let row = NSStackView(views: [label, field])
            row.orientation = .horizontal
            row.spacing = 8
            stack.addArrangedSubview(row)
            fields.append(field)
        }
        stack.frame = NSRect(x: 0, y: 0, width: 320, height: CGFloat(count) * 28)
        alert.accessoryView = stack
        alert.addButton(withTitle: L("Speichern", "Save"))
        alert.addButton(withTitle: L("Abbrechen", "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            var names: [String: String] = [:]
            for (i, field) in fields.enumerated() {
                let name = field.stringValue.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { names[String(i + 1)] = name }
            }
            UserDefaults.standard.set(names, forKey: "desktopNames")
            log("Desktop-Namen gespeichert: \(names.count)")
        }
    }

    @objc func resetSettings(_ sender: NSMenuItem) {
        for key in ["startMode", "cubeDuration", "zoomAmount", "zoomTime", "transparency", "glassEdges", "bigCube", "centerOnMain",
                    "transition", "reflection", "reflectionStrength", "perspective", "tilt", "swing", "capStyle", "cubeShape", "innerVisibility"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        log("Würfel-Einstellungen auf Standard zurückgesetzt")
    }

    func runChange(_ count: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Task { @MainActor in await Controller.shared.changeDesktops(by: count) }
        }
    }

    func confirmRemove(_ count: Int) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = count == 1 ? L("Letzten Desktop auf jedem Monitor entfernen?", "Remove the last desktop on every display?") : L("Letzte \(count) Desktops auf jedem Monitor entfernen?", "Remove the last \(count) desktops on every display?")
        alert.informativeText = L("Fenster auf diesen Desktops wandern auf einen anderen Desktop.", "Windows on these desktops move to another desktop.")
        alert.addButton(withTitle: L("Entfernen", "Remove"))
        alert.addButton(withTitle: L("Abbrechen", "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { runChange(-count) }
    }

    @objc func toggleLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
                log("Start bei Anmeldung: aus")
            } else {
                try SMAppService.mainApp.register()
                log("Start bei Anmeldung: an")
            }
        } catch {
            log("Start bei Anmeldung fehlgeschlagen: \(error)")
        }
    }

    @objc func testGesture(_ sender: NSMenuItem) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Task { @MainActor in await Controller.shared.gestureSelfTest() }
        }
    }
}
