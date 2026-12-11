import SwiftUI

/// User settings, stored in UserDefaults.
final class AppSettings: ObservableObject {
    private static let d = UserDefaults.standard

    /// "stack", "big" or "side"
    @Published var layout: String { didSet { Self.d.set(layout, forKey: "layout") } }
    /// "graphit", "koralle", "eis" or "kreide"
    @Published var skin: String { didSet { Self.d.set(skin, forKey: "skin") } }
    @Published var buttonOpacity: Double { didSet { Self.d.set(buttonOpacity, forKey: "buttonOpacity") } }
    @Published var fastForward: Bool { didSet { Self.d.set(fastForward, forKey: "fastForward") } }
    @Published var fastForwardSpeed: Double { didSet { Self.d.set(fastForwardSpeed, forKey: "fastForwardSpeed") } }
    @Published var vibration: Bool { didSet { Self.d.set(vibration, forKey: "vibration") } }
    /// 0 = leicht, 1 = mittel, 2 = stark
    @Published var vibrationStrength: Int { didSet { Self.d.set(vibrationStrength, forKey: "vibrationStrength") } }

    init() {
        let d = Self.d
        d.register(defaults: [
            "layout": "stack", "skin": "graphit", "buttonOpacity": 0.9,
            "fastForward": false, "fastForwardSpeed": 3.0,
            "vibration": true, "vibrationStrength": 1,
        ])
        layout = d.string(forKey: "layout") ?? "stack"
        skin = d.string(forKey: "skin") ?? "graphit"
        buttonOpacity = d.double(forKey: "buttonOpacity")
        fastForward = d.bool(forKey: "fastForward")
        fastForwardSpeed = d.double(forKey: "fastForwardSpeed")
        vibration = d.bool(forKey: "vibration")
        vibrationStrength = d.integer(forKey: "vibrationStrength")
    }
}
