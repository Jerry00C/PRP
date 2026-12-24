import Foundation
enum Mood: String, CaseIterable, Codable, Sendable {
    case calm, bright, energy, low, quiet
    var label: String { switch self { case .calm: return "平静"; case .bright: return "开心"; case .energy: return "活力"; case .low: return "低落"; case .quiet: return "安静" } }
    var symbol: String { switch self { case .calm: return "◡"; case .bright: return "☼"; case .energy: return "ϟ"; case .low: return "☁"; case .quiet: return "☾" } }
}
