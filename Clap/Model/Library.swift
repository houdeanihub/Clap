import SwiftUI
import UIKit

struct Game: Identifiable, Hashable {
    /// File name inside Documents/Games.
    let id: String
    var name: String
    var lastPlayed: Date?

    var url: URL { Paths.games.appendingPathComponent(id) }
    var coverURL: URL { Paths.covers.appendingPathComponent(id + ".jpg") }
}

private struct GameMeta: Codable {
    var name: String
    var lastPlayed: Date?
}

/// The game library: every supported file in Documents/Games.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var games: [Game] = []
    /// Bumped whenever a cover changes so views reload images.
    @Published private(set) var coverVersion = 0

    static let extensions: Set<String> = ["3ds", "cci", "cxi", "3dsx", "app", "elf", "axf", "zcci", "zcxi", "z3dsx"]
    /// Archives that are unpacked on import.
    static let archives: Set<String> = ["7z"]

    /// True while a .7z archive is being unpacked.
    @Published private(set) var unpacking = false

    private var meta: [String: GameMeta] = [:]

    init() {
        if let data = try? Data(contentsOf: Paths.library),
           let decoded = try? JSONDecoder().decode([String: GameMeta].self, from: data) {
            meta = decoded
        }
    }

    func refresh() {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Paths.games.path)) ?? []
        // .7z archives copied in via the Files app are unpacked in the background.
        let archives = files.filter { Self.archives.contains(($0 as NSString).pathExtension.lowercased()) }
        if !archives.isEmpty && !unpacking {
            Task { await unpackInPlace(archives.map { Paths.games.appendingPathComponent($0) }) }
        }
        games = files
            .filter { Self.extensions.contains(($0 as NSString).pathExtension.lowercased()) }
            .map { file in
                let m = meta[file]
                return Game(id: file, name: m?.name ?? Self.cleanName(file), lastPlayed: m?.lastPlayed)
            }
            .sorted {
                switch ($0.lastPlayed, $1.lastPlayed) {
                case let (a?, b?): return a > b
                case (_?, nil): return true
                case (nil, _?): return false
                default: return $0.name.localizedCompare($1.name) == .orderedAscending
                }
            }
    }

    /// "Mein_Spiel (Europe) [v1].3ds" → "Mein Spiel"
    static func cleanName(_ file: String) -> String {
        var n = (file as NSString).deletingPathExtension
        n = n.replacingOccurrences(of: "_", with: " ")
        n = n.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        n = n.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? file : n
    }

    /// Copies picked files into the library; .7z archives are unpacked. Returns how many games were added.
    @discardableResult
    func importFiles(_ urls: [URL]) async -> Int {
        var added = 0
        let allowed = Self.extensions
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            if Self.archives.contains(ext) {
                unpacking = true
                let found = (try? await Task.detached {
                    try ArchiveExtractor.extract7z(url, into: Paths.games, allowed: allowed)
                }.value) ?? []
                unpacking = false
                added += found.count
            } else if allowed.contains(ext) {
                let target = Paths.games.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.removeItem(at: target)
                if (try? FileManager.default.copyItem(at: url, to: target)) != nil { added += 1 }
            }
        }
        refresh()
        return added
    }

    /// Unpacks archives that already sit in the Games folder and removes them afterwards.
    private func unpackInPlace(_ archives: [URL]) async {
        unpacking = true
        let allowed = Self.extensions
        for archive in archives {
            let found = (try? await Task.detached {
                try ArchiveExtractor.extract7z(archive, into: Paths.games, allowed: allowed)
            }.value) ?? []
            if !found.isEmpty { try? FileManager.default.removeItem(at: archive) }
        }
        unpacking = false
        refresh()
    }

    func markPlayed(_ game: Game) {
        var m = meta[game.id] ?? GameMeta(name: game.name)
        m.lastPlayed = Date()
        meta[game.id] = m
        save()
        refresh()
    }

    func rename(_ game: Game, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        var m = meta[game.id] ?? GameMeta(name: trimmed)
        m.name = trimmed
        meta[game.id] = m
        save()
        refresh()
    }

    func setCover(_ game: Game, image: UIImage) {
        let side: CGFloat = 300
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let square = renderer.image { _ in
            let s = min(image.size.width, image.size.height)
            let scale = side / s
            let w = image.size.width * scale, h = image.size.height * scale
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        try? square.jpegData(compressionQuality: 0.85)?.write(to: game.coverURL)
        coverVersion += 1
    }

    func cover(for game: Game) -> UIImage? {
        UIImage(contentsOfFile: game.coverURL.path)
    }

    func delete(_ game: Game) {
        try? FileManager.default.removeItem(at: game.url)
        try? FileManager.default.removeItem(at: game.coverURL)
        try? FileManager.default.removeItem(at: Paths.states.appendingPathComponent(game.id))
        meta[game.id] = nil
        save()
        refresh()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(meta) { try? data.write(to: Paths.library) }
    }
}
