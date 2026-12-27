# CubeSpaces – Anleitung Schritt für Schritt

*[English version: GUIDE.md](GUIDE.md) · [Zurück zur Übersicht](../LIESMICH.md)*

Diese Anleitung führt dich vom Herunterladen bis zum ersten Würfel. Rechne mit etwa zehn Minuten.

**Inhalt**

1. [Installieren](#1-installieren)
2. [Rechte erlauben](#2-rechte-erlauben)
3. [Desktops anlegen](#3-desktops-anlegen)
4. [macOS einstellen](#4-macos-einstellen)
5. [Der erste Wechsel](#5-der-erste-wechsel)
6. [Das Aussehen einstellen](#6-das-aussehen-einstellen)
7. [Im Alltag](#7-im-alltag)
8. [Mehrere Monitore](#8-mehrere-monitore)
9. [Wenn etwas nicht klappt](#9-wenn-etwas-nicht-klappt)
10. [Aktualisieren und entfernen](#10-aktualisieren-und-entfernen)

**Die Zeichen in dieser Anleitung**

| Zeichen | Bedeutung |
|---|---|
| ⧉ | das CubeSpaces-Symbol oben in der Menüleiste |
| Ctrl | Control-Taste (⌃), unten links |
| Option | Wahltaste (⌥, „alt“) |
| Cmd | Befehlstaste (⌘) |

---

## 1. Installieren

Du brauchst macOS 14 Sonoma oder neuer. Es läuft auf Intel-Macs und auf Macs mit Apple Silicon.

1. Auf der Seite **Releases** die Datei `CubeSpaces-<Version>.zip` laden.
2. Die ZIP-Datei doppelklicken. Es entsteht ein Ordner mit der App und `Installieren.command`.
3. **`Installieren.command` doppelklicken.** macOS blockiert das beim ersten Mal, weil CubeSpaces
   nicht von Apple notarisiert ist.

   **Ab macOS 15:**
   1. Die Warnung schließen. Nicht in den Papierkorb legen.
   2. Systemeinstellungen → **Datenschutz & Sicherheit** öffnen.
   3. Nach unten zum Abschnitt **Sicherheit** blättern und **Dennoch öffnen** klicken.
   4. Bestätigen, bei Bedarf mit deinem Passwort.

   **macOS 14:** Rechtsklick auf `Installieren.command` → **Öffnen** → **Öffnen**.
4. Ein Terminal-Fenster öffnet sich. Steht dort „Fertig“, die **Eingabetaste** drücken.

✅ **Geschafft, wenn** oben in der Menüleiste das Symbol **⧉** erscheint. Beim ersten Start öffnet
sich außerdem das Fenster **Hilfe & Einrichtung**. Es zeigt mit ✅ und ⚠️, was noch fehlt.

---

## 2. Rechte erlauben

Ohne diese zwei Rechte kann CubeSpaces nicht arbeiten:

| Recht | Wofür |
|---|---|
| Bedienungshilfen | den Desktop wechseln und Fenster mitnehmen |
| Bildschirm- & Systemaudioaufnahme | die Bilder für die Seiten des Würfels aufnehmen |

1. Systemeinstellungen → **Datenschutz & Sicherheit** → **Bedienungshilfen** → **CubeSpaces**
   einschalten.
2. Eine Seite zurück → **Bildschirm- & Systemaudioaufnahme** → **CubeSpaces** einschalten.
3. CubeSpaces beenden (**⧉ → Beenden**) und aus dem Ordner *Programme* neu öffnen.

Die Knöpfe unten im Fenster **Hilfe & Einrichtung** öffnen die passenden Seiten direkt.

Die Bilder bleiben auf deinem Mac, CubeSpaces baut keine Netzwerkverbindungen auf. macOS kann
trotzdem von Zeit zu Zeit nachfragen, ob CubeSpaces den Bildschirm weiter aufnehmen darf. Das ist
normal.

✅ **Geschafft, wenn** unter **⧉ → Hilfe & Einrichtung …** hinter beiden Rechten „erlaubt“ steht.

---

## 3. Desktops anlegen

Zum Wechseln brauchst du mindestens zwei Desktops. Ein guter Anfang sind sechs Desktops in drei
Spalten:

```
1  2  3
4  5  6
```

1. **⧉ → Einstellungen …** öffnen, Reiter **Desktops**.
2. **Anzahl festlegen …** klicken, `6` eingeben, **Übernehmen**. Dabei öffnet sich kurz Mission
   Control, das ist richtig so.
3. Bei **Spalten** „3 Spalten“ wählen.
4. Wenn du magst, über **Desktop-Namen bearbeiten …** Namen vergeben, zum Beispiel *Mail* oder
   *Arbeit*.

✅ **Geschafft, wenn** ein Klick auf **⧉** oben das Raster mit deinen Desktops zeigt.

---

## 4. macOS einstellen

**Schreibtisch & Dock**

1. Systemeinstellungen → **Schreibtisch & Dock** öffnen und ganz nach unten zu **Mission Control**
   blättern.
2. **„Spaces automatisch anhand der letzten Verwendung anordnen“ ausschalten.** Sonst vertauscht
   macOS deine Desktops immer wieder.
3. Damit auch ein Klick ins Dock den Würfel zeigt: **„Beim Wechsel zu einem Programm einen Space
   auswählen, der geöffnete Fenster des Programms enthält“ ausschalten.** Das ist freiwillig.

**Tastaturkurzbefehle**

1. Systemeinstellungen → **Tastatur** → **Tastaturkurzbefehle …** → links **Mission Control**.
2. Rechts den Eintrag **Mission Control** aufklappen.
3. **„Einen Space nach links bewegen“** und **„… nach rechts bewegen“** einschalten.
4. **„Zu Schreibtisch 1 wechseln“** und alle folgenden einschalten. Damit geht das Mitnehmen von
   Fenstern schneller. macOS zeigt nur so viele Einträge, wie es Desktops gibt. Deshalb kommt
   dieser Schritt nach dem Anlegen.

✅ **Geschafft, wenn** in **Hilfe & Einrichtung** nach einem Klick auf **Aktualisieren** kein ⚠️ mehr
steht.

---

## 5. Der erste Wechsel

Drücke **Ctrl + Option + 2**. Der Würfel dreht sich zu Desktop 2.

Zurück geht es mit **Ctrl + Option + Tab** oder **Ctrl + Option + 1**.

| Tasten | Wirkung |
|---|---|
| Ctrl + Option + Cmd + ← / → | ein Desktop nach links oder rechts |
| Ctrl + Option + Cmd + ↑ / ↓ | eine Reihe hoch oder runter |
| Ctrl + Option + 1 … 9 | direkt zu Desktop 1–9 |
| Ctrl + Option + 1, dann 0 … 6 | Desktop 10–16 (beide Ziffern nacheinander) |
| Ctrl + Option + Tab | zurück zum letzten Desktop |
| Ctrl + Option + 0 | große Übersicht (Esc schließt) |
| Ctrl + Option + **Shift** + Pfeil oder Ziffer | aktives Fenster mitnehmen |

Passiert nichts? Dann weiter bei [Wenn etwas nicht klappt](#9-wenn-etwas-nicht-klappt).

---

## 6. Das Aussehen einstellen

Alles steht unter **⧉ → Einstellungen … → Würfel**. Änderungen gelten sofort beim nächsten Wechsel.
Mit **Standardwerte wiederherstellen** kommst du jederzeit zum Anfang zurück.

**Vorschlag 1: schnell und schlicht**

| Einstellung | Wert |
|---|---|
| Form | Würfel (alter und neuer Desktop) |
| Übergangs-Dauer | 0,40 s |
| Herauszoomen | 35 % |
| Transparenz | aus |

**Vorschlag 2: gläsernes Prisma**

![Prisma mit sechs Desktops](prisma.jpg)

| Einstellung | Wert |
|---|---|
| Form | Prisma: alle Desktops im Ring (ab 3 Desktops) |
| Übergangs-Dauer | 1,10 s |
| Herauszoomen / Zoom-Dauer | 130 % / 0,90 s |
| Neigung | 25° – Blick von oben |
| Deckel oben und unten | Schreibtischbild |
| Transparenz | 25 % |
| Glaskanten | an |
| Innenseiten durch das Glas | 50 % |
| Spiegelung am Boden | an, Stärke 30 % |

**Vorschlag 3: Würfel mit Nachbarn**

![Würfel mit den Nachbarn aus dem Raster](wuerfel.jpg)

Wie Vorschlag 2, aber mit der Form **Würfel mit Nachbarn im Grid**. Auf den Seiten siehst du die
Desktops, die im Raster daneben liegen.

**Ruhig oder schnell?** Mit **Start: Ruhig** fotografiert CubeSpaces zuerst und bewegt sich dann.
Der Würfel beginnt etwas später, läuft aber gleichmäßiger. **Schnell** fährt sofort los und kann
dabei leicht ruckeln.

---

## 7. Im Alltag

- **Fenster mitnehmen:** Fenster anklicken, dann Ctrl + Option + Shift + Ziffer.
- **Klick ins Dock oder Cmd + Tab:** Der Würfel dreht zum Desktop des Programms. Dafür muss der
  Schalter aus [Schritt 4](#4-macos-einstellen) aus sein.
- **Übersicht:** Ctrl + Option + 0 zeigt alle Desktops, ein Klick wechselt.
- **Trackpad:** Einstellungen → Steuerung → „Wischen mit 3/4 Fingern zeigt den Würfel“. Diese
  Funktion ist noch wenig getestet.
- **Aktive Ecken und Bildschirmrand:** Einstellungen → Steuerung. Die Maus muss kurz in der Ecke
  oder am Rand bleiben.
- **Beim Anmelden starten:** Einstellungen → Allgemein → „Bei Anmeldung starten“.

---

## 8. Mehrere Monitore

CubeSpaces wechselt alle ausgewählten Monitore gleichzeitig. Welche dabei sind, legst du unter
**Einstellungen → Monitore** fest. Ein iPad als Zusatzbildschirm ist anfangs ausgenommen.

Wichtig ist der macOS-Schalter **„Monitore verwenden verschiedene Spaces“**:

| Schalter | Wirkung | Gut für |
|---|---|---|
| aus | ein gemeinsamer Satz Desktops, Fenster können über mehrere Monitore reichen | einen großen Würfel über Monitore, die bündig nebeneinander stehen |
| an | jeder Monitor hat eigene Desktops | einzelne Monitore und Macs, bei denen der Hintergrund nach dem Wechsel schwarz wird |

1. Vorher offene Arbeit sichern, denn die Änderung gilt erst nach dem Abmelden.
2. **Einstellungen → Monitore → Ausschalten … / Einschalten …** klicken und **Umstellen und
   abmelden** wählen.
3. Fragt macOS, ob CubeSpaces „loginwindow“ steuern darf, bitte erlauben. Das wird nur für das
   Abmelden gebraucht.

Beim Ausschalten verringert CubeSpaces die Zusatzmonitore vorher auf je einen Desktop. Fenster
wandern dabei auf den verbleibenden Desktop, es geht keines verloren.

---

## 9. Wenn etwas nicht klappt

Erster Blick immer: **⧉ → Hilfe & Einrichtung …**. Steht dort ein ⚠️, zuerst das beheben.

| Problem | Lösung |
|---|---|
| Kein ⧉ in der Menüleiste | CubeSpaces im Ordner *Programme* öffnen. Bei sehr voller Menüleiste andere Symbole ausblenden. |
| Tasten tun nichts | Rechte prüfen ([Schritt 2](#2-rechte-erlauben)) und CubeSpaces neu starten. Vielleicht nutzt ein anderes Programm dieselben Tasten. |
| Es wird gewechselt, aber ohne Würfel | Bildschirmaufnahme erlauben und CubeSpaces neu starten. |
| Klick ins Dock wischt ohne Würfel | Den Dock-Schalter aus [Schritt 4](#4-macos-einstellen) ausschalten. |
| Desktops sind plötzlich vertauscht | „Spaces automatisch … anordnen“ ausschalten ([Schritt 4](#4-macos-einstellen)). |
| Der Würfel ruckelt | „Start“ auf **Ruhig**, unter Systemeinstellungen → Displays die höchste Bildwiederholrate wählen. Hilft das nicht, Transparenz und Spiegelung ausschalten. |
| Hintergrund oder Menüleiste schwarz | Einstellungen → Steuerung → **Sicherer Wechsel per Tastenkürzel** einschalten. Bei nur einem Monitor besser „Monitore verwenden verschiedene Spaces“ einschalten. |
| An der Grenze zweier Monitore kurz versetzt | Das ist normal, macOS zeichnet jeden Monitor für sich. |
| macOS fragt immer wieder nach den Rechten | Siehe unten. |

**Rechte zurücksetzen:** CubeSpaces beenden, das Programm *Terminal* öffnen und eingeben:

```bash
tccutil reset Accessibility de.qbert.CubeSpaces
tccutil reset ScreenCapture de.qbert.CubeSpaces
```

Danach CubeSpaces öffnen und [Schritt 2](#2-rechte-erlauben) wiederholen.

**Einen Fehler melden:** Auf GitHub unter **Issues** beschreiben, was du gemacht hast und was
passiert ist. Hilfreich sind Mac-Modell, macOS-Version, Anzahl der Monitore und das Protokoll
(**Einstellungen → Allgemein → Protokoll öffnen**). Es enthält unter anderem Namen von Monitoren und
Programmen. Schau es also kurz durch, bevor du es öffentlich einstellst.

---

## 10. Aktualisieren und entfernen

**Aktualisieren:** Die neue ZIP laden und wieder `Installieren.command` ausführen. Einstellungen und
normalerweise auch die Rechte bleiben erhalten.

**Entfernen:**

1. Falls „Bei Anmeldung starten“ an ist: in den Einstellungen unter *Allgemein* ausschalten.
2. **⧉ → Beenden**.
3. *CubeSpaces* aus dem Ordner *Programme* in den Papierkorb legen.
4. Einstellungen, Vorschaubilder, Protokoll und Rechte löschen, im *Terminal*:

   ```bash
   defaults delete de.qbert.CubeSpaces
   rm -r ~/Library/Application\ Support/CubeSpaces
   rm ~/Library/Logs/CubeSpaces.log
   tccutil reset Accessibility de.qbert.CubeSpaces
   tccutil reset ScreenCapture de.qbert.CubeSpaces
   ```

Deine Desktops und Fenster bleiben, wie sie sind. Die geänderten macOS-Einstellungen aus
[Schritt 4](#4-macos-einstellen) kannst du dort wieder zurückstellen.
