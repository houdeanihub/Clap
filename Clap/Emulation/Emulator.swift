import Foundation
import UIKit

/// Folders used by Clap. Documents is visible in the Files app.
enum Paths {
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let libraryDir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]

    static let games = documents.appendingPathComponent("Games", isDirectory: true)
    static let covers = documents.appendingPathComponent("Covers", isDirectory: true)
    static let states = documents.appendingPathComponent("States", isDirectory: true)
    /// Azahar's own data (game saves, sysdata, sdmc).
    static let threeDS = documents.appendingPathComponent("3DS", isDirectory: true)
    static let system = documents.appendingPathComponent("System", isDirectory: true)
    static let library = documents.appendingPathComponent("library.json")

    /// RetroArch workspace (config, core info, core options).
    static let libretro = libraryDir.appendingPathComponent("Libretro", isDirectory: true)

    static func prepare() {
        let fm = FileManager.default
        for dir in [games, covers, states, threeDS, system, libretro,
                    libretro.appendingPathComponent("info"),
                    libretro.appendingPathComponent("autoconfig"),
                    libretro.appendingPathComponent("config/Azahar")] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // Core info file – always refresh from the bundle.
        if let info = Bundle.main.url(forResource: "azahar_libretro", withExtension: "info") {
            let dest = libretro.appendingPathComponent("info/azahar_libretro.info")
            try? fm.removeItem(at: dest)
            try? fm.copyItem(at: info, to: dest)
        }
        // Button mapping for the on-screen controller ("Manic Controller") – always refresh.
        if let pad = Bundle.main.url(forResource: "ManicController", withExtension: "cfg") {
            let dest = libretro.appendingPathComponent("autoconfig/ManicController.cfg")
            try? fm.removeItem(at: dest)
            try? fm.copyItem(at: pad, to: dest)
        }
        // Default core options – only the first time, so later changes are kept.
        let opt = libretro.appendingPathComponent("config/Azahar/Azahar.opt")
        if !fm.fileExists(atPath: opt.path), let src = Bundle.main.url(forResource: "Azahar", withExtension: "opt") {
            try? fm.copyItem(at: src, to: opt)
        }
    }

    static func stateFolder(for game: Game) -> URL {
        let dir = states.appendingPathComponent(game.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// 3DS buttons.
enum PadButton: CaseIterable {
    case a, b, x, y, l, r, zl, zr, start, select, up, down, left, right

    var libretro: LibretroButton {
        switch self {
        case .a: return .A
        case .b: return .B
        case .x: return .X
        case .y: return .Y
        case .l: return .L1
        case .r: return .R1
        case .zl: return .L2
        case .zr: return .R2
        case .start: return .start
        case .select: return .select
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        }
    }
}

struct SaveSlot: Identifiable {
    let id: Int
    let date: Date?
    let thumbnail: UIImage?
}

/// Resumes a continuation exactly once, even if a callback fires twice or never.
private final class OnceBox<T> {
    private var done = false
    private let lock = NSLock()
    private let cont: CheckedContinuation<T, Never>
    init(_ c: CheckedContinuation<T, Never>) { cont = c }
    func resume(_ value: T) {
        lock.lock(); defer { lock.unlock() }
        guard !done else { return }
        done = true
        cont.resume(returning: value)
    }
}

/// Talks to Libretro.framework (RetroArch fork from Manic EMU) running the Azahar 3DS core.
@MainActor
final class Emulator: ObservableObject {
    static let shared = Emulator()

    @Published private(set) var isRunning = false
    @Published private(set) var jitActive = false
    @Published var errorMessage: String?
    /// Set when the game itself could not be loaded.
    @Published var loadError: String?

    private var core: LibretroCore { LibretroCore.sharedInstance() }
    private var pendingGame: Game?
    private(set) var gameLoaded = false
    private var lastLayout = ""
    private var speedTask: Task<Void, Never>?

    private var corePath: String? {
        Bundle.main.path(forResource: "azahar.libretro", ofType: "framework", inDirectory: "Frameworks")
    }

    // MARK: Lifecycle

    /// Prepares the runtime and returns the view the game renders into.
    /// The game is loaded as soon as the screen layout is known (see `updateLayout`).
    func start(game: Game, settings: AppSettings) -> UIView? {
        errorMessage = nil
        loadError = nil
        guard corePath != nil else {
            errorMessage = "Der Azahar-Kern fehlt in der App. Bitte den Build prüfen."
            return nil
        }
        Paths.prepare()
        core.workspace = Paths.libretro.path
        jitActive = LibretroCore.jitAvailable()

        core.updateLibretroConfig("savefile_directory", value: Paths.threeDS.path)
        core.updateLibretroConfig("system_directory", value: Paths.system.path)
        core.updateLibretroConfig("joypad_autoconfig_dir", value: Paths.libretro.appendingPathComponent("autoconfig").path)
        core.updateLibretroConfig("input_joypad_driver", value: "manic")
        core.updateLibretroConfig("input_autodetect_enable", value: "true")
        core.updateLibretroConfig("input_auto_game_focus", value: "1")
        core.updateConfig("Azahar", configs: [
            "citra_use_cpu_jit": jitActive ? "enabled" : "disabled",
            "citra_use_fastinterp": "enabled",
            "citra_layout_option": "custom",
            "citra_use_virtual_sd": "enabled",
            // Wie Manic: Eingaben kommen vom Frontend (Bildschirmtasten), Touch aktiv
            "citra_input_type": "frontend",
            "citra_touch_touchscreen": "enabled",
        ], reload: false)

        let vc = core.start(withCustomSaveDir: Paths.threeDS.path)
        pendingGame = game
        gameLoaded = false
        lastLayout = ""
        isRunning = true
        return vc.view
    }

    /// Called by the screen view whenever its size or the layout changes.
    /// `layout` = "topX,topY,topW,topH,botX,botY,botW,botH,bufW,bufH" in pixels.
    func updateLayout(_ layout: String, settings: AppSettings) {
        guard isRunning else { return }
        if layout != lastLayout {
            lastLayout = layout
            core.set3DSCustomLayout(layout)
        }
        guard !gameLoaded, let game = pendingGame, let corePath else { return }
        gameLoaded = true
        let ok = core.loadGame(game.url.path, corePath: corePath, completion: nil)
        if !ok {
            loadError = "Das Spiel konnte nicht geladen werden. Ist die Datei entschlüsselt (.3ds/.cci)?"
        }
        // Azahar can crash when it starts in fast forward – apply the speed a bit later.
        speedTask?.cancel()
        speedTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.applySpeed(settings)
        }
    }

    func stop() {
        guard isRunning else { return }
        speedTask?.cancel()
        for b in PadButton.allCases { core.release(b.libretro, playerIndex: 0) }
        core.moveStick(true, x: 0, y: 0, playerIndex: 0)
        core.moveStick(false, x: 0, y: 0, playerIndex: 0)
        core.stop()
        pendingGame = nil
        gameLoaded = false
        isRunning = false
    }

    func pause(_ paused: Bool) {
        guard isRunning else { return }
        if paused { core.pause() } else { core.resume() }
    }

    func restart() {
        guard isRunning, gameLoaded else { return }
        core.reload()
    }

    func applySpeed(_ settings: AppSettings) {
        guard isRunning, gameLoaded else { return }
        let rate = settings.fastForward ? Float(settings.fastForwardSpeed) : 0
        core.setFastforwardFrameSkip(rate > 2)
        core.fastForward(rate)
    }

    // MARK: Input

    func press(_ button: PadButton, _ down: Bool) {
        if down { core.press(button.libretro, playerIndex: 0) } else { core.release(button.libretro, playerIndex: 0) }
    }

    /// Circle pad, -1…1, y positive = down (screen coordinates).
    func circlePad(x: CGFloat, y: CGFloat) {
        core.moveStick(true, x: x, y: -y, playerIndex: 0)
    }

    /// C-stick, -1…1, y positive = down.
    func cStick(x: CGFloat, y: CGFloat) {
        core.moveStick(false, x: x, y: -y, playerIndex: 0)
    }

    /// Touch in points, relative to the game view. nil = finger lifted.
    func touch(at point: CGPoint?) {
        if let point { core.sendTouchEventX(point.x, y: point.y) } else { core.releaseTouchEvent() }
    }

    // MARK: Save states

    private func statePath(_ game: Game, _ slot: Int) -> URL {
        Paths.stateFolder(for: game).appendingPathComponent("slot\(slot).state")
    }

    private func thumbPath(_ game: Game, _ slot: Int) -> URL {
        Paths.stateFolder(for: game).appendingPathComponent("slot\(slot).jpg")
    }

    func slots(for game: Game) -> [SaveSlot] {
        (0..<4).map { i in
            let p = statePath(game, i)
            let date = (try? FileManager.default.attributesOfItem(atPath: p.path)[.modificationDate]) as? Date
            let thumb = date == nil ? nil : UIImage(contentsOfFile: thumbPath(game, i).path)
            return SaveSlot(id: i, date: date, thumbnail: thumb)
        }
    }

    func saveState(_ game: Game, slot: Int) async -> Bool {
        guard isRunning, gameLoaded else { return false }
        let core = self.core
        let image: UIImage? = await withCheckedContinuation { c in
            let box = OnceBox(c)
            core.snapshot { box.resume($0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { box.resume(nil) }
        }
        if let jpg = image?.jpegData(compressionQuality: 0.7) { try? jpg.write(to: thumbPath(game, slot)) }

        let saved: String? = await withCheckedContinuation { c in
            let box = OnceBox(c)
            let started = core.saveState { box.resume($0) }
            if !started { box.resume(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { box.resume(nil) }
        }
        guard let saved else {
            errorMessage = "Speichern hat nicht geklappt."
            return false
        }
        let target = statePath(game, slot)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.copyItem(at: URL(fileURLWithPath: saved), to: target)
            return true
        } catch {
            errorMessage = "Spielstand konnte nicht abgelegt werden."
            return false
        }
    }

    func loadState(_ game: Game, slot: Int) async -> Bool {
        guard isRunning, gameLoaded else { return false }
        let path = statePath(game, slot).path
        guard FileManager.default.fileExists(atPath: path) else { return false }
        let ok = core.loadState(path)
        if !ok { errorMessage = "Laden hat nicht geklappt." }
        return ok
    }
}
