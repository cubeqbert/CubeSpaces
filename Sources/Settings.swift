// CubeSpaces – Settings.swift
// Einstellungsfenster mit Reitern: Würfel · Desktops · Monitore · Steuerung · Allgemein

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Einstellungsfenster

/// Ansicht mit Ursprung oben links – Inhalt einer Rollansicht beginnt dann oben.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()
    var window: NSWindow?
    var tabView: NSTabView?
    weak var menu: MenuController?

    // für Schieberegler: Schlüssel → (Wertanzeige, Text)
    var sliderLabels: [String: (NSTextField, (Double) -> String)] = [:]
    var invertedSliders: Set<String> = []
    // für Knöpfe: Tag → Aktion
    var actions: [Int: () -> Void] = [:]
    var nextTag = 1

    let contentWidth: CGFloat = 560

    func show(menu: MenuController?) {
        if let menu { self.menu = menu }
        if window == nil { build() }
        reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Nach Änderungen von außen (Desktops, Monitore) neu aufbauen, falls offen.
    func reloadIfVisible() {
        if window?.isVisible == true { reload() }
    }

    /// Zurück aus den Systemeinstellungen: nur neu aufbauen, wenn sich dort wirklich etwas geändert hat
    var shownSystemSwipes = true
    func windowDidBecomeKey(_ notification: Notification) {
        if AppFollower.systemSwipes != shownSystemSwipes { reload() }
    }

    func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: contentWidth + 60, height: 760),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = L("CubeSpaces – Einstellungen", "CubeSpaces – Settings")
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: contentWidth + 60, height: 420)
        w.delegate = self
        let tv = NSTabView(frame: w.contentView?.bounds ?? .zero)
        tv.autoresizingMask = [.width, .height]
        w.contentView?.addSubview(tv)
        w.center()
        window = w
        tabView = tv
    }

    func reload() {
        guard let tv = tabView else { return }
        shownSystemSwipes = AppFollower.systemSwipes
        let selected = tv.selectedTabViewItem.map { tv.indexOfTabViewItem($0) } ?? 0
        for item in tv.tabViewItems { tv.removeTabViewItem(item) }
        sliderLabels = [:]
        actions = [:]
        nextTag = 1
        addTab(L("Würfel", "Cube"), cubeTab())
        addTab("Desktops", desktopsTab())
        addTab(L("Monitore", "Displays"), monitorsTab())
        addTab(L("Steuerung", "Control"), controlTab())
        addTab(L("Allgemein", "General"), generalTab())
        if selected < tv.numberOfTabViewItems { tv.selectTabViewItem(at: selected) }
    }

    // MARK: Bausteine

    func addTab(_ title: String, _ rows: [NSView]) {
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 18, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false
        // Inhalt rollbar, damit das Fenster auch auf kleineren Bildschirmen passt
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = document
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        let item = NSTabViewItem(identifier: title)
        item.label = title
        item.view = scroll
        tabView?.addTabViewItem(item)
    }

    func header(_ text: String) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    func note(_ text: String) -> NSView {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = contentWidth - 20
        return label
    }

    func spacer(_ height: CGFloat = 4) -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: height).isActive = true
        return v
    }

    func row(_ views: [NSView]) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        return stack
    }

    func checkbox(_ title: String, key: String, enabled: Bool = true) -> NSView {
        let box = NSButton(checkboxWithTitle: title, target: self, action: #selector(checkboxChanged(_:)))
        box.identifier = NSUserInterfaceItemIdentifier(key)
        box.state = UserDefaults.standard.bool(forKey: key) ? .on : .off
        box.isEnabled = enabled
        return box
    }

    /// Schieberegler; invert: rechts = kleinerer gespeicherter Wert (z. B. Perspektive: rechts = stärker)
    func slider(key: String, min: Double, max: Double, step: Double, invert: Bool = false,
                text: @escaping (Double) -> String) -> NSView {
        let value = UserDefaults.standard.double(forKey: key)
        if invert { invertedSliders.insert(key) } else { invertedSliders.remove(key) }
        let label = NSTextField(labelWithString: text(value))
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 270).isActive = true
        let s = NSSlider(value: invert ? min + max - value : value, minValue: min, maxValue: max,
                         target: self, action: #selector(sliderChanged(_:)))
        s.isContinuous = true
        s.identifier = NSUserInterfaceItemIdentifier(key)
        s.tag = Int((step * 1000).rounded())
        s.translatesAutoresizingMaskIntoConstraints = false
        s.widthAnchor.constraint(equalToConstant: 240).isActive = true
        sliderLabels[key] = (label, text)
        return row([label, s])
    }

    /// Auswahlliste; options: (gespeicherter Wert, angezeigter Titel)
    func popup(_ title: String, key: String, options: [(String, String)], current: String) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let p = NSPopUpButton(frame: .zero, pullsDown: false)
        p.identifier = NSUserInterfaceItemIdentifier(key)
        for (value, text) in options {
            p.addItem(withTitle: text)
            p.lastItem?.representedObject = value
        }
        if let index = options.firstIndex(where: { $0.0 == current }) { p.selectItem(at: index) }
        p.target = self
        p.action = #selector(popupChanged(_:))
        return row([label, p])
    }

    func button(_ title: String, _ action: @escaping () -> Void) -> NSButton {
        let b = NSButton(title: title, target: self, action: #selector(runAction(_:)))
        b.bezelStyle = .rounded
        b.tag = nextTag
        actions[nextTag] = action
        nextTag += 1
        return b
    }

    // MARK: Reiter „Würfel“

    func cubeTab() -> [NSView] {
        let d = UserDefaults.standard
        let big = d.bool(forKey: "bigCube")
        return [
            header(L("Übergang", "Transition")),
            popup(L("Art des Übergangs:", "Transition style:"), key: "transition",
                  options: [("cube", L("Würfel", "Cube")), ("flip", L("Umklappen", "Flip")), ("slide", L("Schieben", "Slide")), ("fade", L("Überblenden", "Fade"))],
                  current: d.string(forKey: "transition") ?? "cube"),
            slider(key: "cubeDuration", min: 0.1, max: 4.0, step: 0.05) { String(format: L("Übergangs-Dauer: %.2f s", "Transition duration: %.2f s"), $0) },
            popup(L("Start:", "Start:"), key: "startMode",
                  options: [("calm", L("Ruhig – erst fotografieren, dann bewegen", "Calm – capture first, then move")),
                            ("fast", L("Schnell – sofort losfahren", "Fast – start moving right away"))],
                  current: d.string(forKey: "startMode") ?? "calm"),
            note(L("„Ruhig“ beginnt etwas später, läuft dafür gleichmäßiger.", "“Calm” starts slightly later but runs more evenly.")),
            spacer(),
            header(L("Herauszoomen", "Zoom out")),
            slider(key: "zoomAmount", min: 0, max: 2.5, step: 0.05) {
                $0 < 0.01 ? L("Herauszoomen: aus", "Zoom out: off") : String(format: L("Herauszoomen: %.0f %%", "Zoom out: %.0f %%"), $0 * 100)
            },
            slider(key: "zoomTime", min: 0.1, max: 3.0, step: 0.05) { String(format: L("Zoom-Dauer (raus und rein): %.2f s", "Zoom duration (out and in): %.2f s"), $0) },
            spacer(),
            header(L("3D-Effekt", "3D effect")),
            popup(L("Form:", "Shape:"), key: "cubeShape",
                  options: [("cube", L("Würfel (alter und neuer Desktop)", "Cube (old and new desktop)")),
                            ("neighbors", L("Würfel mit Nachbarn im Grid", "Cube with grid neighbors")),
                            ("prism", L("Prisma: alle Desktops im Ring (Compiz)", "Prism: all desktops in a ring (Compiz)"))],
                  current: d.string(forKey: "cubeShape") ?? "cube"),
            slider(key: "perspective", min: 0.6, max: 3.0, step: 0.1, invert: true) {
                String(format: L("Räumliche Tiefe: %.0f %%", "Depth: %.0f %%"), 180 / max(0.6, $0))
            },
            slider(key: "tilt", min: -30, max: 30, step: 1) {
                abs($0) < 0.5 ? L("Neigung beim Herauszoomen: aus", "Tilt when zoomed out: off")
                    : $0 > 0 ? String(format: L("Neigung: %.0f° – Blick von oben", "Tilt: %.0f° – view from above"), $0)
                             : String(format: L("Neigung: %.0f° – Blick von unten", "Tilt: %.0f° – view from below"), -$0)
            },
            popup(L("Deckel oben und unten:", "Top and bottom caps:"), key: "capStyle",
                  options: [("none", L("keine (offener Würfel)", "none (open cube)")),
                            ("glass", L("dunkles Glas", "dark glass")),
                            ("wallpaper", L("Schreibtischbild", "desktop picture"))],
                  current: d.string(forKey: "capStyle") ?? "none"),
            slider(key: "swing", min: 0, max: 1, step: 0.05) {
                $0 < 0.01 ? L("Schwung (ausholen, nachfedern): aus", "Swing (wind-up, overshoot): off")
                          : String(format: L("Schwung (ausholen, nachfedern): %.0f %%", "Swing (wind-up, overshoot): %.0f %%"), $0 * 100)
            },
            note(L("Nachbarn/Prisma zeigen die übrigen Desktops als Vorschaubild vom letzten Besuch (noch nicht besuchte bleiben dunkel) – gut sichtbar mit Transparenz oder Neigung. Neigung und Deckel brauchen „Herauszoomen“; rechts = Blick von oben, links = von unten.",
                   "Neighbors/prism show the other desktops as a snapshot from your last visit (unvisited ones stay dark) – best seen with transparency or tilt. Tilt and caps need “Zoom out”; right = view from above, left = from below.")),
            spacer(),
            header(L("Aussehen", "Appearance")),
            slider(key: "transparency", min: 0, max: 0.8, step: 0.05) {
                $0 < 0.01 ? L("Transparenz: aus", "Transparency: off") : String(format: L("Transparenz: %.0f %%", "Transparency: %.0f %%"), $0 * 100)
            },
            checkbox(L("Glaskanten anzeigen (bei Transparenz)", "Show glass edges (with transparency)"), key: "glassEdges"),
            slider(key: "innerVisibility", min: 0, max: 1, step: 0.05) {
                $0 < 0.01 ? L("Innenseiten durch das Glas: aus", "Inner walls through the glass: off")
                          : String(format: L("Innenseiten durch das Glas: %.0f %%", "Inner walls through the glass: %.0f %%"), $0 * 100)
            },
            checkbox(L("Spiegelung am Boden (bei Zoom, nicht beim Überblenden)", "Floor reflection (with zoom, not with fade)"), key: "reflection"),
            slider(key: "reflectionStrength", min: 0.05, max: 0.6, step: 0.05) { String(format: L("Stärke der Spiegelung: %.0f %%", "Reflection strength: %.0f %%"), $0 * 100) },
            spacer(),
            header(L("Mehrere Monitore", "Multiple displays")),
            checkbox(L("Ein Würfel über alle Monitore", "One cube across all displays"), key: "bigCube"),
            checkbox(L("Würfel auf Hauptmonitor zentrieren", "Center cube on main display"), key: "centerOnMain", enabled: big),
            spacer(),
            button(L("Standardwerte wiederherstellen", "Restore defaults")) { [weak self] in
                self?.menu?.resetSettings(NSMenuItem())
                self?.reload()
            },
        ]
    }

    // MARK: Reiter „Desktops“

    func desktopsTab() -> [NSView] {
        let d = UserDefaults.standard
        let mainCount = NSScreen.screens.first.flatMap { spacesFor(screen: $0)?.spaces.count } ?? 0
        let cols = max(1, d.integer(forKey: "gridColumns"))
        let rows = mainCount > 0 ? Int((Double(mainCount) / Double(cols)).rounded(.up)) : 0
        var views: [NSView] = [
            header(L("Anzahl", "Count")),
            note(L("Aktuell \(mainCount) Desktops – als Grid mit \(cols) Spalte\(cols == 1 ? "" : "n") und \(rows) Reihe\(rows == 1 ? "" : "n").",
                   "Currently \(mainCount) desktops – as a grid with \(cols) column\(cols == 1 ? "" : "s") and \(rows) row\(rows == 1 ? "" : "s").")),
            row([
                button("+ Desktop") { [weak self] in self?.menu?.runChange(1); self?.reloadSoon() },
                button("− Desktop") { [weak self] in self?.menu?.confirmRemove(1); self?.reloadSoon() },
                button(L("+ Reihe", "+ Row")) { [weak self] in self?.menu?.runChange(cols); self?.reloadSoon() },
                button(L("− Reihe", "− Row")) { [weak self] in self?.menu?.confirmRemove(cols); self?.reloadSoon() },
            ]),
            row([button(L("Anzahl festlegen …", "Set count …")) { [weak self] in
                self?.menu?.askDesktopCount(NSMenuItem()); self?.reloadSoon()
            }]),
        ]
        let expected = d.integer(forKey: "expectedDesktopCount")
        if expected > 0 && mainCount > expected && !NSScreen.screensHaveSeparateSpaces {
            views.append(row([button(L("Überzählige Desktops entfernen (\(mainCount) → \(expected))", "Remove extra desktops (\(mainCount) → \(expected))")) { [weak self] in
                self?.menu?.confirmSetCount(expected); self?.reloadSoon()
            }]))
        }
        views += [
            spacer(),
            header("Grid"),
            popup(L("Spalten:", "Columns:"), key: "gridColumns",
                  options: (1...6).map { (String($0), $0 == 1 ? L("1 Spalte (alles untereinander)", "1 column (all stacked)") : L("\($0) Spalten", "\($0) columns")) },
                  current: String(cols)),
            spacer(),
            header(L("Namen", "Names")),
            row([button(L("Desktop-Namen bearbeiten …", "Edit desktop names …")) { [weak self] in self?.menu?.editNames(NSMenuItem()) }]),
        ]
        if NSScreen.screensHaveSeparateSpaces && includedScreens().count > 1 {
            let counts = includedScreens().map { spacesFor(screen: $0)?.spaces.count ?? 0 }
            views += [
                spacer(),
                header(L("Getrennte Spaces: gleiche Anzahl auf allen Monitoren", "Separate Spaces: same count on all displays")),
                note(L("Jetzt: ", "Now: ") + zip(includedScreens(), counts).map { "\($0.localizedName): \($1)" }.joined(separator: " · ")),
                checkbox(L("Desktop-Anzahl automatisch angleichen", "Equalize desktop count automatically"), key: "autoEqualize"),
                row([button(L("Jetzt angleichen", "Equalize now")) { [weak self] in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        Task { @MainActor in await Controller.shared.equalizeDesktops(); self?.reload() }
                    }
                }]),
            ]
        } else {
            views += [spacer(), checkbox(L("Desktop-Anzahl automatisch angleichen (nur bei getrennten Spaces)", "Equalize desktop count automatically (separate Spaces only)"), key: "autoEqualize")]
        }
        return views
    }

    // MARK: Reiter „Monitore“

    func monitorsTab() -> [NSView] {
        var views: [NSView] = [header(L("Im Würfel einbeziehen", "Include in the cube"))]
        for (i, screen) in NSScreen.screens.enumerated() {
            var title = "\(screen.localizedName)  –  \(Int(screen.frame.width)) × \(Int(screen.frame.height))"
            if i == 0 { title += L("  (Hauptmonitor)", "  (main display)") }
            if isVirtualLike(screen) { title += L("  (iPad/virtuell)", "  (iPad/virtual)") }
            let box = NSButton(checkboxWithTitle: title, target: self, action: #selector(checkboxChanged(_:)))
            box.identifier = NSUserInterfaceItemIdentifier("monitor:" + displayKey(screen))
            box.state = isIncluded(screen) ? .on : .off
            views.append(box)
        }
        views.append(note(L("iPad, Sidecar & Co. sind anfangs ausgenommen. Bei gemeinsamen Spaces wechselt macOS ausgenommene Monitore trotzdem mit – nur ohne Würfel.",
                             "iPad, Sidecar & co. are excluded at first. With shared Spaces, macOS still switches excluded displays – just without the cube.")))
        let group = bigCubeGroup(includedScreens())
        if group.count > 1 {
            var text = L("Großer Würfel: ", "Big cube: ") + group.map { $0.localizedName }.joined(separator: " + ")
            if includedScreens().count > group.count { text += L(" · übrige Monitore drehen einzeln", " · other displays rotate on their own") }
            views.append(note(text))
        }

        let active = NSScreen.screensHaveSeparateSpaces
        let saved = separateSpacesSetting()
        views += [
            spacer(8),
            header(L("Monitore verwenden verschiedene Spaces", "Displays have separate Spaces")),
            note(active != saved
                 ? L("Jetzt \(active ? "AN" : "AUS") – nach dem nächsten Abmelden \(saved ? "AN" : "AUS").",
                     "Now \(active ? "ON" : "OFF") – after the next logout \(saved ? "ON" : "OFF").")
                 : (active ? L("AN: jeder Monitor hat eigene Desktops.", "ON: every display has its own desktops.") :
                             L("AUS: alle Monitore teilen sich einen Satz Desktops, Fenster können über mehrere Monitore reichen.",
                               "OFF: all displays share one set of desktops, windows can span several displays."))),
            row([button(saved ? L("Ausschalten …", "Turn off …") : L("Einschalten …", "Turn on …")) { MenuController.askToggleSeparateSpaces() }]),
        ]
        return views
    }

    // MARK: Reiter „Steuerung“

    func controlTab() -> [NSView] {
        let d = UserDefaults.standard
        var views: [NSView] = [
            header(L("Beim Wechseln", "When switching")),
            checkbox(L("Einblendung nach dem Wechsel (Name + Position)", "Show indicator after switching (name + position)"), key: "showHUD"),
            checkbox(L("Rundlauf (vom Rand eines Grids zum anderen Ende)", "Wrap around (from one edge of the grid to the other)"), key: "wrapAround"),
            checkbox(L("Sicherer Wechsel per Tastenkürzel (statt Wischgeste)", "Safe switching via keyboard shortcut (instead of swipe gesture)"), key: "safeSwitch"),
            note(L("Einschalten, falls nach dem Wechsel Hintergrund oder Menüleiste schwarz bzw. verschwunden sind. Etwas langsamer, nutzt Ctrl+Pfeil von macOS (muss in den Tastatur-Einstellungen aktiv sein). Bei nur einem Monitor ohne „verschiedene Spaces“ immer aktiv.",
                    "Turn on if the wallpaper turns black or the menu bar disappears after switching. Slightly slower; uses macOS Ctrl+Arrow (must be enabled in Keyboard settings). Always active with a single display without “separate Spaces”.")),
            spacer(),
            header(L("Klick ins Dock und Cmd+Tab", "Dock clicks and Cmd+Tab")),
            checkbox(L("Mit dem Würfel zum Desktop des Programms drehen", "Rotate the cube to the app’s desktop"), key: "followApps"),
            note(AppFollower.systemSwipes
                 ? L("Noch wischt macOS selbst. In den Systemeinstellungen unter „Mission Control“ bitte „Beim Wechsel zu einem Programm einen Space auswählen, der geöffnete Fenster des Programms enthält“ AUSschalten.",
                     "macOS still swipes by itself. In System Settings under “Mission Control”, turn OFF “When switching to an application, switch to a Space with open windows for the application”.")
                 : L("Bereit: Das Wischen von macOS ist ausgeschaltet.", "Ready: the macOS swipe is turned off.")),
            row([button(L("Systemeinstellungen öffnen …", "Open System Settings …")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") { NSWorkspace.shared.open(url) }
            }]),
            spacer(),
            header(L("Trackpad", "Trackpad")),
            checkbox(L("Wischen mit 3/4 Fingern zeigt den Würfel (links/rechts im Grid)", "Swiping with 3/4 fingers shows the cube (left/right in the grid)"), key: "trackpadCube"),
            checkbox(L("Auch hoch/runter wischen wechselt die Reihe", "Swiping up/down changes the row too"), key: "trackpadVertical"),
            note(L("Ersetzt die Wisch-Animation von macOS. Mit „hoch/runter“ öffnen die Gesten nicht mehr Mission Control bzw. App-Exposé (Mission Control geht weiter per Taste F3 oder Ctrl+↑).",
                    "Replaces the macOS swipe animation. With “up/down”, the gestures no longer open Mission Control or App Exposé (Mission Control still works via F3 or Ctrl+↑).")),
            spacer(),
            header(L("Bildschirmrand", "Screen edge")),
            checkbox(L("Wechseln, wenn die Maus am linken/rechten Rand verweilt", "Switch when the pointer rests at the left/right edge"), key: "edgeSwitch"),
            slider(key: "edgeDelay", min: 0.2, max: 2.0, step: 0.1) { String(format: L("Verweildauer am Rand: %.1f s", "Edge delay: %.1f s"), $0) },
            spacer(),
            header(L("Aktive Ecken", "Hot corners")),
        ]
        let options = cornerActions.map { ($0.key, $0.title) }
        for (corner, title) in [("tl", L("Oben links:", "Top left:")), ("tr", L("Oben rechts:", "Top right:")), ("bl", L("Unten links:", "Bottom left:")), ("br", L("Unten rechts:", "Bottom right:"))] {
            views.append(popup(title, key: "corner." + corner, options: options,
                               current: d.string(forKey: "corner." + corner) ?? "none"))
        }
        views += [
            slider(key: "cornerDelay", min: 0.1, max: 1.5, step: 0.05) { String(format: L("Verweildauer in der Ecke: %.2f s", "Corner delay: %.2f s"), $0) },
            note(L("Hat macOS für dieselbe Ecke eine eigene Aktion (Systemeinstellungen → Schreibtisch & Dock → „Aktive Ecken …“), lösen beide aus – dort dann „–“ wählen.",
                    "If macOS has its own action for the same corner (System Settings → Desktop & Dock → “Hot Corners…”), both fire – choose “–” there.")),
        ]
        return views
    }

    // MARK: Reiter „Allgemein“

    func generalTab() -> [NSView] {
        let login = NSButton(checkboxWithTitle: L("Bei Anmeldung starten", "Launch at login"), target: self, action: #selector(checkboxChanged(_:)))
        login.identifier = NSUserInterfaceItemIdentifier("login")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return [
            header(L("Start", "Startup")),
            login,
            spacer(),
            header(L("Tastenkürzel", "Keyboard shortcuts")),
            note(L("""
            Ctrl + Option + Cmd + ← / →     Desktop links / rechts
            Ctrl + Option + Cmd + ↑ / ↓     Reihe hoch / runter
            Ctrl + Option + 1 … 9           direkt zu Desktop 1–9
            Ctrl + Option + 1 0 … 1 6       Desktop 10–16 (zwei Ziffern nacheinander)
            Ctrl + Option + Tab             zurück zum letzten Desktop
            Ctrl + Option + 0               große Übersicht
            Ctrl + Option + Shift + …       aktives Fenster mitnehmen
            """, """
            Ctrl + Option + Cmd + ← / →     desktop left / right
            Ctrl + Option + Cmd + ↑ / ↓     row up / down
            Ctrl + Option + 1 … 9           go to desktop 1–9
            Ctrl + Option + 1 0 … 1 6       desktop 10–16 (two digits in a row)
            Ctrl + Option + Tab             back to the last desktop
            Ctrl + Option + 0               overview
            Ctrl + Option + Shift + …       take the active window along
            """)),
            spacer(),
            header(L("Hilfe & Fehlersuche", "Help & troubleshooting")),
            row([
                button(L("Hilfe & Einrichtung …", "Help & Setup …")) { HelpWindow.shared.show() },
                button(L("Protokoll öffnen", "Open log")) {
                    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/CubeSpaces.log")
                    NSWorkspace.shared.open(url)
                },
                button(L("Geste testen", "Test gesture")) { [weak self] in self?.menu?.testGesture(NSMenuItem()) },
            ]),
            spacer(),
            header(L("Version", "Version")),
            note("CubeSpaces \(version)"),
        ]
    }

    // MARK: Aktionen

    func reloadSoon() {
        // nach Mission-Control-Aktionen etwas warten, bis macOS die neue Anzahl meldet
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            Task { @MainActor in SettingsWindow.shared.reloadIfVisible() }
        }
    }

    @objc func runAction(_ sender: NSButton) {
        actions[sender.tag]?()
    }

    @objc func checkboxChanged(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        let on = sender.state == .on
        if key == "login" {
            menu?.toggleLogin(NSMenuItem())
            reload()
            return
        }
        if key.hasPrefix("monitor:") {
            let displayID = String(key.dropFirst("monitor:".count))
            if let screen = NSScreen.screens.first(where: { displayKey($0) == displayID }) {
                setIncluded(screen, on)
                Controller.shared.clearThumbnails()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    Task { @MainActor in _ = await Controller.shared.autoEqualizeIfNeeded(reason: "Monitor einbezogen") }
                }
            }
            reload()
            return
        }
        UserDefaults.standard.set(on, forKey: key)
        log("Einstellung \(key): \(on)")
        if key == "bigCube" { reload() }
        if key == "trackpadCube" { TrackpadSwipe.shared.update() }   // „zentrieren“ hängt davon ab
    }

    @objc func sliderChanged(_ sender: NSSlider) {
        guard let key = sender.identifier?.rawValue else { return }
        let step = Double(sender.tag) / 1000
        var value = step > 0 ? (sender.doubleValue / step).rounded() * step : sender.doubleValue
        if invertedSliders.contains(key) { value = sender.minValue + sender.maxValue - value }
        UserDefaults.standard.set(value, forKey: key)
        if let entry = sliderLabels[key] { entry.0.stringValue = entry.1(value) }
    }

    @objc func popupChanged(_ sender: NSPopUpButton) {
        guard let key = sender.identifier?.rawValue,
              let value = sender.selectedItem?.representedObject as? String else { return }
        if key == "gridColumns", let n = Int(value) {
            UserDefaults.standard.set(n, forKey: key)
            reload()
        } else {
            UserDefaults.standard.set(value, forKey: key)
        }
        log("Einstellung \(key): \(value)")
    }
}
