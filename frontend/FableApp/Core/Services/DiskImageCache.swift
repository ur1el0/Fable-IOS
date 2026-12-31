import CryptoKit
import Foundation
import ImageIO
import UIKit

@MainActor
public final class DiskImageCache {
    public static let shared = DiskImageCache()

    private let memoryCache = NSCache<NSURL, UIImage>()
    private let cacheDirectoryURL: URL
    private let diskStorage: DiskImageCacheStorage
    private var inFlightDownloads: [URL: Task<Data?, Never>] = [:]
    private let maximumConcurrentDownloads = 2

    private init() {
        let directoryURL = FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first?.appendingPathComponent("FableMangaCache", isDirectory: true)
            ?? FileManager.default.temporaryDirectory.appendingPathComponent(
                "FableMangaCache",
                isDirectory: true
            )
        cacheDirectoryURL = directoryURL
        let storage = DiskImageCacheStorage(
            directoryURL: directoryURL,
            maximumUsageBytes: 256 * 1024 * 1024
        )
        diskStorage = storage
        memoryCache.totalCostLimit = 96 * 1024 * 1024
        memoryCache.name = "FableMangaCache"
        Task { await storage.enforceLimit() }
    }

    public func image(for url: URL, targetWidthPixels: CGFloat? = nil) -> UIImage? {
        let cacheKey = memoryCacheKey(for: url, targetWidthPixels: targetWidthPixels)
        if let cachedImage = memoryCache.object(forKey: cacheKey) {
            return cachedImage
        }

        let fileURL: URL
        if url.isFileURL {
            guard LocalCBZGuard.isLocalComicFileURL(url) else {
                return nil
            }
            fileURL = url
        } else {
            fileURL = cacheFileURL(for: url)
        }

        guard
            let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
            let image = Self.downsampledImage(from: data, targetWidthPixels: targetWidthPixels)
        else {
            return nil
        }

        cacheInMemory(image, forKey: cacheKey)
        return image
    }

    public static func downsampledImage(from data: Data, targetWidthPixels: CGFloat?) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }

        let maxAllowedDimension: CGFloat = 4096
        let screenWidth = UIScreen.main.bounds.width * UIScreen.main.scale
        let desiredWidth = max(256, min(2400, targetWidthPixels ?? screenWidth))

        var thumbnailMaxPixel = maxAllowedDimension
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
           let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
           width > 0, height > 0 {
            let scaledHeight = height * (Double(desiredWidth) / width)
            let desiredLongestEdge = max(Double(desiredWidth), scaledHeight)
            let originalLongestEdge = max(width, height)
            // Never upscale beyond native image dimensions, and cap total decoded edge to avoid OOM on tall strips.
            thumbnailMaxPixel = CGFloat(min(originalLongestEdge, min(Double(maxAllowedDimension), desiredLongestEdge)))
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(thumbnailMaxPixel.rounded(.up)))
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data)
    }

    public func store(_ image: UIImage, for url: URL) async {
        guard let data = image.jpegData(compressionQuality: 0.88) ?? image.pngData() else {
            return
        }

        cacheInMemory(image, for: url)
        await write(data, for: url)
    }

    public func diskUsageInBytes() async -> Int64 {
        await diskStorage.diskUsageInBytes()
    }

    public func clearCache() async throws {
        inFlightDownloads.values.forEach { $0.cancel() }
        inFlightDownloads.removeAll()
        memoryCache.removeAllObjects()
        try await diskStorage.clear()
    }

    public func prefetch(urls: [URL]) async {
        var seen = Set<URL>()
        let uncachedURLs = urls.filter { url in
            guard
                let scheme = url.scheme?.lowercased(),
                scheme == "https",
                seen.insert(url).inserted
            else {
                return false
            }

            return image(for: url) == nil
        }

        guard !uncachedURLs.isEmpty else {
            return
        }

        for batchStart in stride(
            from: 0,
            to: uncachedURLs.count,
            by: maximumConcurrentDownloads
        ) {
            let batchEnd = min(batchStart + maximumConcurrentDownloads, uncachedURLs.count)
            let batch = Array(uncachedURLs[batchStart..<batchEnd])
            var pendingDownloads: [(URL, Task<Data?, Never>)] = []

            for url in batch {
                let task = inFlightDownloads[url] ?? Task.detached(priority: .utility) {
                    await RemoteImageDownloader.downloadData(from: url)
                }
                inFlightDownloads[url] = task
                pendingDownloads.append((url, task))
            }

            for (url, task) in pendingDownloads {
                guard
                    !task.isCancelled,
                    let data = await task.value,
                    let image = Self.downsampledImage(from: data, targetWidthPixels: nil)
                else {
                    inFlightDownloads[url] = nil
                    continue
                }

                let cacheKey = memoryCacheKey(for: url, targetWidthPixels: nil)
                if memoryCache.object(forKey: cacheKey) == nil {
                    cacheInMemory(image, forKey: cacheKey)
                    await write(data, for: url)
                }
                inFlightDownloads[url] = nil
            }
        }
    }

    private func cacheFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let filename = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectoryURL.appendingPathComponent(filename, isDirectory: false)
    }

    private func memoryCacheKey(for url: URL, targetWidthPixels: CGFloat?) -> NSURL {
        guard let targetWidthPixels else {
            return url as NSURL
        }
        let bucket = Int((targetWidthPixels / 64).rounded()) * 64
        return NSURL(string: "\(url.absoluteString)#w=\(bucket)") ?? (url as NSURL)
    }

    private func cacheInMemory(_ image: UIImage, for url: URL) {
        cacheInMemory(image, forKey: url as NSURL)
    }

    private func cacheInMemory(_ image: UIImage, forKey key: NSURL) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        memoryCache.setObject(image, forKey: key, cost: cost)
    }

    private func write(_ data: Data, for url: URL) async {
        await diskStorage.write(data, to: cacheFileURL(for: url))
    }
}

private actor DiskImageCacheStorage {
    private let directoryURL: URL
    private let maximumUsageBytes: Int64

    init(directoryURL: URL, maximumUsageBytes: Int64) {
        self.directoryURL = directoryURL
        self.maximumUsageBytes = maximumUsageBytes
    }

    func write(_ data: Data, to destinationURL: URL) {
        do {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
            try data.write(to: destinationURL, options: .atomic)
            evictOldestFilesIfNeeded()
        } catch {
            return
        }
    }

    func enforceLimit() {
        evictOldestFilesIfNeeded()
    }

    func diskUsageInBytes() -> Int64 {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        return urls.reduce(Int64(0)) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    func clear() throws {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else {
            return
        }
        try FileManager.default.removeItem(at: directoryURL)
    }

    private func evictOldestFilesIfNeeded() {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var files = urls.compactMap { url -> (url: URL, size: Int64, modifiedAt: Date)? in
            guard
                let values = try? url.resourceValues(forKeys: [
                    .fileSizeKey,
                    .contentModificationDateKey,
                    .isRegularFileKey
                ]),
                values.isRegularFile == true,
                let size = values.fileSize
            else {
                return nil
            }
            return (url, Int64(size), values.contentModificationDate ?? .distantPast)
        }
        files.sort { $0.modifiedAt < $1.modifiedAt }

        var usage = files.reduce(Int64(0)) { $0 + $1.size }
        for file in files where usage > maximumUsageBytes {
            do {
                try FileManager.default.removeItem(at: file.url)
                usage -= file.size
            } catch {
                continue
            }
        }
    }
}
