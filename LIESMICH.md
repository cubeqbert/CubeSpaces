# CubeSpaces

**Wechselt die Desktops auf allen Monitoren gleichzeitig – mit 3D-Würfel im Compiz-Stil.**

*[English version: README.md](README.md)*

![CubeSpaces wechselt die Schreibtische mit einem gläsernen Prisma und Würfel](docs/cube.gif)

**Neu hier? → [Anleitung Schritt für Schritt](docs/ANLEITUNG.md)** – vom Herunterladen bis zum ersten Würfel.

macOS wechselt die Spaces immer nur auf einem Monitor, und die eigene Animation ist ein
schlichtes Schieben. CubeSpaces ist eine kleine Menüleisten-App, die **alle Monitore
gemeinsam** wechselt, die Desktops als **Grid** anordnet und den Wechsel als **Würfel**
zeigt – als ein großer Würfel über nebeneinanderstehende Monitore oder als ein Würfel pro
Monitor.

Entstanden ist sie als Ersatz für das synchrone Wechseln, das früher TotalSpaces2 bot, und
für alle, die den Desktop-Würfel von Compiz vermissen.

> **Hobby-Projekt.** CubeSpaces nutzt nicht dokumentierte Funktionen von macOS (siehe
> [Einschränkungen](#einschränkungen)). Ein macOS-Update kann jederzeit Teile davon
> lahmlegen.

## Funktionen

- **Synchroner Wechsel** – alle einbezogenen Monitore wechseln im selben Moment
- **Desktop-Grid** – Desktops in Reihen und Spalten, Wechsel per Pfeil-Kürzel
- **Übergänge** – Würfel, Umklappen, Schieben oder Überblenden; Dauer, Herauszoomen,
  Transparenz, Glaskanten und Spiegelung einstellbar
- **Alle Desktops am Würfel** – ein Würfel, der auf jeder Seite den Nachbarn im Grid zeigt,
  oder ein Prisma wie bei Compiz mit allen Desktops im Ring (bei 6 Desktops ein Sechseck)
- **Mehr 3D** – räumliche Tiefe einstellbar, Neigung im Compiz-Stil beim Herauszoomen (von oben
  oder unten), Deckel oben und unten (dunkles Glas oder Schreibtischbild), Schwung mit
  Ausholen und Nachfedern
- **Ein großer Würfel** über bündig nebeneinanderstehende Monitore (z. B. ein geteilter
  Ultrawide); andere Monitore (iPad, versetzter Monitor) drehen gleichzeitig einen eigenen
- **Ruhiger oder schneller Start** – erst fotografieren und dann gleichmäßig bewegen, oder
  sofort losfahren
- **Sofort-Wechsel** – kein Warten auf die Schiebe-Animation von macOS
- **Klick ins Dock und Cmd+Tab** – der Würfel dreht zum Desktop des gewählten Programms
- **Trackpad** – auf Wunsch zeigt Wischen mit 3/4 Fingern den Würfel
- **Fenster mitnehmen** – das aktive Fenster per Kürzel auf einen anderen Desktop bringen
- **Übersicht** aller Desktops mit Vorschaubildern (im Menü und bildschirmfüllend)
- **Desktop-Namen**, Einblendung nach dem Wechsel, Rundlauf
- **Bildschirmrand und aktive Ecken** zum Wechseln oder Öffnen der Übersicht
- **Desktops verwalten** – Desktops und Reihen hinzufügen/entfernen, Anzahl festlegen,
  Anzahl über alle Monitore angleichen, wenn „Monitore verwenden verschiedene Spaces“ an ist
- **Monitore auswählen** – jeden Monitor einbeziehen oder ausnehmen (iPad/Sidecar anfangs aus)
- Oberfläche auf **Deutsch und Englisch**, richtet sich nach der Systemsprache
- Universal-App (Intel und Apple Silicon)

## Voraussetzungen

- macOS 14 Sonoma oder neuer (entwickelt und getestet unter macOS 15 Sequoia, Intel und Apple Silicon)
- Rechte: **Bedienungshilfen** und **Bildschirm- & Systemaudioaufnahme**
- Zum Bauen: Xcode Command Line Tools (`xcode-select --install`)

### Wofür die Rechte?

| Recht | Wofür |
|---|---|
| Bedienungshilfen | Wechsel-Geste und Kürzel senden, aktives Fenster mitnehmen, Mission Control steuern, um Desktops hinzuzufügen oder zu entfernen |
| Bildschirmaufnahme | kurz vor und nach dem Wechsel ein Bild jedes Monitors aufnehmen – daraus bestehen die Würfelseiten und die Vorschaubilder |

Die Bilder bleiben auf dem Mac (Vorschaubilder liegen in `~/Library/Application Support/CubeSpaces`).
CubeSpaces baut keine Netzwerkverbindungen auf.

## Installation

### Fertige Version

1. `CubeSpaces-<Version>.zip` von der Releases-Seite laden und entpacken.
2. Im entpackten Ordner `Installieren.command` doppelklicken. Beim ersten Mal blockiert macOS das,
   weil es nicht von Apple notarisiert ist:
   - **Ab macOS 15:** Warnung schließen, Systemeinstellungen → **Datenschutz & Sicherheit** öffnen,
     nach unten zu *Sicherheit* blättern, **Dennoch öffnen** klicken und bestätigen.
   - **macOS 14:** Rechtsklick auf `Installieren.command` → **Öffnen**.
3. Das Skript kopiert CubeSpaces nach *Programme*, entfernt die Quarantäne-Markierung und startet
   die App.
4. In der Menüleiste erscheint ⧉ – dort **⧉ → Hilfe & Einrichtung …**
   durchgehen.

### Selbst bauen

Projekt klonen (grüner Knopf **Code**) oder als ZIP herunterladen, dann in seinem Ordner:

```bash
bash build.sh
```

`build.sh` baut eine Universal-App, installiert sie nach `/Programme` und erzeugt
`CubeSpaces-<Version>.zip` für andere Macs. Beim ersten Lauf legt es im Anmelde-Schlüsselbund ein
eigenes Signier-Zertifikat („CubeSpaces Signierung“) an. Dadurch behält macOS die erteilten
Rechte auch nach einem Neubau.

## Einrichtung

Die Kurzfassung. Jeder Schritt ausführlich: [Anleitung Schritt für Schritt](docs/ANLEITUNG.md).

**⧉ → Hilfe & Einrichtung …** zeigt für alle folgenden Punkte den aktuellen Stand an.

1. **Rechte** – Systemeinstellungen → Datenschutz & Sicherheit → CubeSpaces unter
   *Bedienungshilfen* und *Bildschirm- & Systemaudioaufnahme* einschalten, dann CubeSpaces
   neu starten.
2. **Mission-Control-Kürzel** – Systemeinstellungen → Tastatur → Tastaturkurzbefehle … →
   Mission Control: *Einen Space nach links/rechts bewegen* einschalten und – für schnelles
   Fenster-Mitnehmen – *Zu Schreibtisch 1 … N wechseln*.
3. **Schreibtisch & Dock** – *Spaces automatisch anhand der letzten Verwendung anordnen*
   ausschalten. Für den großen Würfel über mehrere Monitore *Monitore verwenden verschiedene
   Spaces* ausschalten (geht auch unter Einstellungen → Monitore; erfordert Abmelden).
4. **Klick ins Dock (optional)** – *Beim Wechsel zu einem Programm einen Space auswählen, der
   geöffnete Fenster des Programms enthält* ausschalten, dann übernimmt der Würfel.

## Tastenkürzel

| Kürzel | Aktion |
|---|---|
| Ctrl + Option + Cmd + ← / → | Desktop links / rechts |
| Ctrl + Option + Cmd + ↑ / ↓ | Reihe hoch / runter |
| Ctrl + Option + 1 … 9 | direkt zu Desktop 1–9 (auch Ziffernblock) |
| Ctrl + Option + 1 0 … 1 6 | Desktop 10–16 (zwei Ziffern nacheinander) |
| Ctrl + Option + Tab | zurück zum letzten Desktop |
| Ctrl + Option + 0 | große Übersicht (Esc schließt) |
| Ctrl + Option + Shift + Pfeile / Ziffern | aktives Fenster mitnehmen |

## Einstellungen

**⧉ → Einstellungen …** (Cmd+,) mit fünf Reitern:

- **Würfel** – Art des Übergangs, Dauer, Start (ruhig/schnell), Zoom, Transparenz, Spiegelung, ein Würfel über alle Monitore
- **Desktops** – Anzahl, Reihen, Grid-Spalten, Namen, Angleichen
- **Monitore** – welche Monitore einbezogen werden, getrennte Spaces an/aus
- **Steuerung** – Einblendung, Rundlauf, sicherer Wechsel, Klick ins Dock, Trackpad, Bildschirmrand, aktive Ecken
- **Allgemein** – Start bei Anmeldung, Kürzel, Hilfe, Protokoll

Sprache erzwingen: `defaults write de.qbert.CubeSpaces language de` (oder `en`), dann neu starten.

## Einschränkungen

- **Private Schnittstellen.** CubeSpaces liest die Spaces über das private
  SkyLight-Framework, wechselt per simulierter Trackpad-Geste des Docks und steuert
  Mission Control über die Bedienungshilfen. Apple kann all das ohne Ankündigung ändern.
- **Nicht notarisiert.** Die App ist mit einem selbst erstellten Zertifikat signiert, daher
  blockiert macOS das Installationsskript beim ersten Mal – siehe [Installation](#installation).
- **Die macOS-Animation lässt sich nicht abschalten**, nur verdecken: Der Würfel läuft in
  Overlay-Fenstern darüber, während macOS darunter wechselt.
- Bei **getrennten Spaces** braucht jeder einbezogene Monitor gleich viele Desktops;
  CubeSpaces gleicht das an, dabei blitzt kurz Mission Control auf.
- Vollbild-Apps und Stage Manager werden nicht gesondert behandelt.
- **Bekanntes Problem:** Auf einem Mac mini M4 kann während der Animation ein minimaler Ruckler
  bleiben, die Ursache ist noch nicht bekannt. Hinweise sind willkommen.
- Bisher nur auf zwei Macs getestet: einem Intel-Mac (geteilter Ultrawide plus iPad als
  Zusatzbildschirm) und einem Mac mini M4, beide mit macOS 15. Rückmeldungen von anderen Aufbauten
  sind sehr willkommen.

## Wenn etwas nicht klappt

- Protokoll: `~/Library/Logs/CubeSpaces.log` (Einstellungen → Allgemein → Protokoll öffnen)
- Einstellungen → Allgemein → **Geste testen** prüft den Sofort-Wechsel
- Der Würfel ruckelt: Einstellungen → Würfel → **Start** auf *Ruhig* stellen und die höchste
  Bildwiederholrate des Monitors wählen
- Hintergrund oder Menüleiste nach dem Wechsel schwarz: Einstellungen → Steuerung →
  **Sicherer Wechsel** einschalten
- CubeSpaces fragt trotz erteilter Rechte immer wieder nach:
  ```bash
  tccutil reset Accessibility de.qbert.CubeSpaces
  tccutil reset ScreenCapture de.qbert.CubeSpaces
  ```
  danach CubeSpaces neu starten und die Rechte neu erlauben.

## Aufbau des Projekts

```
Sources/            Swift-Quellen (AppKit, kein Xcode-Projekt nötig)
  Controller.swift    Wechsel-Logik          Overlay.swift   Würfel & Übergänge
  Settings.swift      Einstellungsfenster    Menu.swift      Menüleiste
  …                   (vollständige Liste im Kopf von main.swift)
AppIcon.iconset/    App-Symbol
Info.plist
build.sh            bauen, signieren, installieren, verpacken
```

## Dank

- Vorbilder: **TotalSpaces2** (BinaryAge) und der Desktop-Würfel von **Compiz**.
- Die Technik für den Sofort-Wechsel (simulierte Dock-Geste) folgt dem Ansatz von
  **InstantSpaceSwitcher**.

## Lizenz

[MIT](LICENSE) – frei nutzbar, veränderbar und weiterzugeben, solange der Urheberhinweis erhalten bleibt.
