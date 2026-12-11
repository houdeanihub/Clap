import SwiftUI

struct GameView: View {
    let game: Game

    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var library: Library
    @ObservedObject private var emulator = Emulator.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var showMenu = false
    @State private var startError: String?
    @State private var started = false

    var body: some View {
        let skin = Skin.named(settings.skin)
        GeometryReader { geo in
            ZStack {
                skin.background.ignoresSafeArea()
                if geo.size.width > geo.size.height {
                    HStack(spacing: 8) {
                        LeftCluster().opacity(settings.buttonOpacity)
                        VStack(spacing: 6) {
                            ScreensView(layout: settings.layout)
                            MiddleButtons(horizontal: true) { openMenu() }
                                .opacity(settings.buttonOpacity)
                        }
                        RightCluster().opacity(settings.buttonOpacity)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                } else {
                    VStack(spacing: 0) {
                        ScreensView(layout: settings.layout)
                        HStack(alignment: .bottom, spacing: 0) {
                            LeftCluster()
                            Spacer(minLength: 4)
                            MiddleButtons { openMenu() }.padding(.bottom, 6)
                            Spacer(minLength: 4)
                            RightCluster()
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                        .opacity(settings.buttonOpacity)
                    }
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear(perform: start)
        .onDisappear { emulator.stop() }
        .onChange(of: settings.fastForward) { _ in emulator.applySpeed(settings) }
        .onChange(of: settings.fastForwardSpeed) { _ in emulator.applySpeed(settings) }
        .onChange(of: scenePhase) { phase in
            if phase != .active { emulator.pause(true) } else if !showMenu { emulator.pause(false) }
        }
        .sheet(isPresented: $showMenu, onDismiss: { emulator.pause(false) }) {
            MenuSheet(game: game) {
                showMenu = false
                emulator.stop()
                dismiss()
            }
            .environmentObject(settings)
            .environmentObject(library)
        }
        .alert("Spiel konnte nicht starten", isPresented: Binding(
            get: { startError != nil }, set: { if !$0 { startError = nil } })) {
            Button("OK") { dismiss() }
        } message: {
            Text(startError ?? "")
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        library.markPlayed(game)
        if !emulator.start(game: game, settings: settings) {
            startError = (emulator.errorMessage ?? "Unbekannter Fehler")
                + "\n\nDetails stehen in der Datei Logs/clap.log (Dateien-App → Clap)."
        }
    }

    private func openMenu() {
        emulator.pause(true)
        showMenu = true
    }
}
