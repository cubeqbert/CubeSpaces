// CubeSpaces – TestRun.swift
//
// NUR im Entwickler-Bau enthalten (-D DIAGNOSE, siehe build.sh), nie in der weitergegebenen App:
// Sonst könnte jedes Programm darüber Bildschirmfotos anlegen lassen.
//
// Testmodus für die Entwicklung: CubeSpaces führt nach dem Start selbst einige Wechsel aus.
//   open -a CubeSpaces --args --test right,left,3 --diag 1
//     --test  Liste von Schritten: left, right, up, down oder eine Desktopnummer (1…)
//     --diag  so viele der Wechsel mit Diagnosebildern (~/Library/Logs/CubeSpaces-Diagnose)
//     --meter Bildtakt messen: zeichnet den Hauptmonitor klein mit und meldet Ruckler (Lücken > 25 ms)
// Ergebnisse stehen im normalen Protokoll (~/Library/Logs/CubeSpaces.log) zwischen
// „=== TEST startet“ und „=== TEST fertig“.

#if DIAGNOSE
import AppKit
import ScreenCaptureKit
import CoreMedia

@MainActor
enum TestRun {
    static func startIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--test"), i + 1 < args.count else { return }
        let steps = args[i + 1].split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
        var diag = 0
        if let d = args.firstIndex(of: "--diag"), d + 1 < args.count { diag = Int(args[d + 1]) ?? 0 }
        let meterOn = args.contains("--meter")
        let trackOn = args.contains("--track")   // Lage der Würfelkante in jedem einzelnen Bild aufzeichnen
        var trackNumber = 0
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)   // App und Rechte in Ruhe ankommen lassen
            log("=== TEST startet: \(steps.joined(separator: ",")) – Diagnose für \(diag) Wechsel")
            Controller.shared.debugSwitchesLeft = diag
            for step in steps {
                if step.lowercased() == "settings" {  // Einstellungsfenster öffnen (bleibt es im Würfel sichtbar?)
                    SettingsWindow.shared.show(menu: nil)
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }
                if step.lowercased().hasPrefix("app.") {   // wie ein Klick auf das Programm im Dock (z. B. app.Terminal)
                    let name = step.dropFirst(4).lowercased()
                    await waitWhileBusy()
                    if let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName?.lowercased() == name }) {
                        log("TEST: \(step), Desktop \(AppFollower.shared.desktopIndex(of: app).map { String($0 + 1) } ?? "– (hier oder kein Fenster)")")
                        await AppFollower.shared.follow(app, reason: "Test")
                    } else { log("TEST: Programm \(name) läuft nicht") }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    continue
                }
                if step.lowercased() == "back" {      // „Zurück zum letzten Desktop“ testen
                    await waitWhileBusy()
                    log("TEST: Schritt back")
                    Controller.shared.goBack(move: false)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    await waitWhileBusy()
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    continue
                }
                var command: Command?
                switch step.lowercased() {
                case "left": command = .left
                case "right": command = .right
                case "up": command = .up
                case "down": command = .down
                default:
                    if let n = Int(step), n >= 1 { command = .index(n - 1) }
                }
                guard let command else { log("TEST: unbekannter Schritt „\(step)“"); continue }
                await waitWhileBusy()
                log("TEST: Schritt \(step)")
                let meter = meterOn ? FrameMeter() : nil
                await meter?.start()
                var trackers: [EdgeTracker] = []
                if trackOn {
                    trackNumber += 1
                    for screen in includedScreens() {
                        let tracker = EdgeTracker()
                        await tracker.start(screen: screen)
                        trackers.append(tracker)
                    }
                }
                Controller.shared.handle(command)
                try? await Task.sleep(nanoseconds: 300_000_000)
                await waitWhileBusy()
                if let meter { await meter.stopAndReport() }
                if !trackers.isEmpty {
                    log(String(format: "SPUR %d: Bewegung ab %.4f, Dauer %.4f", trackNumber, Controller.shared.lastMotionStart, Controller.shared.lastMotionDuration))
                    for (index, tracker) in trackers.enumerated() { await tracker.stop(name: "spur-\(trackNumber)-monitor\(index + 1)") }
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
            log("=== TEST fertig")
            // Einstellungen, die nur für den Test mitgegeben wurden (z. B. -transition slide), gelten sonst
            // weiter, solange die App läuft, und überdecken die eigenen Einstellungen → sauber neu starten
            let overrides = args.dropFirst().contains { $0.hasPrefix("-") && !$0.hasPrefix("--") }
            if overrides {
                log("TEST: App wird ohne Test-Einstellungen neu gestartet")
                let relaunch = Process()
                relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
                relaunch.arguments = ["-c", "sleep 1; open -a \"\(Bundle.main.bundlePath)\""]
                try? relaunch.run()
                NSApp.terminate(nil)
            }
        }
    }

    private static func waitWhileBusy() async {
        var waited = 0
        while Controller.shared.busy && waited < 300 {   // höchstens 30 s
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
    }
}

/// Misst den tatsächlichen Bildtakt auf dem Bildschirm: ScreenCaptureKit liefert nur dann ein
/// „fertiges“ Bild, wenn sich der Bildschirminhalt geändert hat. Fehlen während der Animation
/// Bilder, steht der Würfel kurz – genau das sieht man als Ruckler.
final class FrameMeter: NSObject, SCStreamOutput, @unchecked Sendable {
    private var stream: SCStream?
    private let lock = NSLock()
    private var times: [Double] = []       // Sekunden (mach-Zeit) der geänderten Bilder
    private var small: [(time: Double, cells: [UInt8])] = []   // jedes Bild stark verkleinert (Blitzer-Suche)
    private var pictures: [Double: CGImage] = [:]   // die Bilder selbst (klein), um einen Blitzer ansehen zu können
    private let queue = DispatchQueue(label: "de.qbert.CubeSpaces.meter")

    static func seconds(_ mach: UInt64) -> Double {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(mach) * Double(info.numer) / Double(info.denom) / 1e9
    }

    func start() async {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else { log("Bildtakt: keine Aufnahme möglich"); return }
        let config = SCStreamConfiguration()
        config.width = 480
        config.height = 270
        config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.queueDepth = 8
        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: nil)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await s.startCapture()
            stream = s
        } catch {
            log("Bildtakt: Start fehlgeschlagen – \(error.localizedDescription)")
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let list = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let info = list.first,
              let raw = info[.status] as? Int, raw == SCFrameStatus.complete.rawValue else { return }
        let t = (info[.displayTime] as? UInt64).map(FrameMeter.seconds) ?? CACurrentMediaTime()
        let cells = sampleBuffer.imageBuffer.map(FrameMeter.shrink) ?? []
        let picture = sampleBuffer.imageBuffer.flatMap(FrameMeter.copy)
        lock.lock(); times.append(t); small.append((t, cells)); pictures[t] = picture; lock.unlock()
    }

    private static func copy(_ buffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        // makeImage() legt eine eigene Kopie an, der Puffer darf danach wiederverwendet werden
        return CGContext(data: base, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                         bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }

    /// Bild auf 32×18 Helligkeitswerte verkleinern (Mittel über je 15×15 Punkte)
    private static func shrink(_ buffer: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferGetWidth(buffer) >= 480, CVPixelBufferGetHeight(buffer) >= 270 else { return [] }
        var out: [UInt8] = []
        out.reserveCapacity(32 * 18)
        for cy in 0..<18 {
            for cx in 0..<32 {
                var sum = 0
                for y in stride(from: cy * 15, to: cy * 15 + 15, by: 3) {
                    for x in stride(from: cx * 15, to: cx * 15 + 15, by: 3) {
                        let p = y * row + x * 4
                        sum += Int(bytes[p]) + 2 * Int(bytes[p + 1]) + Int(bytes[p + 2])
                    }
                }
                out.append(UInt8(sum / 100))
            }
        }
        return out
    }

    /// Blitzer: ein bis vier Bilder weichen ab, danach sieht es wieder aus wie davor.
    private func reportFlashes(_ frames: [(time: Double, cells: [UInt8])], clock: (Double) -> String) {
        func changed(_ a: [UInt8], _ b: [UInt8]) -> Int {
            guard a.count == b.count, !a.isEmpty else { return 0 }
            return zip(a, b).filter { abs(Int($0) - Int($1)) > 12 }.count
        }
        var found = 0
        var i = 1
        while i < frames.count - 1 {
            var hit = 0
            if changed(frames[i - 1].cells, frames[i].cells) >= 6 {
                for k in 1...4 where i + k < frames.count {
                    if frames[i + k].time - frames[i].time > 0.12 { break }
                    if changed(frames[i - 1].cells, frames[i + k].cells) <= 1 { hit = k; break }
                }
            }
            if hit > 0 {
                found += 1
                let before = frames[i - 1].cells.reduce(0) { $0 + Int($1) } / 576
                let during = frames[i].cells.reduce(0) { $0 + Int($1) } / 576
                log(String(format: "Blitzer: um %@ für %.0f ms, %d %% der Fläche, Helligkeit %d → %d", clock(frames[i].time),
                           (frames[i + hit].time - frames[i].time) * 1000,
                           changed(frames[i - 1].cells, frames[i].cells) * 100 / 576, before, during))
                if changed(frames[i - 1].cells, frames[i].cells) >= 12 {
                    let stamp = clock(frames[i].time).replacingOccurrences(of: ":", with: "").replacingOccurrences(of: ".", with: "-")
                    for (name, k) in [("a-davor", i - 1), ("b-blitz", i), ("c-danach", i + hit)] {
                        if let image = lock.withLock({ pictures[frames[k].time] }) { saveDebugImage(image, name: "blitzer-\(stamp)-\(name)") }
                    }
                    log("Blitzer: Bilder gespeichert (CubeSpaces-Diagnose/blitzer-\(stamp)-*)")
                }
                i += hit
            }
            i += 1
        }
        if found == 0 { log("Blitzer: keine gefunden (\(frames.count) Bilder geprüft)") }
    }

    /// Sprünge vor dem Bewegungsbeginn: Dort darf sich nichts ändern, denn das Foto soll aussehen wie der Desktop.
    private func reportJumps(_ frames: [(time: Double, cells: [UInt8])], motion: Double) {
        let still = frames.filter { $0.time < motion - 0.002 && $0.cells.count == 576 }
        guard still.count > 1, let first = still.first, let last = still.last else { return }
        var lines = 0
        for i in 1..<still.count {
            let a = still[i - 1].cells, b = still[i].cells
            let hits = (0..<576).filter { abs(Int(a[$0]) - Int(b[$0])) > 3 }
            guard !hits.isEmpty, lines < 12 else { continue }
            lines += 1
            let xs = hits.map { $0 % 32 }, ys = hits.map { $0 / 32 }
            let peak = hits.map { Int(b[$0]) - Int(a[$0]) }.max { abs($0) < abs($1) } ?? 0
            log(String(format: "Sprung: %.0f ms vor der Bewegung, %d von 576 Feldern, stärkste Änderung %+d, Bereich x %d–%d %% y %d–%d %%",
                       (motion - still[i].time) * 1000, hits.count, peak,
                       xs.min()! * 100 / 32, (xs.max()! + 1) * 100 / 32, ys.min()! * 100 / 18, (ys.max()! + 1) * 100 / 18))
        }
        let total = (0..<576).map { Int(last.cells[$0]) - Int(first.cells[$0]) }
        let peak = total.max { abs($0) < abs($1) } ?? 0
        log(String(format: "Sprung: Desktop gegen Foto insgesamt: im Mittel %+.2f, höchstens %+d (von 255)", Double(total.reduce(0, +)) / 576, peak))
    }

    func stopAndReport() async {
        try? await stream?.stopCapture()
        stream = nil
        let list = lock.withLock { times.sorted() }
        guard list.count > 10 else { log("Bildtakt: zu wenige Bilder (\(list.count))"); return }
        // Uhrzeit für die Lücken, damit man sie neben die übrigen Protokollzeilen legen kann
        let nowMach = FrameMeter.seconds(mach_absolute_time())
        let now = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        func clock(_ t: Double) -> String { formatter.string(from: now.addingTimeInterval(t - nowMach)) }
        reportJumps(lock.withLock { small.sorted { $0.time < $1.time } }, motion: await Controller.shared.lastMotionStart)
        reportFlashes(lock.withLock { small.sorted { $0.time < $1.time } }, clock: clock)
        // Nur die Zeit, in der sich etwas bewegt: vom ersten bis zum letzten geänderten Bild
        var gaps: [(Double, Double)] = []
        for i in 1..<list.count {
            let gap = list[i] - list[i - 1]
            if gap > 0.025 && gap < 1.0 { gaps.append((list[i - 1], gap)) }
        }
        let span = list.last! - list.first!
        let fps = Double(list.count - 1) / max(0.001, span)
        let worst = gaps.map { $0.1 }.max() ?? 0
        log(String(format: "Bildtakt: %d Bilder in %.2f s = %.0f fps, %d Lücken > 25 ms, längste %.0f ms (Beginn %@)",
                   list.count, span, fps, gaps.count, worst * 1000, clock(list.first!)))
        for (start, gap) in gaps.filter({ $0.0 - list.first! > 0.3 || gaps.count <= 12 }).prefix(12) {
            log(String(format: "Bildtakt: Lücke %.0f ms nach %@ (%.0f ms nach Beginn)",
                       gap * 1000, clock(start), (start - list.first!) * 1000))
        }
    }
}

/// Zeichnet einen schmalen waagerechten Streifen in der Bildschirmmitte in jedem Bild mit (volle Breite, Mittel aus
/// 8 Zeilen). Daraus lässt sich ablesen, wo die Würfelkante wann wirklich stand – also auch ungleichmäßige
/// Bewegung, bei der gar kein Bild fehlt. Datei: Breite (Int64), dann je Bild Zeit (Float64) + Breite × UInt8.
final class EdgeTracker: NSObject, SCStreamOutput, @unchecked Sendable {
    private var stream: SCStream?
    private let lock = NSLock()
    private var data = Data()
    private var width = 0
    private let queue = DispatchQueue(label: "de.qbert.CubeSpaces.track", qos: .userInitiated)

    @MainActor func start(screen: NSScreen) async {
        let id = screen.displayID
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == id }) else { return }
        width = display.width
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: 0, y: CGFloat(display.height / 2 - 4), width: CGFloat(display.width), height: 8)
        config.width = display.width
        config.height = 8
        config.minimumFrameInterval = CMTime(value: 1, timescale: 240)
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.queueDepth = 8
        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: nil)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await s.startCapture()
            stream = s
        } catch { log("Spur: Start fehlgeschlagen – \(error.localizedDescription)") }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let list = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let info = list.first, let raw = info[.status] as? Int, raw == SCFrameStatus.complete.rawValue,
              let mach = info[.displayTime] as? UInt64, let buffer = sampleBuffer.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetWidth(buffer) >= width, CVPixelBufferGetHeight(buffer) >= 8 else { return }
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        var line = [UInt8](repeating: 0, count: width)
        for x in 0..<width {
            var sum = 0
            for y in 0..<8 {
                let p = y * row + x * 4
                sum += Int(bytes[p]) + 2 * Int(bytes[p + 1]) + Int(bytes[p + 2])
            }
            line[x] = UInt8(sum / 32)
        }
        var t = FrameMeter.seconds(mach)
        lock.lock()
        withUnsafeBytes(of: &t) { data.append(contentsOf: $0) }
        data.append(contentsOf: line)
        lock.unlock()
    }

    func stop(name: String) async {
        try? await stream?.stopCapture()
        stream = nil
        var w = Int64(width)
        var out = Data()
        withUnsafeBytes(of: &w) { out.append(contentsOf: $0) }
        out.append(lock.withLock { data })
        try? FileManager.default.createDirectory(at: debugFolder, withIntermediateDirectories: true)
        try? out.write(to: debugFolder.appendingPathComponent(name + ".bin"))
    }
}
#endif
