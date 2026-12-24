import Foundation
import HealthModel

// Yoga = one YouTube video on the session, or none (docs/mocks/PRP_UI_Mock_v4_YogaRun.html §1, 2026-11-29). No timer, no
// 进行中: the App only opens the link; 「记录」 saves 完成 / 没做完, 感受 and a note.

public enum YogaRules {
    public static let maxNote = 500

    /// 「YouTube · 45 min」.
    public static func videoDetail(_ v: SessionVideo) -> String { "YouTube · \(v.durationMin) min" }
}
