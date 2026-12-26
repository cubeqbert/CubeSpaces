// CubeSpaces – Log.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Protokoll (~/Library/Logs/CubeSpaces.log)

let logDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f
}()

func log(_ text: String) {
    let line = "\(logDateFormatter.string(from: Date())) \(text)\n"
    let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/CubeSpaces.log")
    guard let data = line.data(using: .utf8) else { return }
    if let handle = try? FileHandle(forWritingTo: url) {
        handle.seekToEndOfFile()
        handle.write(data)
        try? handle.close()
    } else {
        try? data.write(to: url)
    }
}

/// Hält das Protokoll klein: über 1 MB → nur die letzten 3000 Zeilen behalten.
func trimLogIfNeeded() {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/CubeSpaces.log")
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
          let size = attrs[.size] as? NSNumber, size.intValue > 1_000_000,
          let text = try? String(contentsOf: url, encoding: .utf8) else { return }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let kept = lines.suffix(3000).joined(separator: "\n")
    try? kept.write(to: url, atomically: true, encoding: .utf8)
}
