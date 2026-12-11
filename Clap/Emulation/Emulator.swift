import CoreGraphics
import Foundation
import UIKit

/// Folders inside the app's Documents directory (visible in the Files app).
enum Paths {
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let games = documents.appendingPathComponent("Games", isDirectory: true)
    static let system = documents.appendingPathComponent("System", isDirectory: true)
    static let saves = documents.appendingPathComponent("Saves", isDirectory: true)
    static let states = documents.appendingPathComponent("States", isDirectory: true)
    static let covers = documents.appendingPathComponent("Covers", isDirectory: true)
    static let logs = documents.appendingPathComponent("Logs", isDirectory: true)
    static let log = logs.appendingPathComponent("clap.log")
    static let library = documents.appendingPathComponent("library.json")

    static func prepare() {
        for dir in [games, system, saves, states, covers, logs] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // Keep the log small: start fresh when it grows past 2 MB.
        if let size = try? FileManager.default.attributesOfItem(atPath: log.path)[.size] as? Int, size > 2_000_000 {
            try? FileManager.default.removeItem(at: log)
        }
    }

    static func stateFolder(for game: Game) -> URL {
        let dir = states.appendingPathComponent(game.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// 3DS buttons with their libretro joypad ids.
enum PadButton: CaseIterable {
    case a, b, x, y, l, r, zl, zr, start, select, up, down, left, right

    var retroID: Int32 {
        switch self {
        case .b: return 0
        case .y: return 1
        case .select: return 2
        case .start: return 3
        case .up: return 4
        case .down: return 5
        case .left: return 6
        case .right: return 7
        case .a: return 8
        case .x: return 9
        case .l: return 10
        case .r: return 11
        case .zl: return 12
        case .zr: return 13
        }
    }
}

struct SaveSlot: Identifiable {
    let id: Int
    let date: Date?
    let thumbnail: UIImage?
}

@MainActor
final class Emulator: ObservableObject {
    static let shared = Emulator()

    @Published private(set) var isRunning = false
    @Published private(set) var jitActive = false
    @Published var errorMessage: String?

    private let audio = AudioOutput()
    private var coreLoaded = false
    private var frameBuffer = [UInt8]()
    /// The most recent frame, used for save-state thumbnails.
    private(set) var lastFrame: CGImage?

    // MARK: Lifecycle

    func start(game: Game, settings: AppSettings) -> Bool {
        errorMessage = nil
        if !coreLoaded {
            guard let core = Bundle.main.privateFrameworksURL?
                .appendingPathComponent("Azahar.framework/Azahar"),
                FileManager.default.fileExists(atPath: core.path) else {
                errorMessage = "Der Azahar-Kern fehlt in der App. Bitte den Build prüfen."
                return false
            }
            jitActive = JIT.isAvailable
            let rc = clap_core_load(core.path, Paths.system.path, Paths.saves.path, Paths.log.path, jitActive ? 1 : 0)
            guard rc == 0 else {
                errorMessage = String(cString: clap_last_error())
                return false
            }
            coreLoaded = true
        }

        // Core options. Software rendering until the Vulkan path is built.
        clap_set_option("citra_graphics_api", "Software")
        clap_set_option("citra_layout_option", "default")
        clap_set_option("citra_swap_screen", "Top")
        clap_set_option("citra_enable_touch_touchscreen", "enabled")
        clap_set_option("citra_enable_mouse_touchscreen", "disabled")
        clap_set_option("citra_use_virtual_sd", "enabled")

        guard clap_game_load(game.url.path) == 0 else {
            errorMessage = String(cString: clap_last_error())
            return false
        }
        lastFrame = nil
        audio.start(sampleRate: clap_sample_rate())
        applySpeed(settings)
        clap_start()
        isRunning = true
        return true
    }

    func stop() {
        guard isRunning else { return }
        clap_stop()
        audio.stop()
        for b in PadButton.allCases { clap_set_button(b.retroID, 0) }
        clap_set_analog(0, 0)
        isRunning = false
    }

    func pause(_ paused: Bool) {
        clap_set_paused(paused ? 1 : 0)
    }

    func applySpeed(_ settings: AppSettings) {
        clap_set_speed(settings.fastForward ? Float(settings.fastForwardSpeed) : 1)
    }

    var fps: Float { clap_measured_fps() }

    // MARK: Input

    func press(_ button: PadButton, _ down: Bool) {
        clap_set_button(button.retroID, down ? 1 : 0)
    }

    func analog(x: CGFloat, y: CGFloat) {
        clap_set_analog(Float(x), Float(y))
    }

    /// u/v in 0…1 on the whole video frame.
    func touch(u: CGFloat, v: CGFloat, down: Bool) {
        clap_set_pointer(Float(u), Float(v), down ? 1 : 0)
    }

    // MARK: Video

    /// Returns a new frame if one arrived since `last`.
    func pollFrame(after last: UInt64) -> (image: CGImage, number: UInt64)? {
        var w: Int32 = 0, h: Int32 = 0
        var n: UInt64 = 0
        guard clap_frame_info(&w, &h, &n) != 0, n != last, w > 0, h > 0 else { return nil }
        let bytes = Int(w) * Int(h) * 4
        if frameBuffer.count < bytes { frameBuffer = [UInt8](repeating: 0, count: bytes) }
        let copied = frameBuffer.withUnsafeMutableBytes { clap_copy_frame($0.baseAddress, Int32(bytes)) }
        guard Int(copied) == bytes,
              let provider = CGDataProvider(data: Data(frameBuffer[0..<bytes]) as CFData),
              let image = CGImage(width: Int(w), height: Int(h), bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: Int(w) * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue
                                                           | CGImageAlphaInfo.noneSkipFirst.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else { return nil }
        lastFrame = image
        return (image, n)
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
        let path = statePath(game, slot).path
        if let frame = lastFrame,
           let top = frame.cropping(to: CGRect(x: 0, y: 0, width: frame.width, height: frame.height / 2)),
           let jpg = UIImage(cgImage: top).jpegData(compressionQuality: 0.7) {
            try? jpg.write(to: thumbPath(game, slot))
        }
        let rc = await Task.detached { clap_save_state(path) }.value
        if rc != 0 { errorMessage = String(cString: clap_last_error()) }
        return rc == 0
    }

    func loadState(_ game: Game, slot: Int) async -> Bool {
        let path = statePath(game, slot).path
        let rc = await Task.detached { clap_load_state(path) }.value
        if rc != 0 { errorMessage = String(cString: clap_last_error()) }
        return rc == 0
    }
}
