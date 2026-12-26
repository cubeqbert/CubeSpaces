// CubeSpaces – Grid.swift

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Grid (Spaltenzahl)

func gridColumns(uuid: String, spaceCount: Int) -> Int {
    max(1, UserDefaults.standard.integer(forKey: "gridColumns"))
}

/// Einmalig beim ersten Start: Spaltenzahl festlegen (aus TotalSpaces3 übernehmen, falls vorhanden, sonst 2).
/// Danach wird TotalSpaces3 nicht mehr gelesen.
@MainActor
func initialGridColumnsIfNeeded() {
    guard UserDefaults.standard.integer(forKey: "gridColumns") <= 0 else { return }
    var columns = 2
    if let ts = UserDefaults(suiteName: "com.binaryage.TotalSpaces3"),
       let grids = ts.dictionary(forKey: "grids"),
       let mainUUID = NSScreen.screens.first?.displayUUID {
        for (key, value) in grids where key.caseInsensitiveCompare(mainUUID) == .orderedSame {
            if let dict = value as? [String: Any], let cols = (dict["gridColumns"] as? NSNumber)?.intValue, cols > 0 {
                columns = cols
            }
        }
    }
    UserDefaults.standard.set(columns, forKey: "gridColumns")
    log("Grid-Spalten festgelegt: \(columns)")
}
