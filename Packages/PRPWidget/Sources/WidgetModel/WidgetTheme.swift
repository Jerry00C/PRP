import Foundation

/// Mood colours of the widget (README §3). Hex strings so they can be tested without SwiftUI.
public struct WidgetTheme: Equatable, Sendable {
    public var bg: String
    public var paper: String
    public var ink: String
    public var accent: String
    public var lime: String
    public var tile: String
    public var line: String
    public var muted: String
    /// Train card background.
    public var card: String
    /// 「开始」 text = the light ink.
    public var btnInk: String
    /// Progress fill: accent (light) / lime (dark).
    public var bar: String
    /// Text on the Train card and the mark's inner diamond: the light paper (also in dark mode).
    public var cardText: String

    public static let moods = ["calm", "bright", "energy", "low", "quiet"]

    // bg, paper, ink, accent, lime, tile, line, muted — light then dark; card light / dark.
    static let table: [String: (light: [String], dark: [String], card: (String, String))] = [
        "calm": (["#fffefa", "#fffefa", "#34493e", "#536b4c", "#e0e8ce", "#ecefe5", "#e4e7de", "#5f6a5d"],
                 ["#1c2520", "#eef2e8", "#eef2e8", "#536b4c", "#e0e8ce", "#28332c", "#2f3d34", "#a9b4a8"], ("#536b4c", "#34493e")),
        "bright": (["#fffdf7", "#fffdf7", "#65502e", "#a6813b", "#f0e2b9", "#f3ebd8", "#eee4ce", "#76664a"],
                   ["#231c11", "#f7efdc", "#f7efdc", "#a6813b", "#f0e2b9", "#33291a", "#3b3020", "#c2b393"], ("#65502e", "#5a4627")),
        "energy": (["#fffaf6", "#fffaf6", "#774636", "#b46c4d", "#f4d8c8", "#f8e6dc", "#efded3", "#82604f"],
                   ["#261813", "#fbeee6", "#fbeee6", "#b46c4d", "#f4d8c8", "#36231b", "#402a21", "#cbad9f"], ("#774636", "#6a3d2f")),
        "low": (["#fbfcff", "#fbfcff", "#3b526d", "#637e9d", "#dce6f0", "#e7edf5", "#dee5ed", "#566679"],
                ["#141c25", "#e9eff6", "#e9eff6", "#637e9d", "#dce6f0", "#1f2a36", "#26323f", "#a3b1c2"], ("#3b526d", "#34495f")),
        "quiet": (["#fdfbff", "#fdfbff", "#57486b", "#87729f", "#e9dff2", "#eee8f4", "#e6deec", "#6c5f7d"],
                  ["#1d1824", "#f2ecf8", "#f2ecf8", "#87729f", "#e9dff2", "#2a2333", "#322a3c", "#b9adc6"], ("#57486b", "#4c3f5e")),
    ]

    /// Unknown or missing mood → calm.
    public static func of(_ mood: String?, dark: Bool) -> WidgetTheme {
        let row = table[mood ?? ""] ?? table["calm"]!
        let c = dark ? row.dark : row.light, light = row.light
        return WidgetTheme(bg: c[0], paper: c[1], ink: c[2], accent: c[3], lime: c[4], tile: c[5], line: c[6], muted: c[7],
                           card: dark ? row.card.1 : row.card.0, btnInk: light[2], bar: dark ? c[4] : c[3], cardText: light[1])
    }

    /// "#536b4c" → [83, 107, 76].
    public static func rgb(_ hex: String) -> [Int] {
        let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let v = Int(h, radix: 16) ?? 0
        return [(v >> 16) & 255, (v >> 8) & 255, v & 255]
    }
}
