// CubeSpaces – Overlay.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import Metal
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers
import IOSurface

// MARK: - Overlay mit Würfel
//
// Jeder Monitor hat ein eigenes Overlay-Fenster mit demselben Aufbau wie in Version 1.0:
// root (Perspektive) → cube (3D) → Seiten mit Bild.
// Großer Würfel: Die Seiten sind so groß wie alle Monitore zusammen (zusammengesetztes Bild),
// jedes Fenster zeigt seinen Ausschnitt, der Fluchtpunkt liegt in der Mitte aller Monitore.

typealias ScreenImage = (frame: CGRect, image: CGImage)

/// Setzt die Bilder mehrerer Monitore zu einem großen Bild zusammen.
func compositeImage(_ images: [ScreenImage], scene: CGRect) -> CGImage? {
    if images.count == 1 { return images[0].image }
    guard let first = images.first else { return nil }
    let scale = images.map { CGFloat($0.image.width) / $0.frame.width }.max() ?? 1
    let width = Int((scene.width * scale).rounded()), height = Int((scene.height * scale).rounded())
    let space = first.image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.interpolationQuality = .high
    for item in images {
        let rect = CGRect(x: (item.frame.minX - scene.minX) * scale, y: (item.frame.minY - scene.minY) * scale,
                          width: item.frame.width * scale, height: item.frame.height * scale)
        ctx.draw(item.image, in: rect)
    }
    return ctx.makeImage()
}

/// Legt ein Bild in einer IOSurface ab (Grafikspeicher, den Core Animation direkt verwendet).
/// Wird so ein Speicher als Ebeneninhalt gesetzt, muss nichts mehr hochgeladen werden – das Einsetzen
/// des großen Bildes mitten in der Bewegung kostet dann keinen Bildausfall.
func surfaceFor(_ image: CGImage) -> IOSurface? {
    let width = image.width, height = image.height
    let bytesPerRow = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * 4)
    let props: [IOSurfacePropertyKey: Any] = [
        .width: width, .height: height, .bytesPerElement: 4, .bytesPerRow: bytesPerRow,
        .pixelFormat: 0x42475241,   // 'BGRA'
    ]
    guard let surface = IOSurface(properties: props) else { return nil }
    surface.lock(options: [], seed: nil)
    defer { surface.unlock(options: [], seed: nil) }
    let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: surface.bytesPerRow, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    // Farbprofil mitgeben, damit die Farben genauso erscheinen wie beim normalen Bild
    if let icc = space.copyICCData() {
        IOSurfaceSetValue(surface, kIOSurfaceColorSpace, icc)
    }
    return surface
}

private let uploadDevice = MTLCreateSystemDefaultDevice()
private let uploadQueue = uploadDevice?.makeCommandQueue()

/// Wie surfaceFor, aber das Bild liegt danach schon FERTIG im Speicher der Grafikkarte (6.08).
/// Vorher holte es sich die Fensterverwaltung erst beim ersten Anzeigen – bei 120 Hz gemessen: 17–25 ms Stillstand
/// bei jedem Wechsel, mitten im Hineinzoomen. Streifenweise, damit der laufende Würfel dazwischen drankommt.
/// Nur im Hintergrund aufrufen (wartet auf die Grafikkarte).
func uploadedSurfaceFor(_ image: CGImage, pause: UInt32 = 5000) -> IOSurface? {
    guard let source = surfaceFor(image) else { return nil }
    guard UserDefaults.standard.bool(forKey: "gpuUpload"), let device = uploadDevice, let queue = uploadQueue else { return source }
    let width = image.width, height = image.height
    let props: [IOSurfacePropertyKey: Any] = [
        .width: width, .height: height, .bytesPerElement: 4,
        .bytesPerRow: IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * 4), .pixelFormat: 0x42475241,
    ]
    guard let target = IOSurface(properties: props) else { return source }
    let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    texture.usage = [.shaderRead, .renderTarget]
    texture.storageMode = device.hasUnifiedMemory ? .shared : .managed
    guard let from = device.makeTexture(descriptor: texture, iosurface: source, plane: 0),
          let to = device.makeTexture(descriptor: texture, iosurface: target, plane: 0) else { return source }
    let strip = 180
    var y = 0
    while y < height {
        let rows = min(strip, height - y)
        guard let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return source }
        blit.copy(from: from, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: y, z: 0),
                  sourceSize: MTLSize(width: width, height: rows, depth: 1),
                  to: to, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: y, z: 0))
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        if buffer.status == .error { return source }
        y += rows
        if y < height { usleep(pause) }   // dem laufenden Würfel Luft lassen
    }
    if let icc = (image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!).copyICCData() {
        IOSurfaceSetValue(target, kIOSurfaceColorSpace, icc)
    }
    return target
}

func smoothstep(_ t: Double) -> Double {
    let x = max(0, min(1, t))
    return x * x * (3 - 2 * x)
}

/// Kameraabstand (0…1), bei dem die sichtbare Größe um den Anteil q von „ganz groß“ nach „ganz klein“ gegangen ist.
/// depth: größter Abstand im Verhältnis zum Augenabstand (sichtbare Größe = 1 / (1 + depth · Abstand)).
func zoomDistance(_ q: Double, depth: Double) -> Double {
    guard depth > 0.0001 else { return q }
    let smallest = 1 / (1 + depth)
    let size = 1 - (1 - smallest) * max(0, min(1, q))
    return (1 / size - 1) / depth
}

/// Verlauf mit Schwung: läuft etwas über das Ziel hinaus und federt zurück (amount 0 = wie smoothstep).
func swingstep(_ t: Double, amount: Double) -> Double {
    let x = max(0, min(1, t))
    guard amount > 0.001 else { return smoothstep(x) }
    // „Back“-Kurve (ease-in-out), Überschwingen etwa amount × 10 %
    let c = 1.70158 * amount * 1.525
    if x < 0.5 {
        let y = 2 * x
        return y * y * ((c + 1) * y - c) / 2
    }
    let y = 2 * x - 2
    return (y * y * ((c + 1) * y + c) + 2) / 2
}

/// Dunkelblauer, radialer Hintergrund (in reduzierter Auflösung, wird hochskaliert).
func backdropImage(size: CGSize, center: CGPoint, radius: CGFloat) -> CGImage? {
    let factor: CGFloat = 0.25
    let width = max(1, Int(size.width * factor)), height = max(1, Int(size.height * factor))
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
          let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    colors: [CGColor(red: 0.16, green: 0.18, blue: 0.32, alpha: 1),
                                             CGColor(red: 0.02, green: 0.02, blue: 0.05, alpha: 1)] as CFArray,
                                    locations: [0, 1])
    else { return nil }
    ctx.setFillColor(CGColor(red: 0.02, green: 0.02, blue: 0.05, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let c = CGPoint(x: center.x * factor, y: center.y * factor)
    ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius * factor,
                           options: [.drawsAfterEndLocation])
    return ctx.makeImage()
}

/// Angaben, um alle Würfelseiten mit Desktops zu belegen (Würfel mit Nachbarn / Prisma).
struct RingInfo {
    let from: Int                 // Desktop vor dem Wechsel (0-basiert)
    let target: Int               // Ziel-Desktop
    let count: Int                // Anzahl Desktops
    let cols: Int                 // Grid-Spalten
    let images: [Int: CGImage]    // Vorschaubilder der übrigen Desktops

    /// Nachbar im Grid (ohne Rundlauf), nil außerhalb
    func neighbor(_ index: Int, dx: Int, dy: Int) -> Int? {
        let c = cols > 0 ? cols : 1
        let col = index % c + dx, row = index / c + dy
        guard col >= 0, col < c, row >= 0 else { return nil }
        let i = row * c + col
        return i < count ? i : nil
    }
}

@MainActor var polygonCapCache: (picture: CGImage?, corners: Int, side: CGFloat, result: CGImage)?

/// Deckel des Prismas, fertig als Vieleck mit durchsichtigen Ecken. Bis 6.10 schnitt eine Maske das Vieleck aus:
/// Damit rechnete macOS den riesigen Deckel (samt Innenseite und Spiegelbild) in jedem Bild neu in ein
/// Zwischenbild – gemessen auf dem iMac Pro bei 120 Hz nur 88 statt 114 Bilder je Wechsel.
@MainActor func polygonCap(picture: CGImage?, outline: CGPath, side: CGFloat, corners: Int) -> CGImage? {
    if let c = polygonCapCache, c.picture === picture, c.corners == corners, c.side == side { return c.result }
    let pixels = 2048
    let space = picture?.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard side > 0, let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                                | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    let scale = CGFloat(pixels) / side
    context.scaleBy(x: scale, y: scale)
    context.addPath(outline)
    context.clip()
    if let picture {
        let w = CGFloat(picture.width), h = CGFloat(picture.height)
        let fill = max(side / w, side / h)      // wie .resizeAspectFill
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: (side - w * fill) / 2, y: (side - h * fill) / 2, width: w * fill, height: h * fill))
    } else {
        context.setFillColor(NSColor(calibratedWhite: 0.12, alpha: 0.92).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    }
    guard let result = context.makeImage() else { return nil }
    polygonCapCache = (picture, corners, side, result)
    return result
}

/// Bild für den Deckel. Wird nach jedem Wechsel im Hintergrund bereitgelegt (5.93: Laden beim Würfelaufbau
/// kostete bis zu 0,2 s).
@MainActor var currentCapWallpaper: CGImage?
@MainActor var capWallpaperRun = 0
@MainActor var capLogCount = 0

/// Seit 6.00 kommt das Deckelbild nur noch vom echten Bildschirm. Die Bilddatei, die macOS als Hintergrund
/// nennt, wird nicht mehr benutzt: Auf dem Mac mini zeigte der Deckel ein Bild, das kein Desktop hatte (Wald).
@MainActor func prewarmCapWallpaper() {
    guard UserDefaults.standard.string(forKey: "capStyle") == "wallpaper",
          !Controller.shared.busy, let screen = NSScreen.screens.first else { return }
    capWallpaperRun += 1
    let run = capWallpaperRun
    let displayID = screen.displayID
    let colorSpace = screen.colorSpace?.cgColorSpace
    Task { @MainActor in
        let photo = await photographWallpaper(displayID: displayID, colorSpace: colorSpace)
        // inzwischen wird gewechselt oder ein neuerer Durchlauf ist unterwegs → verwerfen
        guard run == capWallpaperRun, !Controller.shared.busy, let photo else { return }
        currentCapWallpaper = photo
    }
}

/// Fotografiert den Hintergrund (alle Fenster unterhalb der Schreibtischsymbole) UND den ganzen Bildschirm und
/// vergleicht beide dort, wo kein Programmfenster liegt. Passt der Hintergrund nicht zum sichtbaren
/// Schreibtisch, kommt das Foto des ganzen Desktops in den Deckel – nie ein Bild, das es nicht gibt.
@MainActor func photographWallpaper(displayID: CGDirectDisplayID, colorSpace: CGColorSpace?) async -> CGImage? {
    guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
          let display = content.displays.first(where: { $0.displayID == displayID }) else {
        log("Deckelbild: Bildschirminhalt nicht lesbar")
        return nil
    }
    let config = SCStreamConfiguration()
    config.width = 1024
    config.height = max(1, Int((1024 * CGFloat(display.height) / CGFloat(max(1, display.width))).rounded()))
    config.showsCursor = false

    // Nach Ebene statt nach Namen wählen: erfasst auch bewegte Hintergründe
    let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
    let onDisplay = content.windows.filter { $0.isOnScreen && $0.frame.intersects(display.frame) }
    let backgrounds = onDisplay.filter { $0.windowLayer < iconLevel }
    let me = content.applications.filter { $0.processID == getpid() }

    let desktop = try? await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(display: display, excludingApplications: me, exceptingWindows: []), configuration: config)
    var background: CGImage?
    if !backgrounds.isEmpty {
        background = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, including: backgrounds), configuration: config)
    }
    var covers: [CGRect] = []
    let area = display.frame
    for window in onDisplay where window.windowLayer == 0 && window.owningApplication?.processID != getpid() {
        let f = window.frame
        covers.append(CGRect(x: (f.minX - area.minX) / area.width, y: (f.minY - area.minY) / area.height,
                             width: f.width / area.width, height: f.height / area.height))
    }
    var match: Double?
    if let background, let desktop { match = pictureMatch(background, desktop, ignoring: covers) }
    if UserDefaults.standard.bool(forKey: "capTestMismatch") { match = 0 }   // nur für den Testlauf

    let usable = background.map { averageBrightness($0) >= 1 } ?? false
    let trusted = usable && (match ?? 1) >= 0.5
    if capLogCount < 12 || !trusted {
        capLogCount += 1
        var list: [String] = []
        for window in backgrounds {
            let owner = window.owningApplication?.applicationName ?? "?"
            let size = "\(Int(window.frame.width))x\(Int(window.frame.height))"
            list.append("\(owner)/\(window.title ?? "–")/Ebene \(window.windowLayer)/\(size)")
        }
        let source = trusted ? "Hintergrund" : "ganzer Desktop"
        let matchText = match.map { String(format: "%.0f %%", $0 * 100) } ?? "nicht prüfbar (verdeckt)"
        let windowText = list.isEmpty ? "keine" : list.joined(separator: " | ")
        log("Deckelbild: \(source) genommen, Übereinstimmung \(matchText), Hintergrundfenster: \(windowText)")
    }
    guard let image = trusted ? background : desktop, averageBrightness(image) >= 1 else { return nil }
    guard let colorSpace else { return image }
    return image.copy(colorSpace: colorSpace) ?? image
}

/// Anteil (0…1) der Felder, in denen zwei Bilder fast dieselbe Farbe haben. `covers`: verdeckte Bereiche
/// (0…1, Ursprung oben links). nil, wenn zu wenig freie Fläche zum Vergleichen bleibt.
func pictureMatch(_ a: CGImage, _ b: CGImage, ignoring covers: [CGRect]) -> Double? {
    let w = 64, h = 36
    func pixels(_ image: CGImage) -> [UInt8]? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: w * h * 4))
    }
    guard let pa = pixels(a), let pb = pixels(b) else { return nil }
    var free = 0, same = 0
    for y in 0..<h {
        for x in 0..<w {
            let cell = CGRect(x: CGFloat(x) / CGFloat(w), y: CGFloat(y) / CGFloat(h), width: 1 / CGFloat(w), height: 1 / CGFloat(h))
            // Rand mit ausnehmen: Fensterschatten
            if covers.contains(where: { $0.insetBy(dx: -0.015, dy: -0.025).intersects(cell) }) { continue }
            free += 1
            let i = (y * w + x) * 4
            if (0..<3).allSatisfy({ abs(Int(pa[i + $0]) - Int(pb[i + $0])) <= 24 }) { same += 1 }
        }
    }
    return free >= 60 ? Double(same) / Double(free) : nil
}

@MainActor
final class Overlay {
    let window: NSWindow
    let root: CALayer
    let cube = CATransformLayer()
    let oldFace = CALayer()
    let newFace = CALayer()
    let backFace = CALayer()         // Glas-Seiten für den transparenten Modus
    let farFace = CALayer()
    let topCap = CALayer()           // Deckel oben/unten (bzw. links/rechts bei Drehung nach oben/unten)
    let bottomCap = CALayer()
    var useCaps = false
    var extraFaces: [CALayer] = []   // weitere Desktops auf den übrigen Seiten
    // Innenseiten bei Transparenz (Prisma/Nachbarn): werden VOR dem Würfel gezeichnet. Bei einem
    // konvexen Körper überdecken sich die hinteren Seiten untereinander nie, die vorderen auch nicht –
    // so stimmt die Reihenfolge immer, ohne Flimmern und ohne Streifen an den Kanten.
    let innerCube = CATransformLayer()
    var innerFaces: [CALayer] = []
    var edgeFaces: [CALayer] = []        // Seiten mit Glaskanten (Linie nur während des Herauszoomens)
    var newInnerPicture: CALayer?        // Innenseite der neuen Seite (für das nachgereichte Bild)
    var shape = "cube"               // "cube" (zwei Seiten), "neighbors", "prism"
    let mirror = CATransformLayer()  // Spiegelung unter dem Würfel
    let oldMirror = CALayer()
    let newMirror = CALayer()
    var mirrorExtras: [CALayer] = []     // Spiegelbilder der übrigen Seiten (Nachbarn/Prisma)
    var mirrorCaps: [CALayer] = []       // Spiegelbilder der Deckel
    let screenFrame: CGRect
    let scene: CGRect                // Bereich des Würfels in Bildschirmkoordinaten
    let focus: CGPoint               // Punkt, auf den der Würfel beim Herauszoomen zuläuft (Bildschirmkoordinaten)

    var keyframes: [NSValue] = []
    var mirrorKeyframes: [NSValue] = []
    var finalTransform = CATransform3DIdentity
    var finalMirrorTransform = CATransform3DIdentity
    var transparency: CGFloat = 0
    var totalDuration: Double = 0.4
    var fadeIn: Double = 0.3
    var zoomActive = false
    var rotationWindow: (start: Double, end: Double) = (0, 1)
    var transition = "cube"
    var useMirror = false
    var zoomEye = 1.0, zoomDepth = 0.0, zoomSeconds = 0.0   // für den Zeitpunkt des scharfen Bildes
    var passive = false              // gehört zu einem gemeinsamen Fenster eines anderen Overlays → nichts zeigen
    var oldImage: CGImage?           // Standbild vor dem Wechsel
    var newImage: CGImage?           // Bild nach dem Wechsel (für das Ende)

    /// frame: Bereich des Fensters (ein Monitor oder – bei gemeinsamen Spaces – alle Monitore zusammen)
    init(frame: CGRect, scene: CGRect, focus: CGPoint) {
        screenFrame = frame
        self.scene = scene
        self.focus = focus
        window = NSWindow(contentRect: frame, styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.ignoresMouseEvents = true
        // Durchsichtig statt schwarz: Zeigt macOS das Fenster einen Moment vor seinem Inhalt, sieht man
        // weiter den Desktop und kein schwarzes Aufblitzen. Der Inhalt selbst ist deckend.
        let clearCover = UserDefaults.standard.bool(forKey: "clearCover")
        window.isOpaque = !clearCover
        window.backgroundColor = clearCover ? .clear : .black
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none

        // Container von Anfang an: ohne den
        // Fensterinhalt mitten im Wechsel umzuhängen (das ließ den Desktop kurz aufblitzen)
        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        let view = NSView(frame: container.bounds)
        view.autoresizingMask = [.width, .height]
        let layer = CALayer()
        view.layer = layer
        view.wantsLayer = true
        container.addSubview(view)
        window.contentView = container
        root = layer
        window.setFrame(frame, display: false)
    }

    /// Fluchtpunkt relativ zum Bezugspunkt (anchorPoint) des Fenster-Layers.
    /// Achtung: AppKit setzt den anchorPoint des View-Layers auf (0,0) = linke untere Ecke.
    var focusOffset: CGPoint {
        let anchor = CGPoint(x: root.anchorPoint.x * root.bounds.width,
                             y: root.anchorPoint.y * root.bounds.height)
        return CGPoint(x: focus.x - screenFrame.minX - anchor.x,
                       y: focus.y - screenFrame.minY - anchor.y)
    }

    func showStatic(_ image: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.backgroundColor = NSColor.black.cgColor
        let size = scene.size
        let local = CGRect(x: scene.minX - screenFrame.minX, y: scene.minY - screenFrame.minY,
                           width: size.width, height: size.height)

        for container in [cube, mirror] {
            container.bounds = CGRect(origin: .zero, size: size)
            container.position = CGPoint(x: local.midX, y: local.midY)
        }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        for face in [oldFace, newFace, backFace, farFace, oldMirror, newMirror] {
            face.bounds = CGRect(origin: .zero, size: size)
            face.position = center
            face.contentsGravity = .resize
            face.isDoubleSided = false
            face.masksToBounds = true
            face.allowsEdgeAntialiasing = true
            face.minificationFilter = .trilinear   // Mipmaps: verkleinerte Bilder ohne flimmernde Säume
        }
        oldImage = image
        if passive { window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1) }
        oldFace.contents = image
        cube.addSublayer(oldFace)
        root.addSublayer(cube)
        CATransaction.commit()
        window.orderFrontRegardless()
    }

    /// Schritt 1: Szene aufbauen (neue Seite schon an ihrem Platz) und Bewegung vorberechnen.
    func prepare(to image: CGImage, direction: Direction, perspective: Double,
                 zoomAmount: Double, transparencyAmount: Double,
                 rotationTime: Double, zoomTime: Double, ring: RingInfo? = nil) {
        newImage = image
        if passive { return }
        // Zeitmessung der einzelnen Abschnitte (fürs Protokoll – zeigt, wo die Aufbauzeit hingeht)
        let prepBegin = CACurrentMediaTime()
        var marks: [String] = []
        func mark(_ name: String) { marks.append(String(format: "%@ %.0f", name, (CACurrentMediaTime() - prepBegin) * 1000)) }
        defer { mark("Ende"); log("Aufbau (ms): " + marks.joined(separator: " · ")) }
        let defaults = UserDefaults.standard
        transition = defaults.string(forKey: "transition") ?? "cube"
        let isCube = !["flip", "slide", "fade"].contains(transition)
        // Form des Würfels: nur beim Würfel-Übergang und wenn Vorschaubilder passen
        shape = isCube && ring != nil ? (defaults.string(forKey: "cubeShape") ?? "cube") : "cube"
        if shape == "prism", (ring?.count ?? 0) < 3 { shape = "cube" }
        if shape != "neighbors" && shape != "prism" { shape = "cube" }
        let size = scene.size
        let prism = shape == "prism"
        let horizontal = prism || direction == .left || direction == .right
        let extent = horizontal ? size.width : size.height
        // Prisma: Desktops im Ring, Abstand Mitte → Seite (Apothem) für N Seiten
        let ringCount = ring?.count ?? 4
        let stepAngle = 2 * CGFloat.pi / CGFloat(max(3, ringCount))
        var delta = 0
        if prism, let r = ring {
            delta = ((r.target - r.from) % r.count + r.count) % r.count
            if delta > r.count / 2 { delta -= r.count }   // kürzester Weg im Ring
            if delta == 0 { delta = 1 }
        }
        let depth = prism ? size.width / (2 * tan(.pi / CGFloat(ringCount))) : extent / 2
        let s: CGFloat
        if prism {
            s = delta >= 0 ? 1 : -1
        } else {
            switch direction {
            case .right, .down: s = 1
            case .left, .up: s = -1
            }
        }
        // Drehwinkel des Würfels für diesen Wechsel
        let turn: CGFloat = prism ? CGFloat(delta) * stepAngle : s * .pi / 2
        let ax: CGFloat = horizontal ? 0 : 1
        let ay: CGFloat = horizontal ? 1 : 0
        let eye = extent * CGFloat(perspective)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Perspektive mit Fluchtpunkt im Fokus (Mitte des Hauptmonitors bzw. der Szene)
        var p = CATransform3DIdentity
        p.m34 = -1.0 / eye
        let d = focusOffset
        root.sublayerTransform = CATransform3DConcat(
            CATransform3DConcat(CATransform3DMakeTranslation(-d.x, -d.y, 0), p),
            CATransform3DMakeTranslation(d.x, d.y, 0))
        // Hintergrund als Bild direkt im Fenster-Layer – liegt immer hinter der 3D-Szene
        if zoomAmount > 0.001 || transparencyAmount > 0.001 {
            let sceneCenter = CGPoint(x: scene.midX - screenFrame.minX, y: scene.midY - screenFrame.minY)
            root.contents = backdropImage(size: screenFrame.size, center: sceneCenter,
                                          radius: max(scene.width, scene.height) * 0.75)
            root.contentsGravity = .resize
        }

        mark("Start")
        // --- Seiten je nach Übergang anordnen
        newFace.contents = image
        newFace.opacity = 1
        newFace.zPosition = 0
        var start = CATransform3DIdentity
        switch transition {
        case "flip":   // Karte umdrehen: neue Seite auf der Rückseite
            oldFace.transform = CATransform3DIdentity
            newFace.transform = CATransform3DMakeRotation(.pi, ax, ay, 0)
        case "slide":  // Schieben: neue Seite liegt daneben
            oldFace.transform = CATransform3DIdentity
            newFace.transform = horizontal
                ? CATransform3DMakeTranslation(s * size.width, 0, 0)
                : CATransform3DMakeTranslation(0, -s * size.height, 0)
        case "fade":   // Überblenden: neue Seite liegt darüber und wird sichtbar
            oldFace.transform = CATransform3DIdentity
            newFace.transform = CATransform3DMakeTranslation(0, 0, 1)
            newFace.opacity = 0
        default:       // Würfel
            transition = "cube"
            oldFace.transform = CATransform3DMakeTranslation(0, 0, depth)
            newFace.transform = CATransform3DTranslate(CATransform3DMakeRotation(turn, ax, ay, 0), 0, 0, depth)
            start = CATransform3DMakeTranslation(0, 0, -depth)
        }
        cube.addSublayer(newFace)

        mark("Seiten")
        // --- Weitere Seiten mit Desktops belegen (Würfel mit Nachbarn / Prisma)
        for layer in extraFaces { layer.removeFromSuperlayer() }
        extraFaces = []
        let glassyPlanned = isCube && transparencyAmount > 0.001
        func addExtraFace(_ picture: CGImage?, _ transform: CATransform3D) {
            let face = CALayer()
            face.bounds = CGRect(origin: .zero, size: size)
            face.position = CGPoint(x: size.width / 2, y: size.height / 2)
            face.contentsGravity = .resize
            face.masksToBounds = true
            face.allowsEdgeAntialiasing = true
            face.minificationFilter = .trilinear   // Mipmaps: verkleinerte Bilder ohne flimmernde Säume
            face.isDoubleSided = glassyPlanned
            if let picture {
                face.contents = picture
            } else {
                face.backgroundColor = glassyPlanned ? NSColor(calibratedWhite: 1, alpha: 0.07).cgColor
                                                     : NSColor(calibratedWhite: 0.12, alpha: 0.92).cgColor
            }
            face.transform = transform
            cube.insertSublayer(face, at: 0)
            extraFaces.append(face)
        }
        if let r = ring, prism {
            for i in 0..<r.count where i != r.from && i != r.target {
                let k = ((i - r.from) % r.count + r.count) % r.count
                addExtraFace(r.images[i], CATransform3DTranslate(
                    CATransform3DMakeRotation(CGFloat(k) * stepAngle, 0, 1, 0), 0, 0, depth))
            }
        } else if let r = ring, shape == "neighbors" {
            let dx = horizontal ? Int(s) : 0
            let dy = horizontal ? 0 : Int(s)
            let back = r.neighbor(r.target, dx: dx, dy: dy)
            let far = r.neighbor(r.from, dx: -dx, dy: -dy)
            addExtraFace(back.flatMap { r.images[$0] },
                         CATransform3DTranslate(CATransform3DMakeRotation(.pi, ax, ay, 0), 0, 0, depth))
            addExtraFace(far.flatMap { r.images[$0] },
                         CATransform3DTranslate(CATransform3DMakeRotation(-turn, ax, ay, 0), 0, 0, depth))
        }

        // --- Prisma: dunkle Rückseite statt durchscheinendem Hintergrund.
        // Die Seiten NICHT verbreitern: Bis 6.11 waren sie 2 bzw. 6 Pixel breiter, damit an den Kanten keine
        // Ritzen entstehen. Dadurch schnitten sie sich gegenseitig – gemessen (iMac Pro, 120 Hz, Zoom 0,5, Sprung
        // 3→1) fehlten 21 von 120 Bildern, ohne Verbreiterung keines. Ritzen sind ohne sie keine zu sehen.
        if prism && !glassyPlanned {
            for face in [oldFace, newFace] + extraFaces { face.backgroundColor = NSColor.black.cgColor }
        }

        mark("Nachbarn")
        // --- Deckel (nur Würfel mit Herauszoomen): liegen quer zur Drehachse und drehen mit.
        //     Beim Würfel mit Nachbarn zeigen sie die Desktops darüber/darunter (bzw. links/rechts).
        topCap.removeFromSuperlayer()
        bottomCap.removeFromSuperlayer()
        for twin in mirrorExtras + mirrorCaps { twin.removeFromSuperlayer() }
        mirrorExtras = []
        mirrorCaps = []
        let capStyle = defaults.string(forKey: "capStyle") ?? "none"
        var neighborCaps: [CGImage?] = [nil, nil]
        if shape == "neighbors", let r = ring {
            let first = horizontal ? r.neighbor(r.from, dx: 0, dy: -1) : r.neighbor(r.from, dx: 1, dy: 0)
            let second = horizontal ? r.neighbor(r.from, dx: 0, dy: 1) : r.neighbor(r.from, dx: -1, dy: 0)
            neighborCaps = [first.flatMap { r.images[$0] }, second.flatMap { r.images[$0] }]
        }
        useCaps = isCube && zoomAmount > 0.001 && (capStyle != "none" || neighborCaps.contains { $0 != nil })
        if useCaps {
            var capSize = horizontal ? CGSize(width: size.width, height: 2 * depth)
                                     : CGSize(width: 2 * depth, height: size.height)
            var outline: CGPath?
            if prism {
                // Vieleck als Deckel: Ecken auf dem Umkreis des Prismas
                let radius = size.width / (2 * sin(.pi / CGFloat(ringCount))) + 3   // leicht über die Kanten
                capSize = CGSize(width: 2 * radius, height: 2 * radius)
                let path = CGMutablePath()
                for k in 0..<ringCount {
                    let phi = .pi / CGFloat(ringCount) + CGFloat(k) * stepAngle
                    let point = CGPoint(x: radius + radius * sin(phi), y: radius + radius * cos(phi))
                    if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                path.closeSubpath()
                outline = path
            }
            let wallpaper = capStyle == "wallpaper" ? currentCapWallpaper : nil
            for (number, (cap, sign)) in [(topCap, CGFloat(1)), (bottomCap, CGFloat(-1))].enumerated() {
                let picture = neighborCaps[number] ?? wallpaper
                if picture == nil && capStyle == "none" { continue }   // kein Nachbar, keine Deckel gewünscht
                cap.bounds = CGRect(origin: .zero, size: capSize)
                cap.position = CGPoint(x: size.width / 2, y: size.height / 2)
                cap.isDoubleSided = true
                cap.masksToBounds = true
                cap.allowsEdgeAntialiasing = true
                cap.minificationFilter = .trilinear   // Mipmaps: verkleinerte Bilder ohne flimmernde Säume
                cap.opacity = 0
                if let outline {
                    // schon als Vieleck zugeschnitten (siehe polygonCap): keine Maske, kein Beschnitt
                    cap.contents = polygonCap(picture: picture, outline: outline, side: capSize.width, corners: ringCount)
                    cap.contentsGravity = .resize
                    cap.backgroundColor = nil
                    cap.borderWidth = 0
                    cap.masksToBounds = false
                } else if let picture {
                    cap.contents = picture
                    cap.contentsGravity = .resizeAspectFill
                    cap.backgroundColor = NSColor.black.cgColor
                    cap.borderWidth = 0
                } else {
                    cap.contents = nil
                    cap.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 0.92).cgColor
                    cap.borderColor = NSColor(calibratedWhite: 1, alpha: 0.18).cgColor
                    cap.borderWidth = max(2, extent / 1200)
                }
                cap.transform = horizontal
                    ? CATransform3DConcat(CATransform3DMakeRotation(-sign * .pi / 2, 1, 0, 0),
                                          CATransform3DMakeTranslation(0, sign * size.height / 2, 0))
                    : CATransform3DConcat(CATransform3DMakeRotation(sign * .pi / 2, 0, 1, 0),
                                          CATransform3DMakeTranslation(sign * size.width / 2, 0, 0))
                cube.insertSublayer(cap, at: 0)
            }
        }

        mark("Deckel")
        // --- Transparenz (nur Würfel)
        transparency = transition == "cube" ? CGFloat(max(0, min(0.9, transparencyAmount))) : 0
        let glassy = transparency > 0.001
        oldFace.isDoubleSided = glassy
        newFace.isDoubleSided = glassy
        if glassy && shape == "cube" {   // bei Nachbarn/Prisma sind die übrigen Seiten echte Desktops
            for face in [backFace, farFace] {
                face.isDoubleSided = true
                face.backgroundColor = NSColor(calibratedWhite: 1, alpha: 0.07).cgColor
                if defaults.bool(forKey: "glassEdges") {
                    face.borderColor = NSColor(calibratedWhite: 1, alpha: 0.35).cgColor
                    face.borderWidth = max(2, extent / 900)
                } else {
                    face.borderWidth = 0
                }
                face.opacity = 0
                cube.insertSublayer(face, at: 0)
            }
            backFace.transform = CATransform3DTranslate(CATransform3DMakeRotation(.pi, ax, ay, 0), 0, 0, depth)
            farFace.transform = CATransform3DTranslate(CATransform3DMakeRotation(-s * .pi / 2, ax, ay, 0), 0, 0, depth)
        }

        mark("Glas")
        // --- Spiegelung (nur bei waagerechter Drehung des Würfels und mit Zoom sichtbar)
        useMirror = defaults.bool(forKey: "reflection") && transition != "fade" && zoomAmount > 0.001
        if useMirror {
            let strength = Float(max(0.05, min(0.6, defaults.double(forKey: "reflectionStrength"))))
            oldMirror.contents = oldFace.contents
            newMirror.contents = image
            oldMirror.transform = oldFace.transform
            newMirror.transform = newFace.transform
            for face in [oldMirror, newMirror] {
                face.isDoubleSided = true   // durch die Spiegelung zeigen die Seiten „nach hinten“
                face.opacity = strength
                mirror.addSublayer(face)
            }
            // Übrige Seiten und Deckel ebenfalls spiegeln (vorher fehlten sie in der Spiegelung)
            let glassyTwin = isCube && transparencyAmount > 0.001
            for face in extraFaces {
                let twin = mirrorTwin(of: face, doubleSided: glassyTwin)
                mirror.insertSublayer(twin, at: 0)
                mirrorExtras.append(twin)
            }
            if useCaps {
                for cap in [topCap, bottomCap] where cap.superlayer != nil {
                    let twin = mirrorTwin(of: cap, doubleSided: glassyTwin)
                    mirror.insertSublayer(twin, at: 0)
                    mirrorCaps.append(twin)
                }
            }
            root.insertSublayer(mirror, below: cube)
        }

        cube.transform = start
        CATransaction.commit()

        mark("Spiegel")
        // --- Bewegung vorberechnen (Zeiten in Sekunden):
        //   Herauszoomen [0, Z]  ·  Übergang mittig  ·  Hineinzoomen [T-Z, T]
        let zoomOn = zoomAmount > 0.001
        let R = max(0.05, rotationTime)
        let Z = zoomOn ? max(0.05, zoomTime) : 0
        let T = zoomOn ? max(R + Z, 2 * Z) : R
        let rotStart = (T - R) / 2
        totalDuration = T
        fadeIn = zoomOn ? Z / T : 0.3
        zoomActive = zoomOn
        rotationWindow = (rotStart / T, (rotStart + R) / T)
        let zoomZ = Double(zoomAmount) * 1.5 * Double(eye)
        zoomEye = Double(eye)
        zoomDepth = zoomZ
        zoomSeconds = Z
        let steps = max(120, Int(T * 240))   // dicht genug, dass zwischen zwei Bildern nie eine Stufe sichtbar wird
        // Neigung (Compiz-Blick von oben) wächst mit dem Herauszoomen; Schwung beim Drehen
        let tiltDegrees = zoomOn && kindAllowsTilt(transition) ? max(-30, min(30, defaults.double(forKey: "tilt"))) : 0
        let tilt = CGFloat(tiltDegrees * .pi / 180)
        let swing = transition == "fade" ? 0 : max(0, min(1, defaults.double(forKey: "swing")))
        let centerZ: CGFloat = transition == "cube" ? -depth : 0
        // Drehachse der Neigung steht quer zur Drehrichtung des Würfels
        let tx: CGFloat = horizontal ? 1 : 0
        let ty: CGFloat = horizontal ? 0 : 1
        func tiltTransform(_ amount: Double) -> CATransform3D {
            guard tilt != 0 else { return CATransform3DIdentity }
            let angle = tilt * CGFloat(amount)   // positiv = Blick von oben (oberer Deckel sichtbar)
            return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(0, 0, -centerZ),
                                                           CATransform3DMakeRotation(angle, tx, ty, 0)),
                                       CATransform3DMakeTranslation(0, 0, centerZ))
        }
        let shift = CGPoint(x: focus.x - scene.midX, y: focus.y - scene.midY)
        // Spiegelebene = fester Boden unter der Szene. Bei Drehung nach oben/unten etwas tiefer,
        // damit der sich drehende Würfel den Boden nicht durchstößt (Ecken ragen bis h/2·√2 hinaus).
        // Der Boden neigt sich mit dem Würfel (wie ein Glastisch, auf dem er steht): So zeigt die Spiegelung
        // wie in echt die Seiten direkt unter dem Würfel, statt des Deckels ganz unten.
        // Bei Drehung nach oben/unten folgt der Boden der jeweils untersten Kante – so liegt das Spiegelbild
        // immer direkt am Würfel an, statt mit großem Abstand darunter zu schweben.
        let vertCube = transition == "cube" && !horizontal
        func mirrorMatrix(_ e: Double) -> CATransform3D {
            var lowest = size.height / 2
            if vertCube {
                let a = turn * CGFloat(e)
                lowest = size.height / 2 * abs(cos(a)) + depth * abs(sin(a))
            }
            let floorY = -lowest - size.height * 0.01
            return CATransform3DConcat(CATransform3DMakeScale(1, -1, 1), CATransform3DMakeTranslation(0, 2 * floorY, 0))
        }
        let kind = transition

        func motion(_ e: Double) -> CATransform3D {
            switch kind {
            case "flip":  return CATransform3DMakeRotation(CGFloat(-Double(s) * .pi * e), ax, ay, 0)
            case "slide": return horizontal
                ? CATransform3DMakeTranslation(-s * size.width * CGFloat(e), 0, 0)
                : CATransform3DMakeTranslation(0, s * size.height * CGFloat(e), 0)
            case "fade":  return CATransform3DIdentity
            default:      return CATransform3DRotate(start, -turn * CGFloat(e), ax, ay, 0)
            }
        }

        // Mit Spiegelung den herausgezoomten Würfel etwas anheben (wie früher beim SceneKit-Weg), damit das
        // Spiegelbild samt Deckel ganz auf den Bildschirm passt und nicht unten abgeschnitten wird
        let lift: CGFloat = (useMirror && zoomOn) ? size.height * 0.2 * (eye + CGFloat(zoomZ)) / eye : 0
        var frames: [NSValue] = []
        var mirrorFrames: [NSValue] = []
        for i in 0...steps {
            let time = T * Double(i) / Double(steps)
            let e = swingstep((time - rotStart) / R, amount: swing)
            var zoomProfile = 0.0
            if zoomOn {
                zoomProfile = time < Z ? smoothstep(time / Z) : (time > T - Z ? smoothstep((T - time) / Z) : 1)
            }
            // 6.06: Nicht der Abstand der Kamera, sondern die SICHTBARE Größe folgt der weichen Kurve. Durch die
            // Perspektive schoss der Würfel vorher in den ersten Bildern los (Rand 17, 47, 70, 86 … Punkte je Bild)
            // und kroch dann nur noch; beim Hineinzoomen bremste er am Ende ebenso abrupt.
            let distance = zoomOn ? zoomDistance(zoomProfile, depth: zoomZ / Double(eye)) : 0
            // beim Herauszoomen gleichzeitig zum Fokus wandern
            let zoomMove = CATransform3DMakeTranslation(shift.x * CGFloat(zoomProfile),
                                                        (shift.y + lift) * CGFloat(zoomProfile),
                                                        CGFloat(-zoomZ * distance))
            let m = CATransform3DConcat(motion(e), tiltTransform(zoomProfile))
            frames.append(NSValue(caTransform3D: CATransform3DConcat(m, zoomMove)))
            if useMirror {
                // erst am Boden spiegeln, dann neigen (der Boden ist Teil der geneigten Szene)
                let mirrored = CATransform3DConcat(CATransform3DConcat(motion(e), mirrorMatrix(e)), tiltTransform(zoomProfile))
                mirrorFrames.append(NSValue(caTransform3D: CATransform3DConcat(mirrored, zoomMove)))
            }
        }
        keyframes = frames
        mirrorKeyframes = mirrorFrames

        mark("Bewegung")
        // --- Innenseiten (nur Transparenz bei Prisma/Nachbarn): vordere Seiten nur von außen sichtbar,
        //     die Innenansicht übernehmen gespiegelte Zwillinge in einer eigenen Ebene darunter
        for twin in innerFaces { twin.removeFromSuperlayer() }
        innerFaces = []
        edgeFaces = []
        newInnerPicture = nil
        innerCube.removeFromSuperlayer()
        let innerVisibility = max(0, min(1, defaults.double(forKey: "innerVisibility")))
        if glassy && shape != "cube" {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            innerCube.bounds = cube.bounds
            innerCube.position = cube.position
            innerCube.transform = cube.transform
            let caps = useCaps ? [topCap, bottomCap].filter { $0.superlayer != nil } : []
            let edges = defaults.bool(forKey: "glassEdges")
            for face in [oldFace, newFace] + extraFaces + caps {
                face.isDoubleSided = false
                // Glaskanten: feine helle Linie an den Rändern der Seiten macht die Form klarer
                let cutOut = prism && caps.contains { $0 === face }   // Vieleck: Rahmen wäre ein Quadrat
                if edges && !cutOut {
                    // Noch unsichtbar: Vor der Bewegung füllt die Seite den ganzen Bildschirm, die Linie
                    // blitzte dort bis 6.01 als heller Rahmen auf. Sichtbar wird sie mit dem Herauszoomen.
                    face.borderColor = NSColor(calibratedWhite: 1, alpha: 0).cgColor
                    face.borderWidth = max(2, extent / 1000)
                    edgeFaces.append(face)
                }
                if innerVisibility < 0.01 { continue }   // Innenseiten ausgeschaltet: nur Hintergrund durch das Glas
                let twin = CALayer()
                twin.bounds = face.bounds
                twin.position = face.position
                twin.isDoubleSided = false
                twin.allowsEdgeAntialiasing = true
                twin.masksToBounds = !cutOut
                twin.minificationFilter = .trilinear   // Mipmaps: verkleinerte Bilder ohne flimmernde Säume
                // Bild seitenverkehrt, damit es von innen wie durch Glas gesehen wirkt
                let picture = CALayer()
                picture.frame = twin.bounds
                picture.contents = face.contents
                picture.contentsGravity = face.contentsGravity
                picture.backgroundColor = face.backgroundColor
                picture.transform = CATransform3DMakeScale(-1, 1, 1)
                picture.minificationFilter = .trilinear
                twin.addSublayer(picture)
                if face === newFace { newInnerPicture = picture }
                // um die eigene senkrechte Achse gedreht: Vorderseite zeigt nach innen
                twin.transform = CATransform3DConcat(CATransform3DMakeRotation(.pi, 0, 1, 0), face.transform)
                twin.opacity = 0
                innerCube.addSublayer(twin)
                innerFaces.append(twin)
            }
            root.insertSublayer(innerCube, below: cube)
            CATransaction.commit()
        }
        finalTransform = motion(1)
        finalMirrorTransform = CATransform3DConcat(motion(1), mirrorMatrix(1))
        if useMirror {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mirror.transform = CATransform3DConcat(start, mirrorMatrix(0))
            CATransaction.commit()
        }
    }

    /// Ruhezustand aller bewegten Ebenen = ERSTES Bild der Animation (alter Desktop), nicht das letzte.
    /// Vorher stand dort schon der neue Desktop, nur von der Animation überdeckt: Zeichnete macOS genau in dem
    /// Moment ein Bild, konnte er kurz aufblitzen (gemessen: 1 Bild bei rund 90 Wechseln). Das Ende hält die Animation.
    func restOnStart() {
        var layers: [CALayer] = [cube, innerCube, mirror, oldFace, newFace, backFace, farFace, oldMirror, newMirror, topCap, bottomCap]
        layers += extraFaces
        layers += innerFaces
        layers += mirrorExtras
        layers += mirrorCaps
        for layer in layers {
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key)?.copy() as? CAKeyframeAnimation,
                      let path = animation.keyPath, let first = animation.values?.first else { continue }
                animation.fillMode = .both
                animation.isRemovedOnCompletion = false
                // 6.07: ausdrücklich die volle Bildrate des Monitors anfordern (sonst darf macOS bei 120 Hz sparen)
                let rate = Float(max(60, NSScreen.screens.map { $0.maximumFramesPerSecond }.max() ?? 60))
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate), maximum: rate, preferred: rate)
                layer.add(animation, forKey: key)
                layer.setValue(first, forKeyPath: path)
            }
        }
    }

    /// Schritt 2: Animation starten – alle Monitore mit derselben Startzeit.
    func start(at hostTime: CFTimeInterval) {
        if passive { return }
        defer { restOnStart() }
        let duration = totalDuration
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        func keyframeAnimation(_ values: [NSValue], on layer: CALayer) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: "transform")
            a.values = values
            a.calculationMode = .linear
            a.duration = duration
            a.beginTime = layer.convertTime(hostTime, from: nil)
            a.fillMode = .backwards
            return a
        }
        cube.transform = finalTransform
        cube.add(keyframeAnimation(keyframes, on: cube), forKey: "move")
        if innerCube.superlayer != nil {
            innerCube.transform = finalTransform
            innerCube.add(keyframeAnimation(keyframes, on: innerCube), forKey: "move")
            // Innenseiten erscheinen nur, solange herausgezoomt ist
            let phase = max(0.02, min(0.5, fadeIn))
            let visible = Float(max(0, min(1, UserDefaults.standard.double(forKey: "innerVisibility"))))
            for twin in innerFaces {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, visible, visible, 0] as [Float]
                if zoomActive {
                    let edge = max(0.02, min(0.5, fadeIn)) * 0.5
                    fade.keyTimes = [0, NSNumber(value: edge), NSNumber(value: 1 - edge), 1]
                    fade.timingFunctions = [ease, ease, ease]
                    fade.duration = duration
                    fade.beginTime = twin.convertTime(hostTime, from: nil)
                    fade.fillMode = .backwards
                    twin.add(fade, forKey: "inner")
                    continue
                }
                fade.keyTimes = [0, NSNumber(value: phase), NSNumber(value: 1 - phase), 1]
                fade.timingFunctions = [ease, ease, ease]
                fade.duration = duration
                fade.beginTime = twin.convertTime(hostTime, from: nil)
                fade.fillMode = .backwards
                twin.add(fade, forKey: "inner")
            }
        }

        // Glaskanten: weich ein- und wieder ausblenden, am Bildschirmrand nie zu sehen
        for face in edgeFaces {
            let clear = NSColor(calibratedWhite: 1, alpha: 0).cgColor
            let bright = NSColor(calibratedWhite: 1, alpha: 0.4).cgColor
            let phase = max(0.02, min(0.5, fadeIn))
            let glow = CAKeyframeAnimation(keyPath: "borderColor")
            glow.values = [clear, bright, bright, clear]
            glow.keyTimes = [0, NSNumber(value: phase), NSNumber(value: 1 - phase), 1]
            glow.timingFunctions = [ease, ease, ease]
            glow.duration = duration
            glow.beginTime = face.convertTime(hostTime, from: nil)
            glow.fillMode = .backwards
            face.add(glow, forKey: "edge")
        }

        // Würfel, Nachbarn, Prisma: Außerhalb der Drehung steht nur EIN Desktop nach vorne. Die übrigen
        // Seiten würden dort nur als schmaler Streifen schräg neben dem Desktop hervorschauen (durch
        // Perspektive und Neigung) – deshalb erst mit Beginn der Drehung zeigen und mit ihrem Ende
        // wieder verbergen. In diesen Momenten stehen sie genau auf der Kante, der Wechsel fällt nicht auf.
        if transition == "cube" && zoomActive {
            let see = Float(1 - transparency)
            let glass = max(0.02, min(0.5, fadeIn))
            let r0 = max(0.02, min(0.97, rotationWindow.start))
            let r1 = max(r0 + 0.01, min(0.98, rotationWindow.end))
            let e = 0.01
            func times(_ list: [Double]) -> [NSNumber] {
                // streng steigend halten
                var out: [Double] = []
                for t in list { out.append(max(t, (out.last ?? -1) + 0.0001)) }
                return out.map { NSNumber(value: min(1, $0)) }
            }
            var plans: [(CALayer, [Float], [NSNumber])] = [
                (oldFace, [1, see, see, 0, 0], times([0, min(glass, r1), r1, r1 + e, 1])),
                (newFace, [0, 0, see, see, 1], times([0, r0 - e, r0, max(r0, 1 - glass), 1])),
            ]
            for face in extraFaces {
                plans.append((face, [0, 0, see, see, 0, 0], times([0, r0 - e, r0, r1, r1 + e, 1])))
            }
            let ms = max(oldMirror.opacity, newMirror.opacity)   // Stärke der Spiegelung
            if useMirror {
                plans.append((oldMirror, [ms, ms, 0, 0], times([0, r1, r1 + e, 1])))
                plans.append((newMirror, [0, 0, ms, ms], times([0, r0 - e, r0, 1])))
                if transparency > 0.001 {
                    // Glas: die übrigen Seiten sind die ganze Zeit zu sehen – im Spiegel ebenso
                    let ph = max(0.02, min(0.5, fadeIn))
                    for twin in mirrorExtras {
                        plans.append((twin, [ms, ms * see, ms * see, ms], times([0, ph, 1 - ph, 1])))
                    }
                } else {
                    for twin in mirrorExtras {
                        plans.append((twin, [0, 0, ms, ms, 0, 0], times([0, r0 - e, r0, r1, r1 + e, 1])))
                    }
                }
            }
            for (layer, values, keyTimes) in plans {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = values
                fade.keyTimes = keyTimes
                fade.duration = duration
                fade.beginTime = layer.convertTime(hostTime, from: nil)
                fade.fillMode = .backwards
                layer.add(fade, forKey: "glass")
            }
            newFace.opacity = 1
            oldFace.opacity = 0
            if useMirror { oldMirror.opacity = 0; newMirror.opacity = ms }
        }
        if useMirror {
            mirror.transform = finalMirrorTransform
            mirror.add(keyframeAnimation(mirrorKeyframes, on: mirror), forKey: "move")
        }

        if transition == "fade" {
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0, 1, 1]
            fade.keyTimes = [0, NSNumber(value: rotationWindow.start), NSNumber(value: rotationWindow.end), 1]
            fade.duration = duration
            fade.beginTime = newFace.convertTime(hostTime, from: nil)
            fade.fillMode = .backwards
            newFace.opacity = 1
            newFace.add(fade, forKey: "fade")
        }

        if useCaps {
            // Deckel nur herausgezoomt bzw. während der Drehung zeigen – davor und danach schauen sie sonst als
            // schmaler Streifen unter bzw. über dem Desktop hervor
            let capOpacity: Float = transparency > 0.001 ? Float(max(0.35, 1 - transparency)) : 1
            var r0 = max(0.07, min(0.9, rotationWindow.start))
            var r1 = max(r0 + 0.02, min(0.93, rotationWindow.end))
            var ramp = 0.06
            if transparency > 0.001 && zoomActive {
                // Glas (6.13): Deckel mit dem Zoom ein- und ausblenden wie die Innenseiten. Vorher hing er an der
                // Drehung – bei langer Zoom-Dauer blitzte er nur kurz auf, wenn der Würfel am kleinsten war.
                let edge = max(0.02, min(0.5, fadeIn)) * 0.5
                r0 = min(r0, edge)
                r1 = max(r1, 1 - edge)
                ramp = r0 * 0.7
            }
            for cap in [topCap, bottomCap] {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 0, capOpacity, capOpacity, 0, 0]
                fade.keyTimes = [0, NSNumber(value: r0 - ramp), NSNumber(value: r0), NSNumber(value: r1),
                                 NSNumber(value: min(0.999, r1 + ramp)), 1]
                fade.duration = duration
                fade.beginTime = cap.convertTime(hostTime, from: nil)
                fade.fillMode = .backwards
                cap.add(fade, forKey: "cap")
            }
            let ms = max(oldMirror.opacity, newMirror.opacity)
            for twin in mirrorCaps {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 0, ms, ms, 0, 0]
                fade.keyTimes = [0, NSNumber(value: r0 - ramp), NSNumber(value: r0), NSNumber(value: r1),
                                 NSNumber(value: min(0.999, r1 + ramp)), 1]
                fade.duration = duration
                fade.beginTime = twin.convertTime(hostTime, from: nil)
                fade.fillMode = .backwards
                twin.add(fade, forKey: "cap")
            }
        }

        if transparency > 0.001 {
            let see = Float(1 - transparency)
            let phase = max(0.02, min(0.5, fadeIn))
            var glassList: [(CALayer, [Float])] = [(oldFace, [1, see, see, 1]), (newFace, [1, see, see, 1]),
                                                   (backFace, [0, 1, 1, 0]), (farFace, [0, 1, 1, 0])]
            for face in extraFaces { glassList.append((face, [1, see, see, 1])) }
            if useMirror {
                // Spiegelbild genauso wie der Glaswürfel selbst: alle Seiten die ganze Zeit sichtbar.
                // Vorher erschien z. B. die neue Seite im Spiegel erst mit Beginn der Drehung –
                // bis dahin fehlte dort ein Desktop.
                let ms = max(oldMirror.opacity, newMirror.opacity)
                glassList.append((oldMirror, [ms, ms * see, ms * see, ms]))
                glassList.append((newMirror, [ms, ms * see, ms * see, ms]))
                oldMirror.opacity = ms
                newMirror.opacity = ms
            }
            for (face, values) in glassList {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = values
                fade.keyTimes = [0, NSNumber(value: phase), NSNumber(value: 1 - phase), 1]
                fade.timingFunctions = [ease, ease, ease]
                fade.duration = duration
                fade.beginTime = face.convertTime(hostTime, from: nil)
                fade.fillMode = .backwards
                face.add(fade, forKey: "glass")
            }
        }
    }

    /// Spiegelbild einer Seite: gleiche Lage, aber Vorderseite umgedreht (die Spiegelung kehrt die
    /// Blickrichtung um) und Bild seitenrichtig – so verdecken sich die Seiten im Spiegel wie am Würfel.
    func mirrorTwin(of face: CALayer, doubleSided: Bool) -> CALayer {
        let twin = CALayer()
        twin.bounds = face.bounds
        twin.position = face.position
        twin.isDoubleSided = doubleSided
        twin.allowsEdgeAntialiasing = true
        let picture = CALayer()
        picture.frame = twin.bounds
        picture.contents = face.contents
        picture.contentsGravity = face.contentsGravity
        picture.backgroundColor = face.backgroundColor
        picture.borderColor = face.borderColor
        picture.borderWidth = face.borderWidth
        picture.minificationFilter = .trilinear
        picture.masksToBounds = face.masksToBounds
        picture.transform = CATransform3DMakeScale(-1, 1, 1)
        twin.addSublayer(picture)
        twin.transform = CATransform3DConcat(CATransform3DMakeRotation(.pi, 0, 1, 0), face.transform)
        twin.opacity = 0
        return twin
    }

    /// Neigung nur bei Übergängen, bei denen die Szene räumlich wirkt.
    func kindAllowsTilt(_ kind: String) -> Bool { kind != "fade" }

    /// Schneller Start: das scharfe Bild des neuen Desktops nachreichen.
    /// Stufe 1: aktuelles Bild des neuen Desktops in mittlerer Größe (für die herausgezoomte Phase).
    /// Gemessen: Das große Bild (5120 Pixel) hier einzusetzen kostete jedes Mal ein Bild, weil macOS dafür
    /// die verkleinerten Stufen (Mipmaps) neu berechnet. Bei ~2000 Pixeln geht das unbemerkt.
    /// Seit 6.01 liegt die mittlere Fassung schon im Grafikspeicher (IOSurface): Das Hochladen fiel genau in
    /// die ersten Bilder der Bewegung (Video vom Mac mini: 0,1–0,2 s nach dem Start fehlte ein Bild).
    func updateNewImage(_ image: CGImage, preview: CGImage? = nil, previewSurface: IOSurface? = nil) {
        newImage = image
        let contents: Any = previewSurface ?? preview ?? image
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        newFace.contents = contents
        if newMirror.contents != nil { newMirror.contents = contents }
        newInnerPicture?.contents = contents
        CATransaction.commit()
    }

    /// Stufe 2: das scharfe Bild in voller Auflösung, sobald der Würfel beim Hineinzoomen halb so groß
    /// wie der Bildschirm ist. Als IOSurface und ohne Mipmaps kostet das Einsetzen nichts (gemessen),
    /// und ab dieser Größe braucht es auch keine Mipmaps mehr. So ist das Ende gestochen scharf,
    /// ohne Nachschärfen und ohne Ruckler.
    func setSharpFace(_ surface: IOSurface?, image: CGImage) {
        guard window.isVisible else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        newFace.minificationFilter = .linear
        newFace.contents = surface ?? image
        CATransaction.commit()
    }

    /// Wann (Sekunden nach dem Start) das scharfe Bild eingesetzt wird: beim Hineinzoomen, sobald die
    /// Würfelseite wieder mindestens halb so groß wie der Bildschirm ist.
    var sharpSwapDelay: Double {
        guard zoomActive, zoomDepth > 0 else { return 0 }
        let smallest = 1 / (1 + zoomDepth / zoomEye) // sichtbare Größe ganz herausgezoomt
        if smallest >= 0.5 { return 0 }              // wird nie kleiner als die Hälfte → sofort
        let target = 0.5 / (1 - smallest)            // Stelle der Zoomkurve, an der die Seite halb so groß ist
        var lo = 0.0, hi = 1.0                       // smoothstep(u) = target lösen
        for _ in 0..<30 { let mid = (lo + hi) / 2; if smoothstep(mid) < target { lo = mid } else { hi = mid } }
        return max(0, totalDuration - lo * zoomSeconds)
    }

    /// Fenster sofort ausblenden.
    func hide() {
        window.orderOut(nil)
    }

    func close() {
        if window.isVisible { hide() }
        window.close()
    }
}
