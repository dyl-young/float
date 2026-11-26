import AppKit
import FloatCore

@MainActor
final class DraftImageClipboard {
    enum CopyError: Error { case pasteboardWriteFailed }

    func copy(
        _ images: [ImageAttachment], to pasteboard: NSPasteboard = .general,
        opening open: () -> Bool
    ) throws -> Bool {
        guard !images.isEmpty else { return open() }

        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(
            path: "Float-draft-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        var keepFiles = false
        defer {
            if !keepFiles { try? files.removeItem(at: directory) }
        }

        let urls = try images.enumerated().map { index, image in
            // Separate folders preserve names when several images have the same filename.
            let folder = directory.appending(path: String(index), directoryHint: .isDirectory)
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
            let name = URL(fileURLWithPath: image.name).lastPathComponent
            let url = folder.appending(path: filename(name, mimeType: image.mimeType), directoryHint: .notDirectory)
            try image.data.write(to: url, options: .atomic)
            return url
        }

        guard open() else { return false }
        pasteboard.clearContents()
        guard pasteboard.writeObjects(urls.map { $0 as NSURL }) else {
            throw CopyError.pasteboardWriteFailed
        }

        keepFiles = true
        let changeCount = pasteboard.changeCount
        Task { @MainActor in
            // Keep file URLs usable while on the clipboard and let any in-flight paste read
            // the files after the clipboard changes.
            while pasteboard.changeCount == changeCount {
                try? await Task.sleep(for: .seconds(60))
            }
            try? await Task.sleep(for: .seconds(600))
            try? files.removeItem(at: directory)
        }
        return true
    }

    private func filename(_ original: String, mimeType: String) -> String {
        let ext: String
        switch mimeType {
        case "image/jpeg": ext = "jpg"
        case "image/gif": ext = "gif"
        case "image/webp": ext = "webp"
        default: ext = "png"
        }
        var stem = (original as NSString).deletingPathExtension
        while stem.utf8.count > 240 { stem.removeLast() }
        if stem.isEmpty || stem == "." || stem == ".." || stem.contains("/") { stem = "Image" }
        return "\(stem).\(ext)"
    }
}
