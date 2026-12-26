// CubeSpaces – Localization.swift
// Zweisprachige Oberfläche: Deutsch, wenn die bevorzugte Systemsprache Deutsch ist, sonst Englisch.
// Das Protokoll (CubeSpaces.log) bleibt deutsch.

import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import QuartzCore
import ServiceManagement
import ImageIO
import UniformTypeIdentifiers

// MARK: - Sprache

/// Sprache der Oberfläche. Mit `defaults write de.qbert.CubeSpaces language en` (oder de) erzwingbar.
let uiIsGerman: Bool = {
    if let forced = UserDefaults.standard.string(forKey: "language") {
        return forced.lowercased().hasPrefix("de")
    }
    let preferred = Locale.preferredLanguages.first ?? "en"
    return preferred.lowercased().hasPrefix("de")
}()

/// Text in der Sprache der Oberfläche: L("Deutsch", "English")
func L(_ german: String, _ english: String) -> String {
    uiIsGerman ? german : english
}
