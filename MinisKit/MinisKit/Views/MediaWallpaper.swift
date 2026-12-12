import SwiftUI
import AVFoundation
import UIKit

/// 用户自己导入的 GIF / 视频壁纸
struct MediaWallpaper: UIViewRepresentable {
    let url: URL
    let dim: Double

    func makeUIView(context: Context) -> MediaWallpaperView {
        let v = MediaWallpaperView()
        v.load(url)
        v.setDim(dim)
        return v
    }

    func updateUIView(_ v: MediaWallpaperView, context: Context) {
        v.setDim(dim)
    }
}

final class MediaWallpaperView: UIView {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?
    private var frames: UIImageView?
    private let dimView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        dimView.backgroundColor = .black
        dimView.alpha = 0.3
        addSubview(dimView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer?.frame = bounds
        frames?.frame = bounds
        dimView.frame = bounds
    }

    func setDim(_ d: Double) {
        dimView.alpha = CGFloat(max(0, min(0.92, d)))
    }

    func load(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if ext == "gif" {
            loadGIF(url)
        } else {
            loadVideo(url)
        }
    }

    // MARK: GIF

    private func loadGIF(_ url: URL) {
        guard let data = try? Data(contentsOf: url),
              let img = UIImage(data: data),
              let list = img.images, !list.isEmpty else {
            return
        }
        let iv = UIImageView(frame: bounds)
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.image = list[0]
        iv.animationImages = list
        iv.animationDuration = max(0.6, Double(list.count) / 12.0)
        iv.animationRepeatCount = 0
        iv.startAnimating()
        insertSubview(iv, belowSubview: dimView)
        frames = iv
    }

    // MARK: 视频

    private func loadVideo(_ url: URL) {
        let p = AVQueuePlayer()
        p.isMuted = true
        p.actionAtItemEnd = .none

        let item = AVPlayerItem(url: url)
        let l = AVPlayerLayer(player: p)
        l.videoGravity = .resizeAspectFill
        l.frame = bounds
        layer.addSublayer(l)

        looper = AVPlayerLooper(player: p, templateItem: item)
        p.play()

        player = p
        playerLayer = l

        // 切到后台就停，回来再放，省电
        NotificationCenter.default.addObserver(
            self, selector: #selector(pause),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(resume),
            name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc private func pause() { player?.pause() }
    @objc private func resume() { player?.play() }
}
