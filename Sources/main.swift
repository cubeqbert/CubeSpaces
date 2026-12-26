// CubeSpaces 6.14 – wechselt die Desktops auf ALLEN Monitoren gleichzeitig mit Würfel-Effekt.
//
// Ablauf bei einem Wechsel:
//   1. Bildschirmfoto jedes Monitors (ScreenCaptureKit, parallel)
//   2. Über jeden Monitor ein Overlay mit diesem Foto
//   3. Darunter SOFORT wechseln: simulierte schnelle Trackpad-Wischgeste (wie InstantSpaceSwitcher),
//      Ausweichlösung: Ctrl+Fn+Pfeil
//   4. Neues Foto jedes Monitors (ohne eigene Fenster)
//   5. Würfel auf allen Monitoren gleichzeitig
//
// Tastenkürzel: Ctrl+Option+Cmd + ←/→/↑/↓  ·  Ctrl+Option + 1…9
// Menüleiste: ⧉ – Klick auf „Desktop N“ wechselt alle Monitore.
// Grid: Spaltenzahl im Menü (Einstellungen → Desktops oder Übersicht [−]/[+])
// Weitere Einstellungen:
//   defaults write de.qbert.CubeSpaces cubeDuration -float 0.4
//   defaults write de.qbert.CubeSpaces settleDelay  -float 0.12
//   defaults write de.qbert.CubeSpaces perspective  -float 1.8
//
// Aufbau (Ordner Sources/):
//   main.swift            Einstiegspunkt
//   AppDelegate.swift     Start, Rechte, Benachrichtigungen
//   Controller.swift      Desktop-Wechsel (Gesten, Fenster mitnehmen, Angleichen)
//   Overlay.swift         Würfel, Übergänge, Spiegelung, Zoom (Core Animation)
//   TestRun.swift         Testmodus (--test right,left --diag 1) für die Entwicklung
//   Menu.swift            Menüleiste ⧉            MenuGrid.swift   Kachel-Übersicht im Menü
//   Settings.swift        Einstellungsfenster (Reiter)
//   Localization.swift    Deutsch/Englisch nach Systemsprache
//   Overview.swift        große Übersicht         HUD.swift        Einblendung + Desktop-Namen
//   EdgeSwitcher.swift    Bildschirmrand + aktive Ecken
//   Screens.swift         Monitore, Einbeziehen, großer Würfel
//   MonitorWatcher.swift  Monitore anschließen/abziehen
//   System.swift          interne macOS-Funktionen, getrennte Spaces
//   Input.swift           Maus/Tastatur/Gesten simulieren, aktives Fenster
//   MissionControl.swift  Mission Control fernsteuern
//   Gestures.swift        Trackpad-Wischen → Würfel
//   Hotkeys.swift         globale Tastenkürzel    Grid.swift       Grid-Spalten
//   Help.swift            Hilfe & Einrichtung     Log.swift        Protokoll

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
