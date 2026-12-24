import SwiftUI
import AVKit
import WebKit
import HealthModel

/// Exercise demo video (Spec Video): YouTube embed (youtube-nocookie, inline) or an http(s) link.
/// Local files are out of scope for now. Without a video: 「▶ 暂无示范视频」.
struct VideoBox: View {
    let video: Video?
    @EnvironmentObject var app: AppModel
    var body: some View {
        Group {
            switch video {
            case .youtube(let id, _)?: YouTubeView(videoId: id).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 14))
            case .url(let s)?: if let u = URL(string: s) { LinkPlayer(url: u) } else { empty("视频链接无效") }
            case .file?: empty("本地视频暂不支持")
            case nil: empty("▶ 暂无示范视频")
            }
        }.accessibilityIdentifier("session.media")
    }
    func empty(_ text: String) -> some View {
        HStack { Text(text).font(.system(size: 12)).foregroundStyle(app.theme.muted); Spacer() }.padding(.horizontal, 16).padding(.vertical, 14)
            .background(app.theme.soft, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct LinkPlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 14))
            .onAppear { if player == nil { player = AVPlayer(url: url) } }
            .onDisappear { player?.pause() }
    }
}

struct YouTubeView: UIViewRepresentable {
    let videoId: String
    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.allowsInlineMediaPlayback = true; c.mediaTypesRequiringUserActionForPlayback = []
        let w = WKWebView(frame: .zero, configuration: c); w.scrollView.isScrollEnabled = false; w.isOpaque = false; w.backgroundColor = .black
        if let u = URL(string: "https://www.youtube-nocookie.com/embed/\(videoId)?playsinline=1&rel=0") { w.load(URLRequest(url: u)) }
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {}
}
