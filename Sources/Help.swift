// CubeSpaces – Help.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Hilfe & Einrichtung

func symbolicHotkeyEnabled(_ id: Int) -> Bool {
    guard let hotkeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
          let entry = hotkeys[String(id)] as? [String: Any] else { return true } // nicht eingetragen = Standard (an)
    return (entry["enabled"] as? NSNumber)?.boolValue ?? true
}

func desktopCountsLine() -> String {
    let screens = includedScreens()
    guard NSScreen.screensHaveSeparateSpaces, screens.count > 1 else { return "" }
    let counts = screens.map { spacesFor(screen: $0)?.spaces.count ?? 0 }
    let detail = zip(screens, counts).map { "\($0.localizedName): \($1)" }.joined(separator: ", ")
    return Set(counts).count > 1
        ? L("⚠️  Ungleiche Desktop-Anzahl (\(detail)) – Menü ⧉ → „angleichen“ oder Einstellungen → Desktops", "⚠️  Unequal desktop count (\(detail)) – menu ⧉ → “equalize” or Settings → Desktops")
        : L("✅  Gleiche Desktop-Anzahl auf allen einbezogenen Monitoren", "✅  Same desktop count on all included displays")
}

@MainActor
final class HelpWindow: NSObject {
    static let shared = HelpWindow()
    var window: NSWindow?
    var textView: NSTextView?

    func show() {
        if window == nil { build() }
        textView?.textStorage?.setAttributedString(helpText())
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        UserDefaults.standard.set(true, forKey: "helpShown")
    }

    func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 760),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = L("CubeSpaces – Hilfe & Einrichtung", "CubeSpaces – Help & Setup")
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 520, height: 420)

        let content = NSView(frame: w.contentRect(forFrameRect: w.frame))
        let buttonBar = NSStackView()
        buttonBar.orientation = .horizontal
        buttonBar.spacing = 8
        buttonBar.translatesAutoresizingMaskIntoConstraints = false
        let buttons: [(String, Selector)] = [
            (L("Bedienungshilfen", "Accessibility"), #selector(openAccessibility)),
            (L("Bildschirmaufnahme", "Screen Recording"), #selector(openScreenRecording)),
            (L("Tastatur-Kurzbefehle", "Keyboard Shortcuts"), #selector(openKeyboard)),
            (L("Schreibtisch & Dock", "Desktop & Dock"), #selector(openDesktop)),
            (L("Aktualisieren", "Refresh"), #selector(refresh)),
        ]
        for (title, action) in buttons {
            let b = NSButton(title: title, target: self, action: action)
            b.bezelStyle = .rounded
            b.controlSize = .small
            buttonBar.addArrangedSubview(b)
        }

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let tv = NSTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.textContainerInset = NSSize(width: 18, height: 16)
        tv.autoresizingMask = [.width]
        tv.isVerticallyResizable = true
        tv.textContainer?.widthTracksTextView = true
        scroll.documentView = tv

        content.addSubview(scroll)
        content.addSubview(buttonBar)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: buttonBar.topAnchor, constant: -10),
            buttonBar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            buttonBar.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -14),
            buttonBar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
        ])
        w.contentView = content
        window = w
        textView = tv
    }

    func openSettings(_ url: String) {
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }
    @objc func openAccessibility() { openSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") }
    @objc func openScreenRecording() { openSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") }
    @objc func openKeyboard() { openSettings("x-apple.systempreferences:com.apple.Keyboard-Settings.extension") }
    @objc func openDesktop() { openSettings("x-apple.systempreferences:com.apple.Desktop-Settings.extension") }
    @objc func refresh() { textView?.textStorage?.setAttributedString(helpText()) }

    func helpText() -> NSAttributedString {
        let ok = "✅", warn = "⚠️"
        let ax = AXIsProcessTrusted()
        let capture = CGPreflightScreenCaptureAccess()
        let jumps = desktopShortcutsEnabled()
        let arrows = symbolicHotkeyEnabled(79) && symbolicHotkeyEnabled(81)
        let separate = NSScreen.screensHaveSeparateSpaces
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let mru = (dock?.object(forKey: "mru-spaces") as? NSNumber)?.boolValue ?? true
        let savedSeparate = separateSpacesSetting()
        let pendingLine = savedSeparate != separate
            ? L("\n⏳  Umstellung auf " + (savedSeparate ? "AN" : "AUS") + " gespeichert – wird nach dem Ab- und Wiederanmelden wirksam",
                "\n⏳  Change to " + (savedSeparate ? "ON" : "OFF") + " saved – takes effect after logging out and back in")
            : ""
        let countsLine = desktopCountsLine()

        let text = uiIsGerman ? """
        # CubeSpaces – Hilfe & Einrichtung

        ## Status auf diesem Mac
        \(ax ? ok : warn)  Bedienungshilfen \(ax ? "erlaubt" : "NICHT erlaubt – siehe Schritt 1")
        \(capture ? ok : warn)  Bildschirmaufnahme \(capture ? "erlaubt" : "NICHT erlaubt – siehe Schritt 1")
        \(arrows ? ok : warn)  Kürzel „Einen Space nach links/rechts“ \(arrows ? "eingeschaltet" : "AUS – siehe Schritt 2")
        \(jumps ? ok : warn)  Kürzel „Zu Schreibtisch N wechseln“ \(jumps ? "eingeschaltet" : "aus – Fenster-Mitnehmen ist dadurch langsamer (Schritt 2)")
        \(mru ? warn : ok)  „Spaces automatisch anhand der letzten Verwendung anordnen“ \(mru ? "ist AN – bitte ausschalten (Schritt 3)" : "ist aus")
        ℹ️  „Monitore verwenden verschiedene Spaces“ ist \(separate ? "AN (jeder Monitor hat eigene Desktops)" : "AUS (ein gemeinsamer Satz Desktops, Fenster über mehrere Monitore möglich)")\(pendingLine)
        \(countsLine)

        ## Schritt 1 – Rechte erlauben
        • Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen → CubeSpaces einschalten.
        • Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- & Systemaudioaufnahme → CubeSpaces einschalten.
        • Danach CubeSpaces einmal beenden (⧉ → Beenden) und neu öffnen.
        • Die Knöpfe unten öffnen die passenden Seiten direkt.

        ## Schritt 2 – Tastaturkurzbefehle für Mission Control
        • Systemeinstellungen → Tastatur → Knopf „Tastaturkurzbefehle …“.
        • Links „Mission Control“ wählen und rechts den Eintrag „Mission Control“ mit dem Pfeil aufklappen.
        • „Einen Space nach links bewegen“ und „Einen Space nach rechts bewegen“ (Ctrl+← / Ctrl+→) müssen eingeschaltet sein – CubeSpaces nutzt sie als Ausweichweg.
        • „Zu Schreibtisch 1 wechseln“ bis „Zu Schreibtisch N wechseln“ ankreuzen (Ctrl+1 …). Damit springt CubeSpaces beim Fenster-Mitnehmen in einem Schritt zum Ziel.
        • macOS zeigt nur so viele „Zu Schreibtisch …“-Einträge, wie Desktops existieren – also zuerst alle Desktops anlegen.

        ## Schritt 3 – Mission Control einstellen
        • Systemeinstellungen → Schreibtisch & Dock → ganz unten „Mission Control“.
        • „Spaces automatisch anhand der letzten Verwendung anordnen“ AUSschalten – sonst ändert macOS die Reihenfolge der Desktops und dein Grid gerät durcheinander.
        • „Monitore verwenden verschiedene Spaces“:
            aus = ein gemeinsamer Satz Desktops für alle Monitore, Fenster können über mehrere Monitore reichen (empfohlen für den großen Würfel).
            an = jeder Monitor hat eigene Desktops.
          Nach dem Umschalten einmal ab- und wieder anmelden.
        • Bequemer: ⧉ → Einstellungen … → Monitore → „Einschalten …/Ausschalten …“ – stellt um und bietet direkt das Abmelden an.
          Beim ersten Mal fragt macOS, ob CubeSpaces den Anmeldebildschirm („loginwindow“) steuern darf – bitte erlauben.
          Wer „Nur umstellen“ wählt, sieht in den Einstellungen „nach dem nächsten Abmelden AN/AUS“, bis er sich ab- und wieder angemeldet hat.
        • Nach dem Einschalten der getrennten Spaces gleicht CubeSpaces die Desktop-Anzahl der Monitore automatisch an (abschaltbar unter Einstellungen → Desktops).

        ## Tastenkürzel von CubeSpaces
        • Ctrl + Option + Cmd + ← / →   Desktop links/rechts im Grid
        • Ctrl + Option + Cmd + ↑ / ↓   Reihe hoch/runter
        • Ctrl + Option + 1 … 9         direkt zu Desktop 1–9 (auch Ziffernblock)
        • Ctrl + Option + 1 0 … 1 6     Desktop 10–16: Ctrl + Option gedrückt halten und beide Ziffern nacheinander tippen (auch Ziffernblock)
        • Ctrl + Option + 0             große Übersicht aller Desktops (Esc schließt)
        • Ctrl + Option + Tab           zurück zum zuletzt benutzten Desktop (nochmal drücken: wieder hin) – mit Shift: Fenster mitnehmen
        • Ctrl + Option + Shift + Pfeile / Ziffern   aktives Fenster mitnehmen (auch zweistellig)

        ## Mehr als 9 Desktops
        • macOS erlaubt bis zu 16 Desktops pro Monitor. Für Desktop 10–16 tippst du die Nummer zweistellig: Ctrl + Option halten, „1“ und gleich danach die zweite Ziffer – z. B. 1 und 0 für Desktop 10, 1 und 4 für Desktop 14.
        • Damit das klappt, wartet CubeSpaces nach der „1“ einen kurzen Augenblick (knapp eine halbe Sekunde), ob noch eine Ziffer folgt. Kommt keine, geht es zu Desktop 1.
        • Gibt es höchstens 9 Desktops, ändert sich nichts: Jede Ziffer wechselt sofort.
        • Alternativ erreichst du jeden Desktop mit den Pfeiltasten, über die große Übersicht (Ctrl + Option + 0) oder das Grid im Menü ⧉.

        ## Klick ins Dock und Cmd+Tab
        • Liegt das Programm auf einem anderen Desktop, wischt macOS normalerweise selbst dorthin – ohne Würfel.
        • Damit CubeSpaces übernimmt: Systemeinstellungen → Schreibtisch & Dock → „Mission Control“ → „Beim Wechsel zu einem Programm einen Space auswählen, der geöffnete Fenster des Programms enthält“ AUSschalten.
        • Gibt es auf dem aktuellen Desktop schon ein Fenster des Programms, bleibt CubeSpaces dort.
        • Abschaltbar unter Einstellungen → Steuerung.

        ## Ruhiger oder schneller Start
        • Einstellungen → Würfel → „Start“:
            Ruhig (voreingestellt) = CubeSpaces wechselt und fotografiert zuerst, dann fährt der Würfel los. Er beginnt etwas später, läuft dafür gleichmäßiger.
            Schnell = der Würfel startet sofort, Wechsel und Foto laufen währenddessen. Auf manchen Macs ruckelt es dabei leicht.
        • Umklappen, Schieben und Überblenden starten immer erst nach dem Foto.

        ## Trackpad (z. B. MacBook)
        • Normalerweise wechselt macOS beim Wischen mit drei/vier Fingern selbst – mit seiner Schiebe-Animation, ohne Würfel und nur der Reihe nach.
        • Einstellungen → Steuerung → „Wischen mit 3/4 Fingern zeigt den Würfel“: Dann fängt CubeSpaces die Geste ab und wechselt nach links/rechts im Grid – mit Würfel. Wischrichtung wie gewohnt.
        • „Auch hoch/runter wischen wechselt die Reihe“: Wischen nach oben/unten wechselt dann die Reihe im Grid. Mission Control öffnest du in diesem Fall per Taste F3 oder Ctrl + ↑.
        • Ein kurzes Antippen oder ein sehr kurzer Wisch wird ignoriert.

        ## Menü ⧉
        • Oben: Übersicht der Desktops – Klick wechselt, [−]/[+] ändert Spalten bzw. Desktops.
        • Darunter erscheinen bei Bedarf Warnungen (ungleiche oder überzählige Desktops) mit direkter Abhilfe.
        • Große Übersicht, Einstellungen … (Cmd+,), Hilfe & Einrichtung, Beenden.

        ## Einstellungen (⧉ → Einstellungen …)
        • Würfel: Übergang (Würfel, Umklappen, Schieben, Überblenden), Dauer, Start (ruhig oder schnell), Zoom, Form (Würfel, Würfel mit Nachbarn, Prisma mit allen Desktops), räumliche Tiefe, Neigung, Schwung, Deckel, Transparenz, Glaskanten, Spiegelung, ein Würfel über alle Monitore, Standardwerte.
        • Desktops: Desktops/Reihen hinzufügen und entfernen, Anzahl festlegen, Grid-Spalten, Namen, Angleichen bei getrennten Spaces.
        • Monitore: welche Monitore der Würfel einbezieht, getrennte Spaces ein-/ausschalten.
        • Steuerung: Einblendung nach dem Wechsel, Rundlauf, sicherer Wechsel, Klick ins Dock, Trackpad, Wechsel am Bildschirmrand, aktive Ecken.
        • Allgemein: Bei Anmeldung starten, Tastenkürzel, Hilfe, Protokoll, Geste testen.

        ## Mehrere Monitore, iPad als Zusatzbildschirm
        • CubeSpaces erkennt angeschlossene Monitore automatisch und meldet kurz, wenn einer dazukommt oder entfernt wird.
        • Einstellungen → Monitore: per Häkchen festlegen, welche Monitore der Würfel einbezieht. Die Auswahl wird pro Monitor gespeichert.
        • iPad (Sidecar, ScreenPad …) und andere virtuelle Bildschirme sind anfangs ausgenommen.
        • Sind die Spaces gemeinsam (siehe Schritt 3), wechselt macOS ausgenommene Monitore trotzdem mit – nur ohne Würfel.
        • Sind die Spaces getrennt, braucht jeder einbezogene Monitor gleich viele Desktops – sonst wechseln nur die Monitore, die den Ziel-Desktop haben.
        • Das erledigt CubeSpaces automatisch (Einstellungen → Desktops → „Desktop-Anzahl automatisch angleichen“, standardmäßig an): beim Start, beim Anschließen eines Monitors und vor einem Wechsel. Maßstab ist die Anzahl auf dem Hauptmonitor; überzählige Desktops werden nie gelöscht. Dabei blitzt kurz Mission Control auf.
        • Von Hand: Einstellungen → Desktops → „Jetzt angleichen“ oder die Warnung im Menü ⧉.
        • Beim Umstellen auf getrennte Spaces bekommen die Zusatzmonitore von macOS meist nur einen Desktop – danach gleicht CubeSpaces automatisch an.
        • Beim Zurückstellen auf gemeinsame Spaces hängt macOS die Desktops der Zusatzmonitore an die des Hauptmonitors an (aus 6/6/6 werden 16). Deshalb reduziert CubeSpaces die Zusatzmonitore vorher auf je einen Desktop. Waren es danach trotzdem mehr, bietet das Menü ⧉ (und Einstellungen → Desktops) „Überzählige Desktops entfernen“ an.
        • Einstellungen → Desktops → „Anzahl festlegen …“ bringt die Anzahl direkt auf einen Wunschwert.
        • Der große Würfel spannt sich über den Hauptmonitor und alle Monitore, die bündig und gleich hoch links/rechts daneben stehen. Andere Monitore (z. B. ein kleineres, versetztes iPad) drehen gleichzeitig ihren eigenen Würfel.

        ## Aktive Ecken
        • Einstellungen → Steuerung → Aktive Ecken: für jede Ecke eine Aktion wählen (Übersicht, Desktop links/rechts, Reihe hoch/runter, Desktop 1).
        • Die Maus muss kurz in der Ecke verweilen (einstellbar). Danach erst die Ecke verlassen, bevor sie wieder auslöst.
        • Wenn macOS für dieselbe Ecke selbst etwas eingestellt hat, lösen beide aus: Systemeinstellungen → Schreibtisch & Dock → Knopf „Aktive Ecken …“ → dort die Ecke auf „–“ stellen.

        ## Auf einem anderen Mac installieren
        • Die ZIP-Datei mit der neuesten Versionsnummer (z. B. CubeSpaces-6.14.zip) aus dem Ordner „CubeSpaces“ hinüberkopieren und per Doppelklick entpacken.
        • Im entpackten Ordner „Installieren.command“ doppelklicken. Beim ersten Mal blockiert macOS das, weil das Skript nicht bei Apple registriert ist.
        • Ab macOS 15: Warnung schließen, Systemeinstellungen → Datenschutz & Sicherheit öffnen, nach unten zu „Sicherheit“ blättern, „Dennoch öffnen“ klicken und bestätigen.
        • macOS 14: Rechtsklick auf „Installieren.command“ → Öffnen.
        • Das Skript kopiert CubeSpaces nach „Programme“, entfernt die Quarantäne-Markierung und räumt alte Freigaben auf, falls vorher eine anders signierte Version installiert war.
        • Fragt CubeSpaces trotz erteilter Freigabe immer wieder nach: im Terminal
            tccutil reset Accessibility de.qbert.CubeSpaces
            tccutil reset ScreenCapture de.qbert.CubeSpaces
          eingeben, CubeSpaces neu starten und die Rechte neu erlauben.
        • Dort die Schritte 1–3 durchgehen – sie gelten pro Mac.

        ## Wenn etwas nicht klappt
        • Protokoll: ~/Library/Logs/CubeSpaces.log
        • Einstellungen → Allgemein → „Geste testen“ prüft den Sofort-Wechsel.
        • Der Würfel ruckelt: „Start“ auf „Ruhig“ stellen. Kann der Monitor mehr als 60 Hz, in den Systemeinstellungen → Displays die höhere Bildwiederholrate wählen.
        • Bild an der Grenze zwischen zwei Monitoren kurz versetzt: macOS zeigt auf jedem Monitor eigene Bilder, ein kleiner Versatz während der Bewegung ist normal.
        • Hintergrund oder Menüleiste nach dem Wechsel schwarz: Einstellungen → Steuerung → „Sicherer Wechsel per Tastenkürzel“ einschalten. Bei nur einem Monitor besser „Monitore verwenden verschiedene Spaces“ einschalten und neu starten.
        • Klick ins Dock wischt noch ohne Würfel: siehe Abschnitt „Klick ins Dock und Cmd+Tab“.
        """ : """
        # CubeSpaces – Help & Setup

        ## Status on this Mac
        \(ax ? ok : warn)  Accessibility \(ax ? "allowed" : "NOT allowed – see step 1")
        \(capture ? ok : warn)  Screen recording \(capture ? "allowed" : "NOT allowed – see step 1")
        \(arrows ? ok : warn)  Shortcuts “Move left/right a space” \(arrows ? "enabled" : "OFF – see step 2")
        \(jumps ? ok : warn)  Shortcuts “Switch to Desktop N” \(jumps ? "enabled" : "off – moving windows is slower (step 2)")
        \(mru ? warn : ok)  “Automatically rearrange Spaces based on most recent use” \(mru ? "is ON – please turn it off (step 3)" : "is off")
        ℹ️  “Displays have separate Spaces” is \(separate ? "ON (every display has its own desktops)" : "OFF (one shared set of desktops, windows can span displays)")\(pendingLine)
        \(countsLine)

        ## Step 1 – Grant permissions
        • System Settings → Privacy & Security → Accessibility → turn on CubeSpaces.
        • System Settings → Privacy & Security → Screen & System Audio Recording → turn on CubeSpaces.
        • Then quit CubeSpaces once (⧉ → Quit) and open it again.
        • The buttons below open the right pages directly.

        ## Step 2 – Keyboard shortcuts for Mission Control
        • System Settings → Keyboard → button “Keyboard Shortcuts…”.
        • Choose “Mission Control” on the left and expand the “Mission Control” entry on the right.
        • “Move left a space” and “Move right a space” (Ctrl+← / Ctrl+→) must be enabled – CubeSpaces uses them as a fallback.
        • Tick “Switch to Desktop 1” through “Switch to Desktop N” (Ctrl+1 …). Then CubeSpaces jumps to the target in one step when moving windows.
        • macOS only lists as many “Switch to Desktop …” entries as desktops exist – so create all desktops first.

        ## Step 3 – Mission Control settings
        • System Settings → Desktop & Dock → “Mission Control” at the bottom.
        • Turn OFF “Automatically rearrange Spaces based on most recent use” – otherwise macOS reorders your desktops and your grid gets mixed up.
        • “Displays have separate Spaces”:
            off = one shared set of desktops for all displays, windows can span several displays (recommended for the big cube).
            on = every display has its own desktops.
          Log out and back in after changing it.
        • Easier: ⧉ → Settings … → Displays → “Turn on …/Turn off …” – switches and offers to log out right away.
          The first time, macOS asks whether CubeSpaces may control “loginwindow” – please allow it.
          If you choose “Switch only”, Settings shows “after the next logout ON/OFF” until you log out and back in.
        • After turning on separate Spaces, CubeSpaces equalizes the desktop count of all displays automatically (can be turned off in Settings → Desktops).

        ## CubeSpaces keyboard shortcuts
        • Ctrl + Option + Cmd + ← / →   desktop left/right in the grid
        • Ctrl + Option + Cmd + ↑ / ↓   row up/down
        • Ctrl + Option + 1 … 9         go to desktop 1–9 (numeric keypad too)
        • Ctrl + Option + 1 0 … 1 6     desktop 10–16: hold Ctrl + Option and type both digits one after the other (numeric keypad too)
        • Ctrl + Option + 0             overview of all desktops (Esc closes)
        • Ctrl + Option + Tab           back to the last used desktop (press again: back again) – with Shift: take the window along
        • Ctrl + Option + Shift + arrows / digits   take the active window along (two digits too)

        ## More than 9 desktops
        • macOS allows up to 16 desktops per display. For desktops 10–16 type the number with two digits: hold Ctrl + Option, press “1” and right after it the second digit – e.g. 1 and 0 for desktop 10, 1 and 4 for desktop 14.
        • To make this work, CubeSpaces waits a brief moment after the “1” (just under half a second) for a second digit. If none follows, it goes to desktop 1.
        • With 9 desktops or fewer nothing changes: every digit switches immediately.
        • You can also reach any desktop with the arrow keys, the overview (Ctrl + Option + 0) or the grid in the ⧉ menu.

        ## Dock clicks and Cmd+Tab
        • If the app is on another desktop, macOS normally swipes there by itself – without the cube.
        • To let CubeSpaces take over: System Settings → Desktop & Dock → “Mission Control” → turn OFF “When switching to an application, switch to a Space with open windows for the application”.
        • If the app already has a window on the current desktop, CubeSpaces stays there.
        • Can be turned off under Settings → Control.

        ## Calm or fast start
        • Settings → Cube → “Start”:
            Calm (default) = CubeSpaces switches and captures first, then the cube starts moving. It begins slightly later but runs more evenly.
            Fast = the cube starts right away while switching and capturing happen in the background. On some Macs this stutters slightly.
        • Flip, slide and fade always start after the capture.

        ## Trackpad (e.g. MacBook)
        • Normally macOS switches itself when you swipe with three/four fingers – with its slide animation, no cube, and only in sequence.
        • Settings → Control → “Swiping with 3/4 fingers shows the cube”: CubeSpaces then catches the gesture and switches left/right in the grid – with the cube. Swipe direction as usual.
        • “Swiping up/down changes the row too”: swiping up/down then changes the row in the grid. In that case open Mission Control with F3 or Ctrl + ↑.
        • A tap or a very short swipe is ignored.

        ## Menu ⧉
        • Top: desktop overview – click switches, [−]/[+] changes columns or desktops.
        • Below it, warnings appear when needed (unequal or extra desktops), with a direct fix.
        • Overview, Settings … (Cmd+,), Help & Setup, Quit.

        ## Settings (⧉ → Settings …)
        • Cube: transition (cube, flip, slide, fade), duration, start (calm or fast), zoom, shape (cube, cube with neighbors, prism with all desktops), depth, tilt, swing, caps, transparency, glass edges, reflection, one cube across all displays, defaults.
        • Desktops: add and remove desktops/rows, set count, grid columns, names, equalizing with separate Spaces.
        • Displays: which displays the cube includes, turn separate Spaces on/off.
        • Control: indicator after switching, wrap around, safe switching, Dock clicks, trackpad, switching at the screen edge, hot corners.
        • General: launch at login, keyboard shortcuts, help, log, test gesture.

        ## Multiple displays, iPad as an extra screen
        • CubeSpaces detects connected displays automatically and shows a short message when one is added or removed.
        • Settings → Displays: tick which displays the cube includes. The choice is saved per display.
        • iPad (Sidecar, ScreenPad …) and other virtual screens are excluded at first.
        • With shared Spaces (see step 3), macOS still switches excluded displays – just without the cube.
        • With separate Spaces, every included display needs the same number of desktops – otherwise only the displays that have the target desktop switch.
        • CubeSpaces handles this automatically (Settings → Desktops → “Equalize desktop count automatically”, on by default): at launch, when a display is connected and before a switch. The main display’s count is the reference; extra desktops are never deleted. Mission Control flashes briefly while doing this.
        • Manually: Settings → Desktops → “Equalize now” or the warning in the ⧉ menu.
        • When switching to separate Spaces, macOS usually gives the secondary displays only one desktop – CubeSpaces then equalizes automatically.
        • When switching back to shared Spaces, macOS appends the secondary displays’ desktops to the main display’s (6/6/6 becomes 16). That’s why CubeSpaces first reduces the secondary displays to one desktop each. If there are still too many afterwards, the ⧉ menu (and Settings → Desktops) offers “Remove extra desktops”.
        • Settings → Desktops → “Set count …” sets the number of desktops directly.
        • The big cube spans the main display and all displays that sit flush left/right of it with the same height. Other displays (e.g. a smaller, offset iPad) rotate their own cube at the same time.

        ## Hot corners
        • Settings → Control → Hot corners: choose an action per corner (overview, desktop left/right, row up/down, desktop 1).
        • The pointer must rest in the corner briefly (adjustable). Leave the corner before it can fire again.
        • If macOS has its own action for the same corner, both fire: System Settings → Desktop & Dock → button “Hot Corners…” → set that corner to “–”.

        ## Installing on another Mac
        • Copy the ZIP with the latest version number (e.g. CubeSpaces-6.14.zip) over and unzip it with a double-click.
        • In the unzipped folder, double-click “Installieren.command” (“install”). macOS blocks it the first time because the script is not registered with Apple.
        • macOS 15 or later: close the warning, open System Settings → Privacy & Security, scroll down to “Security”, click “Open Anyway” and confirm.
        • macOS 14: right-click “Installieren.command” → Open.
        • The script copies CubeSpaces to “Applications”, removes the quarantine flag and clears old permissions if a differently signed version was installed before.
        • If CubeSpaces keeps asking for permissions even though they are granted, enter in Terminal
            tccutil reset Accessibility de.qbert.CubeSpaces
            tccutil reset ScreenCapture de.qbert.CubeSpaces
          then restart CubeSpaces and allow the permissions again.
        • Go through steps 1–3 there – they apply per Mac.

        ## If something doesn’t work
        • Log: ~/Library/Logs/CubeSpaces.log
        • Settings → General → “Test gesture” checks the instant switch.
        • The cube stutters: set “Start” to “Calm”. If your display supports more than 60 Hz, choose the higher refresh rate in System Settings → Displays.
        • Picture briefly offset at the border between two displays: macOS draws each display separately, a small offset during the movement is normal.
        • Wallpaper or menu bar black after switching: turn on Settings → Control → “Safe switching via keyboard shortcut”. With a single display, better turn on “Displays have separate Spaces” and restart.
        • Dock clicks still swipe without the cube: see “Dock clicks and Cmd+Tab”.
        """

        let result = NSMutableAttributedString()
        let body = NSFont.systemFont(ofSize: 13)
        for rawLine in text.components(separatedBy: "\n") {
            var line = rawLine
            var attrs: [NSAttributedString.Key: Any] = [.font: body, .foregroundColor: NSColor.labelColor]
            let para = NSMutableParagraphStyle()
            para.paragraphSpacing = 3
            if line.hasPrefix("# ") {
                line.removeFirst(2)
                attrs[.font] = NSFont.systemFont(ofSize: 20, weight: .bold)
                para.paragraphSpacing = 10
            } else if line.hasPrefix("## ") {
                line.removeFirst(3)
                attrs[.font] = NSFont.systemFont(ofSize: 15, weight: .semibold)
                para.paragraphSpacingBefore = 12
                para.paragraphSpacing = 6
            } else if line.hasPrefix("• ") || line.hasPrefix("    ") || line.hasPrefix("  ") {
                para.headIndent = 16
                para.firstLineHeadIndent = line.hasPrefix("• ") ? 0 : 16
            }
            attrs[.paragraphStyle] = para
            result.append(NSAttributedString(string: line + "\n", attributes: attrs))
        }
        return result
    }
}
