import SwiftUI

struct MenuSheet: View {
    let game: Game
    let onQuit: () -> Void

    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var emulator = Emulator.shared
    @Environment(\.dismiss) private var dismiss
    @State private var slots: [SaveSlot] = []
    @State private var busy = false
    @State private var notice: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(game.name).font(.outfit(22, .bold)).foregroundColor(Theme.ink).lineLimit(1)
                    Spacer()
                    Text("Pausiert")
                        .font(.outfit(13, .semibold))
                        .foregroundColor(Theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(Capsule().fill(Color(hex: 0x33251F)))
                }
                if let notice {
                    Text(notice).font(.outfit(14, .semibold)).foregroundColor(Theme.ice).padding(.top, 8)
                }

                label("Spielstände")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(slots) { slot in slotView(slot) }
                }

                label("Bildschirm-Layout")
                Picker("Layout", selection: $settings.layout) {
                    Text("Gestapelt").tag("stack")
                    Text("Groß oben").tag("big")
                    Text("Nebeneinander").tag("side")
                }
                .pickerStyle(.segmented)

                label("Skin")
                HStack(spacing: 10) {
                    ForEach(Skin.all, id: \.key) { s in
                        Button { settings.skin = s.key } label: {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(s.skin.button)
                                .frame(width: 56, height: 56)
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(settings.skin == s.key ? Theme.ice : .clear, lineWidth: 3))
                        }
                        .accessibilityLabel(s.name)
                    }
                }

                Toggle("Schnellvorlauf", isOn: $settings.fastForward).toggleStyle(.switch).tint(Theme.accent).row()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tempo: \(speedText)×").font(.outfit(16))
                    Slider(value: Binding(get: { settings.fastForwardSpeed },
                                          set: { settings.fastForwardSpeed = $0; settings.fastForward = true }),
                           in: 1.5...5, step: 0.5)
                        .tint(Theme.accent)
                }
                .padding(.top, 6)

                Toggle("Vibration bei Tastendruck", isOn: $settings.vibration).toggleStyle(.switch).tint(Theme.accent).row()
                Picker("Stärke", selection: $settings.vibrationStrength) {
                    Text("Leicht").tag(0)
                    Text("Mittel").tag(1)
                    Text("Stark").tag(2)
                }
                .pickerStyle(.segmented)
                .disabled(!settings.vibration)
                .opacity(settings.vibration ? 1 : 0.4)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Tasten-Deckkraft").font(.outfit(16))
                    Slider(value: $settings.buttonOpacity, in: 0.3...1).tint(Theme.accent)
                }
                .padding(.top, 14)

                label("Leistung")
                Text(emulator.jitActive
                     ? "JIT aktiv"
                     : "JIT nicht aktiv – der Emulator läuft im langsameren Interpreter-Modus.")
                    .font(.outfit(14)).foregroundColor(Theme.muted)
                Text(String(format: "%.0f FPS", emulator.fps))
                    .font(.outfit(14)).foregroundColor(Theme.muted)

                HStack(spacing: 10) {
                    Button(action: onQuit) {
                        Text("Spiel beenden").frame(maxWidth: .infinity).frame(height: 48)
                            .background(Capsule().fill(Color(hex: 0x323743)))
                    }
                    Button { dismiss() } label: {
                        Text("Weiterspielen").frame(maxWidth: .infinity).frame(height: 48)
                            .foregroundColor(Theme.accentInk)
                            .background(Capsule().fill(Theme.accent))
                    }
                }
                .font(.outfit(16, .semibold))
                .foregroundColor(Theme.ink)
                .padding(.top, 22)
            }
            .padding(20)
        }
        .background(Theme.panel.ignoresSafeArea())
        .foregroundColor(Theme.ink)
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .disabled(busy)
        .onAppear { slots = emulator.slots(for: game) }
    }

    private var speedText: String {
        String(format: settings.fastForwardSpeed.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f" : "%.1f",
               settings.fastForwardSpeed).replacingOccurrences(of: ".", with: ",")
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.outfit(13, .semibold)).foregroundColor(Theme.muted)
            .padding(.top, 18).padding(.bottom, 8)
    }

    private func slotView(_ slot: SaveSlot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x111317))
                if let img = slot.thumbnail {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Text("Leer").font(.outfit(13)).foregroundColor(Theme.muted)
                }
            }
            .aspectRatio(5.0 / 3.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(slot.date?.clapAgo ?? "Slot \(slot.id + 1)").font(.outfit(13)).foregroundColor(Theme.muted)
            HStack(spacing: 6) {
                slotButton("Speichern") {
                    busy = true
                    let ok = await emulator.saveState(game, slot: slot.id)
                    notice = ok ? "In Slot \(slot.id + 1) gespeichert" : (emulator.errorMessage ?? "Fehler")
                    slots = emulator.slots(for: game)
                    busy = false
                }
                slotButton("Laden") {
                    busy = true
                    let ok = await emulator.loadState(game, slot: slot.id)
                    busy = false
                    if ok { dismiss() } else { notice = emulator.errorMessage ?? "Fehler" }
                }
                .disabled(slot.date == nil)
                .opacity(slot.date == nil ? 0.35 : 1)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel2))
    }

    private func slotButton(_ title: String, action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Text(title).font(.outfit(13, .semibold))
                .frame(maxWidth: .infinity).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x323743)))
        }
    }
}

private extension View {
    func row() -> some View {
        self.font(.outfit(16)).frame(minHeight: 48).padding(.top, 10)
    }
}
