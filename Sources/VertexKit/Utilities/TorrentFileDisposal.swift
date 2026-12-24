import Darwin
import Foundation

/// Moves the files of a removed torrent to the Trash. Nothing is ever deleted
/// permanently, symlinks are never followed below the download folder, and
/// files that do not belong to the torrent stay where they are.
enum TorrentFileDisposal {
    /// What a torrent owns on disk, read before it leaves the session.
    struct Content: Sendable {
        let savePath: String
        /// Paths relative to `savePath`, as listed by the torrent.
        let files: [String]
        /// libtorrent's own `.parts` files, holding pieces of skipped files.
        let partFiles: [String]
    }

    typealias Trash = @Sendable (URL) throws -> Void

    /// Returns the items that could not be moved; empty when all went.
    static func moveToTrash(_ content: Content, trash: Trash) -> [URL] {
        guard !content.savePath.isEmpty else { return [] }
        // The download folder itself may well be a link the user chose.
        let base = URL(fileURLWithPath: content.savePath, isDirectory: true).resolvingSymlinksInPath()
        var leftBehind: [URL] = []
        func move(_ url: URL) {
            do {
                try trash(url)
            } catch {
                leftBehind.append(url)
            }
        }

        if let root = exclusiveFolder(base: base, files: content.files) {
            move(root)
        } else {
            var folders: Set<String> = []
            for file in content.files {
                guard let url = itemURL(base: base, relativePath: file),
                    fileType(url.path).map({ $0 != S_IFDIR }) == true
                else { continue }
                move(url)
                var folder = url.deletingLastPathComponent()
                while folder.path.count > base.path.count {
                    folders.insert(folder.path)
                    folder.deleteLastPathComponent()
                }
            }
            // rmdir only removes a folder that is already empty.
            for folder in folders.sorted(by: { $0.count > $1.count }) {
                _ = rmdir(folder)
            }
        }

        for part in content.partFiles {
            if let url = itemURL(base: base, relativePath: part), fileType(url.path) == S_IFREG {
                move(url)
            }
        }
        return leftBehind
    }

    /// The torrent's own top folder, when nothing but its files is inside.
    private static func exclusiveFolder(base: URL, files: [String]) -> URL? {
        let split = files.map { $0.split(separator: "/", maxSplits: 1).map(String.init) }
        guard let name = split.first?.first,
            split.allSatisfy({ $0.count == 2 && $0[0] == name }),
            let root = itemURL(base: base, relativePath: name),
            fileType(root.path) == S_IFDIR,
            let entries = FileManager.default.enumerator(atPath: root.path)
        else { return nil }
        let owned = Set(split.map { $0[1] })
        while let entry = entries.nextObject() as? String {
            let type = fileType(root.path + "/" + entry)
            if type == S_IFDIR { continue }
            guard type != nil, owned.contains(entry) || (entry as NSString).lastPathComponent == ".DS_Store"
            else { return nil }
        }
        return root
    }

    /// A path inside `base` reached without crossing any symlinked folder.
    private static func itemURL(base: URL, relativePath: String) -> URL? {
        guard let url = TorrentEngine.safeTorrentChildURL(savePath: base.path, name: relativePath) else {
            return nil
        }
        var folder = url.deletingLastPathComponent()
        while folder.path.count > base.path.count {
            guard fileType(folder.path) == S_IFDIR else { return nil }
            folder.deleteLastPathComponent()
        }
        return url
    }

    private static func fileType(_ path: String) -> mode_t? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return info.st_mode & S_IFMT
    }
}
