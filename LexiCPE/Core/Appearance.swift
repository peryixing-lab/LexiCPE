//
//  Appearance.swift
//  LexiCPE
//
//  Light / dark / system appearance preference, shared by the window, menu bar
//  panel and every sheet.
//

import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "cpe.appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light:  return "浅色"
        case .dark:   return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    /// What the toolbar toggle should switch to for the currently rendered scheme.
    static func toggled(from scheme: ColorScheme) -> AppearanceMode {
        scheme == .dark ? .light : .dark
    }
}
