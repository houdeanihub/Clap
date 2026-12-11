import SwiftUI

/// A single button. Press on touch down, release on touch up – works with several fingers.
struct PadKey: View {
    let button: PadButton
    let label: String
    var width: CGFloat = 50
    var height: CGFloat = 50
    var radius: CGFloat = 25
    var fontSize: CGFloat = 17

    @EnvironmentObject var settings: AppSettings
    @State private var pressed = false

    var body: some View {
        let skin = Skin.named(settings.skin)
        Text(label)
            .font(.outfit(fontSize, .heavy))
            .foregroundColor(skin.ink)
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(skin.button)
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(Color.black.opacity(0.22))
                            .frame(height: 3)
                            .mask(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    }
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            )
            .brightness(pressed ? 0.15 : 0)
            .scaleEffect(pressed ? 0.95 : 1)
            .offset(y: pressed ? 2 : 0)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !pressed {
                            pressed = true
                            Emulator.shared.press(button, true)
                            Haptics.tap(settings)
                        }
                    }
                    .onEnded { _ in
                        pressed = false
                        Emulator.shared.press(button, false)
                    }
            )
            .animation(.easeOut(duration: 0.06), value: pressed)
    }
}

struct ShoulderRow: View {
    let left: Bool

    var body: some View {
        HStack(spacing: 6) {
            if left {
                PadKey(button: .zl, label: "ZL", width: 54, height: 34, radius: 10, fontSize: 13)
                PadKey(button: .l, label: "L", width: 54, height: 34, radius: 10, fontSize: 13)
            } else {
                PadKey(button: .r, label: "R", width: 54, height: 34, radius: 10, fontSize: 13)
                PadKey(button: .zr, label: "ZR", width: 54, height: 34, radius: 10, fontSize: 13)
            }
        }
    }
}

struct DPad: View {
    @EnvironmentObject var settings: AppSettings
    let cell: CGFloat = 42

    var body: some View {
        let key = { (b: PadButton, l: String) in
            PadKey(button: b, label: l, width: cell, height: cell, radius: 8, fontSize: 15)
        }
        VStack(spacing: 0) {
            key(.up, "▲")
            HStack(spacing: 0) {
                key(.left, "◀")
                Rectangle().fill(Skin.named(settings.skin).button).brightness(-0.08)
                    .frame(width: cell, height: cell)
                key(.right, "▶")
            }
            key(.down, "▼")
        }
    }
}

struct FaceButtons: View {
    var body: some View {
        VStack(spacing: 2) {
            PadKey(button: .x, label: "X")
            HStack(spacing: 54) {
                PadKey(button: .y, label: "Y")
                PadKey(button: .a, label: "A")
            }
            PadKey(button: .b, label: "B")
        }
    }
}

struct CirclePad: View {
    @EnvironmentObject var settings: AppSettings
    @State private var knob: CGSize = .zero
    let size: CGFloat = 86
    let radius: CGFloat = 31

    var body: some View {
        let skin = Skin.named(settings.skin)
        ZStack {
            Circle().fill(Color.black.opacity(0.28))
                .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 2).blur(radius: 2))
            Circle().fill(skin.button)
                .frame(width: 50, height: 50)
                .shadow(color: .black.opacity(0.45), radius: 4, y: 3)
                .offset(knob)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    var dx = v.location.x - size / 2
                    var dy = v.location.y - size / 2
                    let d = (dx * dx + dy * dy).squareRoot()
                    if d > radius { dx *= radius / d; dy *= radius / d }
                    knob = CGSize(width: dx, height: dy)
                    Emulator.shared.analog(x: dx / radius, y: dy / radius)
                }
                .onEnded { _ in
                    knob = .zero
                    Emulator.shared.analog(x: 0, y: 0)
                }
        )
    }
}

struct MiddleButtons: View {
    var horizontal = false
    let onMenu: () -> Void

    var body: some View {
        let content = Group {
            PadKey(button: .select, label: "SELECT", width: 78, height: 30, radius: 15, fontSize: 12)
            PadKey(button: .start, label: "START", width: 78, height: 30, radius: 15, fontSize: 12)
            Button(action: onMenu) {
                Text("Menü")
                    .font(.outfit(15, .semibold))
                    .foregroundColor(Theme.accentInk)
                    .frame(width: 78, height: 40)
                    .background(Capsule().fill(Theme.accent))
            }
        }
        if horizontal {
            HStack(spacing: 10) { content }
        } else {
            VStack(spacing: 10) { content }
        }
    }
}

struct LeftCluster: View {
    var body: some View {
        VStack(spacing: 12) {
            ShoulderRow(left: true)
            CirclePad()
            DPad()
        }
    }
}

struct RightCluster: View {
    var body: some View {
        VStack(spacing: 12) {
            ShoulderRow(left: false)
            FaceButtons()
        }
    }
}
