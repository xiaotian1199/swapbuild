import SwiftUI
import AVFoundation

struct VideoBackgroundView: UIViewRepresentable {
    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    private static var sharedPlayer: AVPlayer?
    private static var sharedItem: AVPlayerItem?
    private static var endObserver: NSObjectProtocol?
    private static var watchdog: Timer?

    static func player() -> AVPlayer? {
        if sharedPlayer == nil, let url = Bundle.main.url(forResource: "snow_bg", withExtension: "mp4") {
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = true
            p.automaticallyWaitsToMinimizeStalling = false
            sharedItem = item
            sharedPlayer = p
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
                p.seek(to: .zero)
                p.play()
            }
            if watchdog == nil {
                let t = Timer(timeInterval: 1.0, repeats: true) { _ in
                    if p.timeControlStatus != .playing { p.play() }
                }
                RunLoop.main.add(t, forMode: .common)
                watchdog = t
            }
            p.play()
        }
        return sharedPlayer
    }

    static func resume() { sharedPlayer?.play() }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = VideoBackgroundView.player()
        if v.playerLayer.player?.timeControlStatus != .playing { v.playerLayer.player?.play() }
        return v
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {}
}

struct BackgroundLayer: View {
    var body: some View {
        ZStack {
            Image("AppBg").resizable().scaledToFill()
            VideoBackgroundView()
            // resume hook below
            Color.black.opacity(0.10)
        }
        .ignoresSafeArea()
    }
}
