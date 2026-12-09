//
//  DesignTokens.swift
//  LexiCPE
//
//  Semantic design tokens for the macOS-native look: neutral canvas, system blue
//  accent, hairline borders and light/dark support through dynamic NSColor.
//

import SwiftUI
import AppKit

enum Layout {
    static let sidebarWidth: CGFloat = 224
    static let toolbarHeight: CGFloat = 52
    static let trafficLightStripHeight: CGFloat = 36
    static let pagePadding: CGFloat = 20
    static let widePagePadding: CGFloat = 24
    static let cardRadius: CGFloat = 10
    static let subblockRadius: CGFloat = 8
    static let controlRadius: CGFloat = 7
    static let kpiHeight: CGFloat = 96
    static let maxControlWidth: CGFloat = 700
    static let maxSettingsWidth: CGFloat = 700
    static let maxParamsWidth: CGFloat = 760
}

extension NSColor {
    convenience init(appHex hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }

    static func appRGBA(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }
}

/// A colour that resolves differently in light and dark appearance.
private func appDynamic(_ light: NSColor, _ dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
    })
}

private func appRGBA(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

extension Color {
    // Canvas & surfaces
    static let canvas = appDynamic(NSColor(appHex: 0xF5F5F7), NSColor(appHex: 0x161618))
    static let surface = appDynamic(NSColor(appHex: 0xFFFFFF), NSColor(appHex: 0x1E1E21))
    static let subtle = appDynamic(NSColor(appHex: 0xF7F7F9), NSColor(appHex: 0x26262A))
    static let sidebarTint = appDynamic(appRGBA(242, 242, 245, 0.82), appRGBA(30, 30, 34, 0.82))
    static let toolbarTint = appDynamic(appRGBA(245, 245, 247, 0.85), appRGBA(22, 22, 24, 0.85))
    static let navActive = appDynamic(appRGBA(0, 0, 0, 0.065), appRGBA(255, 255, 255, 0.09))
    static let hover = appDynamic(appRGBA(0, 0, 0, 0.04), appRGBA(255, 255, 255, 0.055))

    // Borders
    static let borderSubtle = appDynamic(appRGBA(0, 0, 0, 0.07), appRGBA(255, 255, 255, 0.09))
    static let borderStrong = appDynamic(appRGBA(0, 0, 0, 0.12), appRGBA(255, 255, 255, 0.16))
    static let divider = appDynamic(appRGBA(0, 0, 0, 0.055), appRGBA(255, 255, 255, 0.07))

    // Text
    static let textPrimary = appDynamic(NSColor(appHex: 0x1D1D1F), NSColor(appHex: 0xF5F5F7))
    static let textSecondary = appDynamic(NSColor(appHex: 0x6E6E73), NSColor(appHex: 0xA1A1A6))
    static let textTertiary = appDynamic(NSColor(appHex: 0x8E8E93), NSColor(appHex: 0x6E6E73))

    // Accent & data
    static let accent = appDynamic(NSColor(appHex: 0x0071E3), NSColor(appHex: 0x0A84FF))
    static let accentHover = appDynamic(NSColor(appHex: 0x0077ED), NSColor(appHex: 0x3399FF))
    static let accentSoft = appDynamic(appRGBA(0, 113, 227, 0.10), appRGBA(10, 132, 255, 0.16))
    static let chartDown = appDynamic(NSColor(appHex: 0x0A84FF), NSColor(appHex: 0x409CFF))
    static let chartUp = appDynamic(NSColor(appHex: 0xF59E0B), NSColor(appHex: 0xFFB340))

    // Status
    static let statusGood = appDynamic(NSColor(appHex: 0x248A3D), NSColor(appHex: 0x30D158))
    static let statusWarn = appDynamic(NSColor(appHex: 0xD97706), NSColor(appHex: 0xFF9F0A))
    static let statusDanger = appDynamic(NSColor(appHex: 0xD70015), NSColor(appHex: 0xFF453A))
    static let statusGoodSoft = appDynamic(appRGBA(36, 138, 61, 0.11), appRGBA(48, 209, 88, 0.14))
    static let statusWarnSoft = appDynamic(appRGBA(217, 119, 6, 0.11), appRGBA(255, 159, 10, 0.15))
    static let statusDangerSoft = appDynamic(appRGBA(215, 0, 21, 0.10), appRGBA(255, 69, 58, 0.15))

    // Controls
    static let segmentTrack = appDynamic(appRGBA(0, 0, 0, 0.06), appRGBA(255, 255, 255, 0.08))
    static let segmentThumb = appDynamic(NSColor(appHex: 0xFFFFFF), NSColor(appHex: 0x3A3A3F))
    static let switchOff = appDynamic(appRGBA(120, 120, 128, 0.22), appRGBA(120, 120, 128, 0.36))
    static let modalBg = appDynamic(appRGBA(255, 255, 255, 0.88), appRGBA(36, 36, 40, 0.88))
    static let gridLine = appDynamic(appRGBA(0, 0, 0, 0.06), appRGBA(255, 255, 255, 0.07))
}

/// Real vibrancy behind the sidebar/toolbar.
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

/// Native drag handle for hidden-titlebar regions (sidebar top strip & toolbar empty space).
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragNSView {
        DragNSView()
    }

    func updateNSView(_ nsView: DragNSView, context: Context) {}

    final class DragNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
