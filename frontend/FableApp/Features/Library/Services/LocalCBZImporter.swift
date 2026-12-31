import CryptoKit
import Foundation
import zlib

public nonisolated enum LocalCBZError: Error, LocalizedError, Equatable {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case tooManyEntries(limit: Int)
    case archiveTooLarge(limitBytes: Int64)
    case unsafeEntryPath(String)
    case symlinkEntryRejected(String)
    case noValidImages
    case decompressionFailed
    case ioFailed

    public var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "The selected file is not a valid .cbz ZIP archive."
        case .unsupportedCompression(let method):
            return "Unsupported ZIP compression method (\(method)). Only stored and deflated entries are supported."
        case .tooManyEntries(let limit):
            return "This archive contains too many files (maximum \(limit))."
        case .archiveTooLarge(let limitBytes):
            let mb = limitBytes / (1024 * 1024)
            return "This archive exceeds the \(mb) MB uncompressed safety limit."
        case .unsafeEntryPath:
            return "Archive contains an unsafe file path and was rejected."
        case .symlinkEntryRejected:
            return "Archive contains a symbolic link entry and was rejected."
        case .noValidImages:
            return "No supported image pages (.jpg, .jpeg, .png, .webp) were found in this .cbz file."
        case .decompressionFailed:
            return "Failed to safely decompress an image entry from the archive."
        case .ioFailed:
            return "Could not save imported comic pages to local storage."
        }
    }
}

public nonisolated enum LocalCBZGuard {
    public static let maxEntryCount: Int = 500
    public static let maxTotalUncompressedBytes: Int64 = 250 * 1024 * 1024
    public static let allowedExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]

    /// Validates an archive member name against zip-slip, absolute paths, Windows drive letters,
    /// control characters, macOS resource forks, and non-image extensions.
    /// Returns a normalized safe relative path or `nil` for ignorable non-image metadata files.
    /// Throws `LocalCBZError.unsafeEntryPath` on path-traversal or absolute path attempts.
    public static func validateEntryPath(_ rawPath: String) throws -> String? {
        guard !rawPath.isEmpty, !rawPath.contains("\0") else {
            throw LocalCBZError.unsafeEntryPath(rawPath)
        }

        let unified = rawPath.replacingOccurrences(of: "\\", with: "/")
        if unified.hasPrefix("/") {
            throw LocalCBZError.unsafeEntryPath(rawPath)
        }
        // Reject Windows drive-letter prefixes such as "C:/..."
        if unified.count >= 2 {
            let second = unified[unified.index(after: unified.startIndex)]
            if second == ":" && unified.first?.isLetter == true {
                throw LocalCBZError.unsafeEntryPath(rawPath)
            }
        }

        let rawComponents = unified.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for component in rawComponents {
            if component == ".." {
                throw LocalCBZError.unsafeEntryPath(rawPath)
            }
        }

        // Ignore directory entries safely after checking traversal.
        if unified.hasSuffix("/") {
            return nil
        }

        let cleanComponents = rawComponents.filter { !$0.isEmpty && $0 != "." }
        guard let fileName = cleanComponents.last else {
            return nil
        }
        if cleanComponents.contains("__MACOSX") || fileName.hasPrefix(".") {
            return nil
        }

        let ext = (fileName as NSString).pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else {
            return nil
        }

        return cleanComponents.joined(separator: "/")
    }

    public static func isSymlink(externalFileAttributes: UInt32) -> Bool {
        let unixMode = (externalFileAttributes >> 16) & 0o170000
        return unixMode == 0o120000
    }

    public static func validateArchiveLimits(entryCount: Int, totalUncompressedBytes: Int64) throws {
        if entryCount > maxEntryCount {
            throw LocalCBZError.tooManyEntries(limit: maxEntryCount)
        }
        if totalUncompressedBytes > maxTotalUncompressedBytes || totalUncompressedBytes < 0 {
            throw LocalCBZError.archiveTooLarge(limitBytes: maxTotalUncompressedBytes)
        }
    }

    public static func naturalSort(_ paths: [String]) -> [String] {
        paths.sorted { lhs, rhs in
            let comparison = lhs.localizedStandardCompare(rhs)
            if comparison == .orderedSame {
                return lhs < rhs
            }
            return comparison == .orderedAscending
        }
    }

    public static func isLocalComicFileURL(_ url: URL, rootDirectory: URL? = nil) -> Bool {
        guard url.isFileURL else { return false }
        let root = (rootDirectory ?? LocalCBZImporter.comicsRootDirectory()).standardizedFileURL
        let candidate = url.standardizedFileURL
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        return candidate.path.hasPrefix(rootPath)
    }
}

public nonisolated enum LocalCBZImporter {
    private struct ZipEntry {
        let rawName: String
        let safeRelativePath: String
        let compressionMethod: UInt16
        let compressedSize: Int
        let uncompressedSize: Int64
        let localHeaderOffset: Int
    }

    private static let eocdSignature: UInt32 = 0x06054b50
    private static let centralHeaderSignature: UInt32 = 0x02014b50
    private static let localHeaderSignature: UInt32 = 0x04034b50

    public static func comicsRootDirectory() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return documents.appendingPathComponent("LocalComics", isDirectory: true)
    }

    public static func importCBZ(from sourceURL: URL, titleOverride: String? = nil) throws -> Story {
        let didStartAccessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let archiveData = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
        let rawTitle = (titleOverride?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? titleOverride!.trimmingCharacters(in: .whitespacesAndNewlines)
            : sourceURL.deletingPathExtension().lastPathComponent
        let cleanTitle = rawTitle.isEmpty ? "Imported Comic" : String(rawTitle.prefix(120))

        let hashHex = SHA256.hash(data: Data(cleanTitle.lowercased().utf8))
            .prefix(12)
            .map { String(format: "%02x", $0) }
            .joined()
        let storyID = deterministicLocalStoryUUID(for: "\(cleanTitle.lowercased()):\(archiveData.count):\(hashHex)")
        let targetDir = comicsRootDirectory().appendingPathComponent(storyID.uuidString, isDirectory: true)

        let extractedURLs = try extractImages(from: archiveData, to: targetDir)
        let chapterID = deterministicLocalStoryUUID(for: "chapter:\(storyID.uuidString):1")
        let pageURLStrings = extractedURLs.map(\.absoluteString)

        let chapter = Chapter(
            id: chapterID,
            storyId: storyID,
            chapterNumber: 1,
            title: "Chapter 1",
            content: "",
            wordCount: 0,
            createdAtUtc: Date(),
            pageUrls: pageURLStrings
        )

        return Story(
            id: storyID,
            title: cleanTitle,
            author: "Local Archive",
            genre: "Manga",
            excerpt: "Imported offline comic archive (\(extractedURLs.count) pages).",
            coverImageUrl: pageURLStrings.first,
            totalPages: extractedURLs.count,
            badgeText: "LOCAL CBZ",
            contentFormat: .manga,
            sourceProvider: .fableOriginal,
            providerId: "cbz:\(hashHex)",
            chapters: [chapter]
        )
    }

    public static func extractImages(from archiveData: Data, to destinationDirectory: URL) throws -> [URL] {
        let entries = try parseCentralDirectory(from: archiveData)
        guard !entries.isEmpty else {
            throw LocalCBZError.noValidImages
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: destinationDirectory.path) {
            try? fm.removeItem(at: destinationDirectory)
        }
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        var extractedByRelativePath: [(String, URL)] = []
        var totalWritten: Int64 = 0
        let rootStandardPath = destinationDirectory.standardizedFileURL.path
        let rootPrefix = rootStandardPath.hasSuffix("/") ? rootStandardPath : rootStandardPath + "/"

        do {
            for (index, entry) in entries.enumerated() {
                let remaining = LocalCBZGuard.maxTotalUncompressedBytes - totalWritten
                guard remaining >= 0 else {
                    throw LocalCBZError.archiveTooLarge(limitBytes: LocalCBZGuard.maxTotalUncompressedBytes)
                }

                let imageBytes = try extractEntryBytes(entry, from: archiveData, maxBytes: remaining)
                totalWritten += Int64(imageBytes.count)
                try LocalCBZGuard.validateArchiveLimits(entryCount: index + 1, totalUncompressedBytes: totalWritten)

                let ext = (entry.safeRelativePath as NSString).pathExtension.lowercased()
                let flatName = String(format: "page_%04d.%@", index + 1, ext)
                let outputURL = destinationDirectory.appendingPathComponent(flatName, isDirectory: false).standardizedFileURL
                guard outputURL.path.hasPrefix(rootPrefix) else {
                    throw LocalCBZError.unsafeEntryPath(entry.rawName)
                }
                try imageBytes.write(to: outputURL, options: .atomic)
                extractedByRelativePath.append((entry.safeRelativePath, outputURL))
            }
        } catch {
            try? fm.removeItem(at: destinationDirectory)
            throw error
        }

        let sortedPaths = LocalCBZGuard.naturalSort(extractedByRelativePath.map(\.0))
        let urlLookup = Dictionary(uniqueKeysWithValues: extractedByRelativePath)
        return sortedPaths.compactMap { urlLookup[$0] }
    }

    private static func parseCentralDirectory(from data: Data) throws -> [ZipEntry] {
        guard data.count >= 22 else { throw LocalCBZError.invalidArchive }
        let bytes = [UInt8](data)
        let maxCommentLen = 65_535
        let searchStart = max(0, bytes.count - 22 - maxCommentLen)
        var eocdOffset: Int?

        var cursor = bytes.count - 22
        while cursor >= searchStart {
            if readUInt32LE(bytes, at: cursor) == eocdSignature {
                eocdOffset = cursor
                break
            }
            cursor -= 1
        }
        guard let eocd = eocdOffset else { throw LocalCBZError.invalidArchive }

        let totalEntries = Int(readUInt16LE(bytes, at: eocd + 10))
        if totalEntries > LocalCBZGuard.maxEntryCount {
            throw LocalCBZError.tooManyEntries(limit: LocalCBZGuard.maxEntryCount)
        }
        let cdOffset = Int(readUInt32LE(bytes, at: eocd + 16))
        guard cdOffset >= 0, cdOffset <= bytes.count else { throw LocalCBZError.invalidArchive }

        var entries: [ZipEntry] = []
        var totalDeclaredBytes: Int64 = 0
        var offset = cdOffset

        for _ in 0..<totalEntries {
            guard offset + 46 <= bytes.count,
                  readUInt32LE(bytes, at: offset) == centralHeaderSignature else {
                throw LocalCBZError.invalidArchive
            }

            let method = readUInt16LE(bytes, at: offset + 10)
            let compressedSize = Int(readUInt32LE(bytes, at: offset + 20))
            let uncompressedSize = Int64(readUInt32LE(bytes, at: offset + 24))
            let nameLen = Int(readUInt16LE(bytes, at: offset + 28))
            let extraLen = Int(readUInt16LE(bytes, at: offset + 30))
            let commentLen = Int(readUInt16LE(bytes, at: offset + 32))
            let externalAttrs = readUInt32LE(bytes, at: offset + 38)
            let localOffset = Int(readUInt32LE(bytes, at: offset + 42))

            let nameStart = offset + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= bytes.count,
                  nameEnd + extraLen + commentLen <= bytes.count else {
                throw LocalCBZError.invalidArchive
            }

            let nameData = Data(bytes[nameStart..<nameEnd])
            guard let rawName = String(data: nameData, encoding: .utf8)
                    ?? String(data: nameData, encoding: .isoLatin1) else {
                throw LocalCBZError.invalidArchive
            }

            offset = nameEnd + extraLen + commentLen

            if LocalCBZGuard.isSymlink(externalFileAttributes: externalAttrs) {
                throw LocalCBZError.symlinkEntryRejected(rawName)
            }
            guard let safeRelativePath = try LocalCBZGuard.validateEntryPath(rawName) else {
                continue
            }

            totalDeclaredBytes += uncompressedSize
            try LocalCBZGuard.validateArchiveLimits(entryCount: entries.count + 1, totalUncompressedBytes: totalDeclaredBytes)

            guard method == 0 || method == 8 else {
                throw LocalCBZError.unsupportedCompression(method)
            }

            entries.append(ZipEntry(
                rawName: rawName,
                safeRelativePath: safeRelativePath,
                compressionMethod: method,
                compressedSize: compressedSize,
                uncompressedSize: uncompressedSize,
                localHeaderOffset: localOffset
            ))
        }

        // Sort entries naturally so extracted filenames follow natural page order.
        let sortedNames = LocalCBZGuard.naturalSort(entries.map(\.safeRelativePath))
        let byPath = Dictionary(entries.map { ($0.safeRelativePath, $0) }, uniquingKeysWith: { first, _ in first })
        return sortedNames.compactMap { byPath[$0] }
    }

    private static func extractEntryBytes(_ entry: ZipEntry, from data: Data, maxBytes: Int64) throws -> Data {
        let bytes = [UInt8](data)
        let localOffset = entry.localHeaderOffset
        guard localOffset >= 0,
              localOffset + 30 <= bytes.count,
              readUInt32LE(bytes, at: localOffset) == localHeaderSignature else {
            throw LocalCBZError.invalidArchive
        }

        let nameLen = Int(readUInt16LE(bytes, at: localOffset + 26))
        let extraLen = Int(readUInt16LE(bytes, at: localOffset + 28))
        let payloadStart = localOffset + 30 + nameLen + extraLen
        let payloadEnd = payloadStart + entry.compressedSize
        guard payloadStart >= 0, payloadEnd >= payloadStart, payloadEnd <= bytes.count else {
            throw LocalCBZError.invalidArchive
        }

        let compressedSlice = Data(bytes[payloadStart..<payloadEnd])
        if entry.compressionMethod == 0 {
            guard Int64(compressedSlice.count) <= maxBytes else {
                throw LocalCBZError.archiveTooLarge(limitBytes: LocalCBZGuard.maxTotalUncompressedBytes)
            }
            return compressedSlice
        }

        return try inflateRawDeflate(compressedSlice, maxBytes: maxBytes)
    }

    private static func inflateRawDeflate(_ compressed: Data, maxBytes: Int64) throws -> Data {
        var stream = z_stream()
        let initStatus = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else {
            throw LocalCBZError.decompressionFailed
        }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunkSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let success: Bool = compressed.withUnsafeBytes { rawInput in
            guard let inputPtr = rawInput.bindMemory(to: Bytef.self).baseAddress else {
                return false
            }
            stream.next_in = UnsafeMutablePointer(mutating: inputPtr)
            stream.avail_in = uInt(compressed.count)

            while true {
                let status: Int32 = buffer.withUnsafeMutableBytes { rawOutput in
                    guard let outPtr = rawOutput.bindMemory(to: Bytef.self).baseAddress else {
                        return Z_MEM_ERROR
                    }
                    stream.next_out = outPtr
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }

                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    if Int64(output.count) + Int64(produced) > maxBytes {
                        return false
                    }
                    output.append(contentsOf: buffer[0..<produced])
                }

                if status == Z_STREAM_END {
                    return true
                }
                if status != Z_OK {
                    return false
                }
            }
        }

        guard success else {
            if Int64(output.count) >= maxBytes {
                throw LocalCBZError.archiveTooLarge(limitBytes: LocalCBZGuard.maxTotalUncompressedBytes)
            }
            throw LocalCBZError.decompressionFailed
        }
        return output
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func deterministicLocalStoryUUID(for key: String) -> UUID {
        let namespace = UUID(uuidString: "e819b12e-84cb-4d9b-a359-52e8964e528b")!
        return MangaUUIDv5.uuid(namespace: namespace, name: "local_cbz:\(key)")
    }
}
