import CTorrent
import Foundation

/// A `.torrent` file read once, so the add sheet can list its files and add
/// exactly the bytes it showed.
package struct TorrentPreview: Sendable, Equatable {
    package struct File: Decodable, Sendable, Equatable, Identifiable {
        package let index: Int
        package let path: String
        package let size: Int64
        package var id: Int { index }
    }

    package let data: Data
    package let name: String
    /// Includes the padding files that `files` leaves out.
    package let fileCount: Int
    package let files: [File]

    static let maximumBytes = 10 * 1024 * 1024

    package func selectedSize(excluding excluded: Set<Int>) -> Int64 {
        files.reduce(0) { excluded.contains($1.index) ? $0 : $0 + $1.size }
    }

    /// One priority per file for the bridge, or nil when nothing is skipped.
    package func priorities(excluding excluded: Set<Int>) -> [Int32]? {
        guard !excluded.isEmpty else { return nil }
        return (0..<fileCount).map { excluded.contains($0) ? 0 : 4 }
    }

    /// Blocking: call it off the main actor. Nil if the file is not a readable
    /// `.torrent` of an acceptable size.
    package static func load(_ url: URL) -> TorrentPreview? {
        // A link the user picked is followed; a FIFO or a huge file is not read.
        let resolved = url.resolvingSymlinksInPath()
        guard let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true, let size = values.fileSize, size <= maximumBytes,
            let data = try? Data(contentsOf: resolved), data.count <= maximumBytes
        else { return nil }
        return parse(data)
    }

    package static func parse(_ data: Data) -> TorrentPreview? {
        let json = data.withUnsafeBytes { buffer -> UnsafeMutablePointer<CChar>? in
            guard let base = buffer.baseAddress else { return nil }
            return vt_torrent_buffer_info_json(base.assumingMemoryBound(to: CChar.self), Int32(buffer.count))
        }
        guard let json else { return nil }
        defer { vt_free_string(json) }
        struct Info: Decodable {
            let name: String
            let fileCount: Int
            let files: [File]
            enum CodingKeys: String, CodingKey {
                case name, files
                case fileCount = "file_count"
            }
        }
        guard let info = try? JSONDecoder().decode(Info.self, from: Data(String(cString: json).utf8)) else {
            return nil
        }
        return TorrentPreview(data: data, name: info.name, fileCount: info.fileCount, files: info.files)
    }
}

/// Free space where a download would go; the folder may not exist yet.
package func availableCapacity(at path: String) -> Int64? {
    guard !path.isEmpty else { return nil }
    var url = URL(fileURLWithPath: path, isDirectory: true)
    while !FileManager.default.fileExists(atPath: url.path), url.path != "/" {
        url.deleteLastPathComponent()
    }
    let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    return values?.volumeAvailableCapacityForImportantUsage
}
