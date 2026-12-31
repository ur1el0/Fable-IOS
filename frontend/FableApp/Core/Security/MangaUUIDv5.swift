import CryptoKit
import Foundation

public nonisolated enum MangaUUIDv5 {
    /// Matches backend `services.manga.MANGA_NAMESPACE`.
    public static let mangaNamespace = UUID(uuidString: "e819b12e-84cb-4d9b-a359-52e8964e528b")!

    /// Computes an RFC 4122 version-5 (SHA-1) deterministic UUID matching Python's `uuid.uuid5`.
    public static func uuid(namespace: UUID = mangaNamespace, name: String) -> UUID {
        var input = Data()
        withUnsafeBytes(of: namespace.uuid) { rawBuffer in
            input.append(contentsOf: rawBuffer)
        }
        input.append(Data(name.utf8))

        let digest = Array(Insecure.SHA1.hash(data: input))
        var bytes = Array(digest.prefix(16))
        // Set version to 5 (0101xxxx)
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        // Set variant to RFC 4122 (10xxxxxx)
        bytes[8] = (bytes[8] & 0x3F) | 0x80

        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    public static func storyID(mangaId: String) -> UUID {
        uuid(name: "mangadex:\(mangaId)")
    }

    public static func chapterID(chapterId: String) -> UUID {
        uuid(name: "mangadex_chapter:\(chapterId)")
    }
}
