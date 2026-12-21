import AVFoundation
import SwiftUI
import UIKit

/// Muted, auto-looping video view used to render GIF embeds inline.
///
/// Klipy serves GIFs as MP4, so GIF embeds are played in place with an
/// `AVPlayerLooper`: no controls, no audio, seamless loop. Playback pauses
/// while the view is off screen (SwiftUI `List` keeps reused rows alive) and
/// resumes when it scrolls back in.
struct LoopingVideoView: UIViewRepresentable {
    let url: URL

    func makeUIView(context _: Context) -> LoopingPlayerView {
        LoopingPlayerView()
    }

    func updateUIView(_ uiView: LoopingPlayerView, context _: Context) {
        uiView.load(url: url)
    }
}

/// UIKit view hosting an `AVPlayerLayer` that loops a single muted video.
final class LoopingPlayerView: UIView {
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private let playerLayer = AVPlayerLayer()
    private var loadedURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        player.isMuted = true
        player.actionAtItemEnd = .none
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(playerLayer)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }

    /// Loads and starts looping `url`; a repeated call with the same URL only
    /// makes sure playback is running.
    func load(url: URL) {
        guard loadedURL != url else {
            if window != nil, player.timeControlStatus != .playing {
                player.play()
            }
            return
        }
        loadedURL = url
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        if window != nil {
            player.play()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            player.pause()
        } else if loadedURL != nil {
            player.play()
        }
    }
}
