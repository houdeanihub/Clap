import SwiftUI
import UIKit

/// Shows the two 3DS screens. The core renders both into one frame
/// (top screen above, bottom screen centred below); each layer crops its part.
final class ScreenHostView: UIView {
    private let topLayer = CALayer()
    private let bottomLayer = CALayer()
    private var displayLink: CADisplayLink?
    private var lastFrame: UInt64 = 0
    private var touching = false

    var layoutMode = "stack" { didSet { if oldValue != layoutMode { setNeedsLayout() } } }

    // Where the screens sit inside the core's frame (default top/bottom layout).
    private let topRect = CGRect(x: 0, y: 0, width: 1, height: 0.5)
    private let bottomRect = CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.5)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false
        for l in [topLayer, bottomLayer] {
            l.backgroundColor = UIColor.black.cgColor
            l.contentsGravity = .resize
            l.magnificationFilter = .linear
            l.minificationFilter = .linear
            layer.addSublayer(l)
        }
        topLayer.contentsRect = topRect
        bottomLayer.contentsRect = bottomRect
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        displayLink?.invalidate()
        displayLink = nil
        guard window != nil else { return }
        let link = CADisplayLink(target: WeakTarget(self), selector: #selector(WeakTarget.tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    fileprivate func tick() {
        guard let frame = Emulator.shared.pollFrame(after: lastFrame) else { return }
        lastFrame = frame.number
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        topLayer.contents = frame.image
        bottomLayer.contents = frame.image
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let W = bounds.width, H = bounds.height, gap: CGFloat = 6
        guard W > 0, H > 0 else { return }
        var top = CGRect.zero, bottom = CGRect.zero

        if layoutMode == "side" {
            let s = min((W - gap) / 720, H / 240)
            let tw = 400 * s, bw = 320 * s, h = 240 * s
            let x0 = (W - tw - gap - bw) / 2, y = (H - h) / 2
            top = CGRect(x: x0, y: y, width: tw, height: h)
            bottom = CGRect(x: x0 + tw + gap, y: y, width: bw, height: h)
        } else {
            // Top screen edge to edge, bottom screen gets the rest.
            var tw = W, th = W * 0.6
            var bw: CGFloat, bh: CGFloat
            let rest = H - th - gap
            let maxBottom = layoutMode == "big" ? W * 0.62 : W
            if rest < th * 0.55 {
                // Not enough room (e.g. landscape): classic equal heights.
                let s = min(W / 400, (H - gap) / 480)
                tw = 400 * s; th = 240 * s; bw = 320 * s; bh = 240 * s
            } else {
                bw = min(maxBottom, rest * 4 / 3); bh = bw * 0.75
            }
            let y0 = (H - th - gap - bh) / 2
            top = CGRect(x: (W - tw) / 2, y: y0, width: tw, height: th)
            bottom = CGRect(x: (W - bw) / 2, y: y0 + th + gap, width: bw, height: bh)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        topLayer.frame = top.integral
        bottomLayer.frame = bottom.integral
        CATransaction.commit()
    }

    // MARK: Touch → bottom screen

    private func send(_ touch: UITouch, down: Bool) {
        let p = touch.location(in: self)
        let f = bottomLayer.frame
        let u = min(max((p.x - f.minX) / f.width, 0), 1)
        let v = min(max((p.y - f.minY) / f.height, 0), 1)
        Emulator.shared.touch(u: bottomRect.minX + u * bottomRect.width,
                              v: bottomRect.minY + v * bottomRect.height, down: down)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, bottomLayer.frame.contains(t.location(in: self)) else { return }
        touching = true
        send(t, down: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard touching, let t = touches.first else { return }
        send(t, down: true)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard touching, let t = touches.first else { return }
        touching = false
        send(t, down: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }
}

/// Avoids a retain cycle between CADisplayLink and the view.
@MainActor
private final class WeakTarget: NSObject {
    weak var view: ScreenHostView?
    init(_ view: ScreenHostView) { self.view = view }
    @objc func tick() { view?.tick() }
}

struct ScreensView: UIViewRepresentable {
    let layout: String

    func makeUIView(context: Context) -> ScreenHostView { ScreenHostView() }

    func updateUIView(_ view: ScreenHostView, context: Context) {
        view.layoutMode = layout
    }
}
