//
//  Fmt.swift
//  LexiCPE
//
//  Display formatting helpers. Foundation only, no SwiftUI.
//

import Foundation

// MARK: - Formatting helpers

enum Fmt {
    static func bytes(_ v: Int) -> String {
        let d = Double(v)
        if d >= 1_099_511_627_776 { return String(format: "%.2f TB", d / 1_099_511_627_776) }
        if d >= 1_073_741_824 { return String(format: "%.2f GB", d / 1_073_741_824) }
        if d >= 1_048_576 { return String(format: "%.1f MB", d / 1_048_576) }
        if d >= 1024 { return String(format: "%.0f KB", d / 1024) }
        return "\(v) B"
    }

    static func rate(_ v: Int) -> String {
        let d = Double(v)
        if d >= 1_048_576 { return String(format: "%.2f", d / 1_048_576) + " MB/s" }
        if d >= 1024 { return String(format: "%.0f", d / 1024) + " KB/s" }
        return "\(v) B/s"
    }

    static func rateValue(_ v: Int) -> String {
        let d = Double(v)
        if d >= 1_048_576 { return String(format: "%.1f", d / 1_048_576) }
        if d >= 1024 { return String(format: "%.0f", d / 1024) }
        return "\(v)"
    }

    static func rateUnit(_ v: Int) -> String {
        let d = Double(v)
        if d >= 1_048_576 { return "MB/s" }
        if d >= 1024 { return "KB/s" }
        return "B/s"
    }

    /// Two-decimal MB/s precision for dashboard KPI readouts, matching the prototype.
    static func rateDetailed(_ v: Int) -> (value: String, unit: String) {
        let d = Double(v)
        if d >= 1_048_576 { return (String(format: "%.2f", d / 1_048_576), "MB/s") }
        if d >= 1024 { return (String(format: "%.0f", d / 1024), "KB/s") }
        return ("\(v)", "B/s")
    }

    /// The gateway reports MCS inside an identifier, e.g. "NRmcsUpCarrier1:21" or
    /// "NRmcsDownCarrier1Code:NRmcsDownCarrier1=16". Show the modulation number when one can be
    /// found; short readable values (QPSK, 256QAM) pass through; internal field names become "-".
    static func mcs(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != "-" else { return "-" }
        let separators = ": = ; , \n\r\t[]()"
        if let numeric = t.split(whereSeparator: { separators.contains($0) }).reversed()
            .first(where: { !$0.isEmpty && $0.count <= 3 && $0.allSatisfy { $0.isNumber } }) {
            return String(numeric)
        }
        return t.count <= 6 ? t : "-"
    }

    /// Compresses gateway band strings such as
    /// "100MHz 504990(N41) + 60MHz 524910(N41)" into "N41 · 100MHz".
    static func band(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != "-" else { return "-" }
        let upper = text.uppercased()
        let band = ["N78", "N77", "N41", "N28", "N1"].first { upper.contains($0) }
        var width = ""
        if let range = text.range(of: #"\d{2,3}\s*MHz"#, options: .regularExpression) {
            width = String(text[range]).replacingOccurrences(of: " ", with: "")
        }
        if let band {
            return width.isEmpty ? band : "\(band) · \(width)"
        }
        return width.isEmpty ? String(text.prefix(12)) : width
    }

    static func duration(_ sec: Int) -> String {
        let d = sec / 86400, h = (sec % 86400) / 3600, m = (sec % 3600) / 60
        if d > 0 { return "\(d)天 \(h)小时" }
        if h > 0 { return "\(h)小时 \(m)分" }
        return "\(m)分"
    }
}
