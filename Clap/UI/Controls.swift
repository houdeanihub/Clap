import SwiftUI

// MARK: - Building blocks

/// Press on touch down, release on touch up. Works with several fingers at once.
struct PressArea<Label: View>: View {
    let button: PadButton
    @ViewBuilder let label: (_ pressed: Bool) -> Label

    @EnvironmentObject var settings: AppSettings
    @State private var pressed = false

    var body: some View {
        label(pressed)
            .scaleEffect(pressed ? 0.94 : 1)
            .brightness(pressed ? 0.12 : 0)
            .animation(.easeOut(duration: 0.06), value: pressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        Emulator.shared.press(button, true)
                        Haptics.tap(settings)
                    }
                    .onEnded { _ in
                        pressed = false
                        Emulator.shared.press(button, false)
                    }
            )
    }
}

struct FaceButton: View {
    let button: PadButton
    let letter: String
    let color: Color
    let size: CGFloat
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let skin = Skin.named(settings.skin)
        PressArea(button: button) { _ in
            Text(letter)
                .font(.outfit(size * 0.53, .heavy))
                .foregroundColor(color)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(skin.button)
                        .overlay(Circle().fill(RadialGradient(colors: [.white.opacity(0.09), .clear],
                                                              center: UnitPoint(x: 0.5, y: 0.25),
                                                              startRadius: 0, endRadius: size * 0.6)))
                        .overlay(Circle().stroke(skin.rim, lineWidth: size * 0.06))
                        .shadow(color: .black.opacity(0.5), radius: 5, y: 4)
                )
        }
    }
}

struct DPad: View {
    let size: CGFloat
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let skin = Skin.named(settings.skin)
        let arm = size * 0.34
        ZStack {
            Group {
                RoundedRectangle(cornerRadius: size * 0.09).frame(width: size, height: arm)
                RoundedRectangle(cornerRadius: size * 0.09).frame(width: arm, height: size)
            }
            .foregroundColor(skin.button)
            .shadow(color: .black.opacity(0.5), radius: 5, y: 4)

            VStack(spacing: 0) {
                key(.up, vertical: true)
                HStack(spacing: 0) {
                    key(.left, vertical: false)
                    Color.clear.frame(width: arm, height: arm)
                    key(.right, vertical: false)
                }
                key(.down, vertical: true)
            }
        }
        .frame(width: size, height: size)
    }

    private func key(_ b: PadButton, vertical: Bool) -> some View {
        let skin = Skin.named(settings.skin)
        let arm = size * 0.34
        return PressArea(button: b) { pressed in
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.08).fill(pressed ? Color.white.opacity(0.09) : .clear)
                Capsule().fill(skin.ink.opacity(0.55))
                    .frame(width: vertical ? 2 : arm * 0.45, height: vertical ? arm * 0.45 : 2)
            }
            .frame(width: arm, height: arm)
        }
    }
}

/// Circle pad (left) or C-stick (right).
struct Stick: View {
    let isCStick: Bool
    let size: CGFloat
    let knobSize: CGFloat
    @EnvironmentObject var settings: AppSettings
    @State private var knob: CGSize = .zero
    @State private var touching = false

    var body: some View {
        let skin = Skin.named(settings.skin)
        ZStack {
            if !isCStick {
                Circle()
                    .fill(RadialGradient(colors: [skin.body2, skin.rim], center: .center,
                                         startRadius: size * 0.3, endRadius: size * 0.5))
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
            }
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xA9ABB1), Color(hex: 0x6A6C72)],
                                     center: UnitPoint(x: 0.5, y: 0.32), startRadius: 0, endRadius: knobSize * 0.6))
                .frame(width: knobSize, height: knobSize)
                .shadow(color: .black.opacity(0.55), radius: 6, y: 5)
                .offset(knob)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !touching { touching = true; Haptics.tap(settings) }
                    let r = size * 0.3
                    var dx = v.location.x - size / 2
                    var dy = v.location.y - size / 2
                    let d = (dx * dx + dy * dy).squareRoot()
                    if d > r { dx *= r / d; dy *= r / d }
                    knob = CGSize(width: dx, height: dy)
                    send(dx / r, dy / r)
                }
                .onEnded { _ in
                    touching = false
                    knob = .zero
                    send(0, 0)
                }
        )
    }

    private func send(_ x: CGFloat, _ y: CGFloat) {
        if isCStick { Emulator.shared.cStick(x: x, y: y) } else { Emulator.shared.circlePad(x: x, y: y) }
    }
}

struct SmallButton: View {
    let button: PadButton
    let label: String
    let labelFirst: Bool
    let u: CGFloat
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let skin = Skin.named(settings.skin)
        PressArea(button: button) { _ in
            HStack(spacing: u * 2) {
                if labelFirst { text(skin) }
                Circle().fill(skin.button)
                    .overlay(Circle().stroke(skin.rim, lineWidth: u * 0.7))
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 3)
                    .frame(width: u * 8.5, height: u * 8.5)
                if !labelFirst { text(skin) }
            }
        }
    }

    private func text(_ skin: Skin) -> some View {
        Text(label).font(.outfit(u * 4.4, .heavy)).foregroundColor(skin.ink.opacity(0.45))
    }
}

struct ShoulderTab: View {
    let button: PadButton
    let label: String
    /// Rounded on the right (left edge of the screen) or on the left.
    let leftEdge: Bool
    let width: CGFloat
    let height: CGFloat
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let skin = Skin.named(settings.skin)
        let r: CGFloat = 16
        PressArea(button: button) { _ in
            Text(label)
                .font(.outfit(18, .heavy))
                .foregroundColor(skin.ink)
                .frame(width: width, height: height)
                .background(
                    UnevenRoundedRect(tl: leftEdge ? 0 : r, tr: leftEdge ? r : 0,
                                      br: leftEdge ? r : 0, bl: leftEdge ? 0 : r)
                        .fill(skin.button)
                        .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
                )
        }
    }
}

/// Rectangle with individual corner radii (works on iOS 16).
struct UnevenRoundedRect: Shape {
    var tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr,
                 startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        p.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br,
                 startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl,
                 startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        p.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl,
                 startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

struct SideIcon: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 22, weight: .regular))
                .foregroundColor(Color(hex: 0x8B8E96))
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }
}

// MARK: - Controller body

/// The controller housing below the screens (portrait) or the overlay at the sides (landscape).
struct ControllerBody: View {
    let size: CGSize
    let landscape: Bool
    let onMenu: () -> Void
    @EnvironmentObject var settings: AppSettings

    /// One percent of the reference width.
    private var u: CGFloat { landscape ? min(size.width / 100, size.height / 100 * 0.95) : size.width / 100 }

    var body: some View {
        let W = size.width, H = size.height
        let skin = Skin.named(settings.skin)
        ZStack {
            if landscape {
                HStack(spacing: 6) {
                    ShoulderTab(button: .zl, label: "ZL", leftEdge: true, width: 70, height: 38)
                    ShoulderTab(button: .l, label: "L", leftEdge: true, width: 70, height: 38)
                }
                .position(x: 76, y: 19)
                HStack(spacing: 6) {
                    ShoulderTab(button: .r, label: "R", leftEdge: false, width: 70, height: 38)
                    ShoulderTab(button: .zr, label: "ZR", leftEdge: false, width: 70, height: 38)
                }
                .position(x: W - 76, y: 19)
            }

            Stick(isCStick: false, size: u * 38, knobSize: u * 24)
                .position(p(0.23, 0.28, 0.11, 0.40))
            DPad(size: u * 32)
                .position(p(0.33, 0.71, 0.13, 0.77))
            Stick(isCStick: true, size: u * 15, knobSize: u * 12)
                .position(p(0.69, 0.72, 0.76, 0.76))

            FaceButton(button: .x, letter: "X", color: Color(hex: 0x3D7BFF), size: u * 15)
                .position(p(0.735, 0.13, 0.87, 0.24))
            FaceButton(button: .y, letter: "Y", color: Color(hex: 0x2BA36B), size: u * 15)
                .position(p(0.60, 0.30, 0.795, 0.42))
            FaceButton(button: .a, letter: "A", color: Color(hex: 0xE2485E), size: u * 15)
                .position(p(0.87, 0.30, 0.945, 0.42))
            FaceButton(button: .b, letter: "B", color: Color(hex: 0xC9A23A), size: u * 15)
                .position(p(0.735, 0.47, 0.87, 0.60))

            Button(action: onMenu) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: u * 4.6))
                    .foregroundColor(skin.ink)
                    .frame(width: u * 15, height: u * 7.5)
                    .background(Capsule().fill(skin.button).overlay(Capsule().stroke(skin.rim, lineWidth: u * 0.7)))
            }
            .accessibilityLabel("Menü")
            .position(p(0.13, 0.93, 0.06, 0.93))

            SmallButton(button: .select, label: "SELECT", labelFirst: true, u: u)
                .position(p(0.59, 0.93, 0.79, 0.93))
            SmallButton(button: .start, label: "START", labelFirst: false, u: u)
                .position(p(0.83, 0.93, 0.93, 0.93))
        }
        .frame(width: W, height: H)
        .opacity(settings.buttonOpacity)
    }

    /// Position as a fraction of the area – portrait values first, landscape values second.
    private func p(_ px: CGFloat, _ py: CGFloat, _ lx: CGFloat, _ ly: CGFloat) -> CGPoint {
        landscape ? CGPoint(x: size.width * lx, y: size.height * ly)
                  : CGPoint(x: size.width * px, y: size.height * py)
    }
}
