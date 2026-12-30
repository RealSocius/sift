import AppKit
import ImageIO

/// A picture from the plugin's folder or its data folder. Read together with
/// the answer it is in, so off the main thread.
struct PluginImage: Decodable {
    /// Where the decoder finds the folders.
    static let foldersKey = CodingUserInfoKey(rawValue: "folders")!

    private static let maxFileSize = 20_000_000
    /// Enough for the largest place it is shown in, on a sharp display.
    private static let maxPixelSize = 128
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 200
        return cache
    }()

    /// Nil if there is no such picture.
    let image: NSImage?

    init(from decoder: Decoder) throws {
        let path = try decoder.singleValueContainer().decode(String.self)
        image = Self.load(path, from: decoder.userInfo[Self.foldersKey] as? [URL] ?? [])
    }

    /// Relative paths start in the first folder.
    private static func load(_ path: String, from folders: [URL]) -> NSImage? {
        guard let first = folders.first else { return nil }
        let file = URL(fileURLWithPath: path, relativeTo: first).resolvingSymlinksInPath()
        // Sift may read more than the plugin, and must not do so for it.
        guard folders.contains(where: { file.path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }),
              let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
              values.isRegularFile == true, let size = values.fileSize, size <= maxFileSize
        else { return nil }
        let key = "\(file.path) \(size) \(values.contentModificationDate?.timeIntervalSince1970 ?? 0)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let image = makeThumbnail(of: file) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private static func makeThumbnail(of file: URL) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}
