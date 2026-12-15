import Foundation
import PLzmaSDK

/// Unpacks game files from .7z archives (same library Manic EMU uses).
enum ArchiveExtractor {
    /// Extracts every file with an allowed extension from `archive` into `folder` (flat, without subfolders).
    /// Returns the extracted files.
    static func extract7z(_ archive: URL, into folder: URL, allowed: Set<String>) throws -> [URL] {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("unpack-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        let stream = try InStream(path: try PLzmaSDK.Path(archive.path))
        let decoder = try PLzmaSDK.Decoder(stream: stream, fileType: .sevenZ)
        guard try decoder.open() else { return [] }

        var results: [URL] = []
        let count = try decoder.count()
        for index in 0..<count {
            let item = try decoder.item(at: index)
            if item.isDir { continue }
            let inner = try item.path().description
            let name = (inner as NSString).lastPathComponent
            guard !name.hasPrefix("."), allowed.contains((name as NSString).pathExtension.lowercased()) else { continue }

            let items = try ItemArray(capacity: 1)
            try items.add(item: item)
            guard try decoder.extract(items: items, to: try PLzmaSDK.Path(temp.path), itemsFullPath: false) else { continue }

            let extracted = temp.appendingPathComponent(name)
            let target = folder.appendingPathComponent(name)
            try? fm.removeItem(at: target)
            try fm.moveItem(at: extracted, to: target)
            results.append(target)
        }
        return results
    }
}
