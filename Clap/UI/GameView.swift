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
    @State private var gameView: UIView?
    @State private var notice: String?

    var body: some View {
        let skin = Skin.named(settings.skin)
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Color.black.ignoresSafeArea()
                if landscape {
                    screens(size: geo.size, side: 0)
                    ControllerBody(size: geo.size, landscape: true, onMenu: openMenu)
                } else {
                    let bodyHeight = geo.size.width * 0.88
                    VStack(spacing: 0) {
                        GeometryReader { sg in
                            screens(size: sg.size, side: max(48, sg.size.width * 0.11))
                        }
                        ControllerBody(size: CGSize(width: geo.size.width, height: bodyHeight),
                                       landscape: false, onMenu: openMenu)
                            .frame(width: geo.size.width, height: bodyHeight)
                            .padding(.bottom, geo.safeAreaInsets.bottom)
                            .background(
                                LinearGradient(colors: [skin.body, skin.body2], startPoint: .top, endPoint: .bottom)
                                    .clipShape(UnevenRoundedRect(tl: 30, tr: 30, br: 0, bl: 0))
                                    .ignoresSafeArea(edges: .bottom)
                            )
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
                if let notice {
                    Text(notice)
                        .font(.outfit(14, .semibold))
                        .foregroundColor(Theme.bg)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(Capsule().fill(Theme.ink))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 12)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear(perform: start)
        .onDisappear { emulator.stop() }
        .onChange(of: settings.fastForward) { _ in emulator.applySpeed(settings) }
        .onChange(of: settings.fastForwardSpeed) { _ in emulator.applySpeed(settings) }
        .onChange(of: emulator.loadError) { message in
            if let message { startError = message }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { emulator.pause(true) } else if !showMenu { emulator.pause(false) }
        }
        .sheet(isPresented: $showMenu, onDismiss: { emulator.pause(false) }) {
            MenuSheet(game: game) {
                showMenu = false
                quit()
            }
            .environmentObject(settings)
            .environmentObject(library)
        }
        .alert("Spiel konnte nicht starten", isPresented: Binding(
            get: { startError != nil }, set: { if !$0 { startError = nil } })) {
            Button("OK") { quit() }
        } message: {
            Text(startError ?? "")
        }
    }

    // MARK: Screens and side buttons

    private func screens(size: CGSize, side: CGFloat) -> some View {
        let lay = ScreenLayout.compute(size: size, mode: settings.layout, sideInset: side)
        let showSides = side > 0 && settings.layout != "side"
        return ZStack(alignment: .topLeading) {
            ScreensView(layout: lay, gameView: gameView, settings: settings)
            if showSides {
                sideColumn(left: true, lay: lay, width: lay.bottom.minX)
                sideColumn(left: false, lay: lay, width: size.width - lay.bottom.maxX)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func sideColumn(left: Bool, lay: ScreenLayout, width: CGFloat) -> some View {
        let tabHeight = min(66, max(40, lay.bottom.height / 3.6))
        let tabWidth = min(44, width)
        return VStack(spacing: 0) {
            VStack(spacing: 10) {
                if left {
                    SideIcon(systemName: "power", label: "Spiel beenden") { quit() }
                    SideIcon(systemName: "arrow.clockwise", label: "Neu starten") { emulator.restart() }
                } else {
                    SideIcon(systemName: "tray.and.arrow.down", label: "Schnell speichern") { quickSave() }
                    SideIcon(systemName: "tray.and.arrow.up", label: "Schnell laden") { quickLoad() }
                }
            }
            Spacer(minLength: 4)
            VStack(spacing: 5) {
                if left {
                    ShoulderTab(button: .zl, label: "ZL", leftEdge: true, width: tabWidth, height: tabHeight)
                    ShoulderTab(button: .l, label: "L", leftEdge: true, width: tabWidth, height: tabHeight)
                } else {
                    ShoulderTab(button: .zr, label: "ZR", leftEdge: false, width: tabWidth, height: tabHeight)
                    ShoulderTab(button: .r, label: "R", leftEdge: false, width: tabWidth, height: tabHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
        }
        .frame(width: max(width, 0), height: lay.bottom.height)
        .offset(x: left ? 0 : lay.bottom.maxX, y: lay.bottom.minY)
        .opacity(settings.buttonOpacity)
    }

    // MARK: Actions

    private func start() {
        guard !started else { return }
        started = true
        library.markPlayed(game)
        if let view = emulator.start(game: game, settings: settings) {
            gameView = view
        } else {
            startError = emulator.errorMessage ?? "Unbekannter Fehler"
        }
    }

    private func quit() {
        emulator.stop()
        dismiss()
    }

    private func openMenu() {
        emulator.pause(true)
        showMenu = true
    }

    private func quickSave() {
        Task {
            let ok = await emulator.saveState(game, slot: 0)
            show(ok ? "Schnell gespeichert (Slot 1)" : (emulator.errorMessage ?? "Speichern fehlgeschlagen"))
        }
    }

    private func quickLoad() {
        Task {
            let ok = await emulator.loadState(game, slot: 0)
            show(ok ? "Slot 1 geladen" : "Noch kein Schnell-Spielstand")
        }
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation { notice = nil } }
    }
}
