import SwiftUI
import UIKit

/// Where the two 3DS screens sit inside the screen area (points).
struct ScreenLayout: Equatable {
    var top: CGRect = .zero
    var bottom: CGRect = .zero

    /// - sideInset: room kept free left and right of the bottom screen (for the side buttons).
    static func compute(size: CGSize, mode: String, sideInset: CGFloat) -> ScreenLayout {
        let W = size.width, H = size.height, gap: CGFloat = 6
        guard W > 0, H > 0 else { return ScreenLayout() }

        if mode == "side" {
            let s = min((W - gap) / 720, H / 240)
            let tw = 400 * s, bw = 320 * s, h = 240 * s
            let x0 = (W - tw - gap - bw) / 2, y = (H - h) / 2
            return ScreenLayout(top: CGRect(x: x0, y: y, width: tw, height: h),
                                bottom: CGRect(x: x0 + tw + gap, y: y, width: bw, height: h))
        }

        // Top screen edge to edge, bottom screen takes what is left.
        var tw = W, th = W * 0.6
        var bw: CGFloat, bh: CGFloat
        let rest = H - th - gap
        let maxBottom = min(mode == "big" ? W * 0.62 : W, W - 2 * sideInset)
        if rest < th * 0.5 {
            // Not enough room (e.g. landscape): classic equal heights.
            let s = min(W / 400, (H - gap) / 480)
            tw = 400 * s; th = 240 * s
            bw = min(320 * s, W - 2 * sideInset); bh = bw * 0.75
        } else {
            bw = min(maxBottom, rest * 4 / 3); bh = bw * 0.75
        }
        let y0 = (H - th - gap - bh) / 2
        return ScreenLayout(top: CGRect(x: (W - tw) / 2, y: y0, width: tw, height: th).integral,
                            bottom: CGRect(x: (W - bw) / 2, y: y0 + th + gap, width: bw, height: bh).integral)
    }
}

/// Hosts the game view from Libretro.framework and forwards touches on the bottom screen.
final class ScreenHostView: UIView {
    var settings: AppSettings?
    var screenLayout = ScreenLayout() { didSet { if oldValue != screenLayout { setNeedsLayout() } } }
    var gameView: UIView? {
        didSet {
            guard oldValue !== gameView else { return }
            oldValue?.removeFromSuperview()
            if let gameView {
                gameView.isUserInteractionEnabled = false
                insertSubview(gameView, at: 0)
                setNeedsLayout()
            }
        }
    }
    private var touching = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        gameView?.frame = bounds
        guard bounds.width > 0, bounds.height > 0, screenLayout.top.width > 0, let settings else { return }
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let t = screenLayout.top, b = screenLayout.bottom
        let values = [t.minX, t.minY, t.width, t.height, b.minX, b.minY, b.width, b.height, bounds.width, bounds.height]
        let layout = values.map { String(format: "%.1f", $0 * scale) }.joined(separator: ",")
        let emulator = Emulator.shared
        DispatchQueue.main.async { emulator.updateLayout(layout, settings: settings) }
    }

    // MARK: Touch → bottom screen

    private func send(_ touch: UITouch) {
        let b = screenLayout.bottom
        var p = touch.location(in: self)
        p.x = min(max(p.x, b.minX), b.maxX)
        p.y = min(max(p.y, b.minY), b.maxY)
        Emulator.shared.touch(at: p)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, screenLayout.bottom.contains(t.location(in: self)) else { return }
        touching = true
        send(t)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard touching, let t = touches.first else { return }
        send(t)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard touching else { return }
        touching = false
        Emulator.shared.touch(at: nil)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }
}

struct ScreensView: UIViewRepresentable {
    let layout: ScreenLayout
    let gameView: UIView?
    let settings: AppSettings

    func makeUIView(context: Context) -> ScreenHostView { ScreenHostView() }

    func updateUIView(_ view: ScreenHostView, context: Context) {
        view.settings = settings
        view.gameView = gameView
        view.screenLayout = layout
    }
}
