import UIKit

/// mock v7 §2 (2026-12-06): a tap anywhere that is not a text field or text view closes the keyboard (training pages,
/// sheets, dialogs). Installed once per window; it never cancels the tap itself, so buttons still work, and a tap on
/// another field moves straight to it.
enum KeyboardDismiss {
    @MainActor static func install() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where !(window.gestureRecognizers ?? []).contains(where: { $0 is DismissTap }) {
                let tap = DismissTap(target: window, action: #selector(UIView.endEditingFromTap))
                tap.cancelsTouchesInView = false
                tap.delegate = DismissTap.delegateInstance
                window.addGestureRecognizer(tap)
            }
        }
    }
}

final class DismissTap: UITapGestureRecognizer {
    static let delegateInstance = DismissTapDelegate()
}

final class DismissTapDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let x = v {                                        // a tap in a field (or its editing views) keeps the keyboard
            if x is UITextField || x is UITextView { return false }
            v = x.superview
        }
        return true
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

extension UIView {
    @objc func endEditingFromTap() { endEditing(true) }
}
