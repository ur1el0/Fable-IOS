import Foundation

public struct CreateStoryRequest: Codable {
    public static let maximumTitleLength = 120
    public static let maximumGenreLength = 50
    public static let maximumChapterLength = 120
    public static let maximumSynopsisLength = 2_000
    public static let maximumContentLength = 50_000

    public let title: String
    public let genre: String
    public let chapter: String?
    public let synopsis: String
    public let content: String
    public let readTimeMinutes: Int
    public let contentFormat: String?

    public init(
        title: String,
        genre: String,
        chapter: String? = nil,
        synopsis: String,
        content: String,
        readTimeMinutes: Int,
        contentFormat: String? = "PROSE"
    ) {
        self.title = title
        self.genre = genre
        self.chapter = chapter
        self.synopsis = synopsis
        self.content = content
        self.readTimeMinutes = readTimeMinutes
        self.contentFormat = contentFormat
    }

    public static func estimatedReadTimeMinutes(for content: String) -> Int {
        let wordCount = content.split { $0.isWhitespace || $0.isNewline }.count
        return max(1, wordCount / 150)
    }

    public static func validateDraftFields(
        title: String,
        genre: String,
        chapter: String,
        synopsis: String,
        content: String,
        requireContent: Bool
    ) -> String? {
        guard !title.isEmpty, title.unicodeScalars.count <= maximumTitleLength else {
            return "Enter a title with 1 to 120 characters."
        }
        guard !genre.isEmpty else {
            return "Choose or enter a genre."
        }
        guard genre.unicodeScalars.count <= maximumGenreLength else {
            return "Keep the genre to 50 characters or fewer."
        }
        guard chapter.unicodeScalars.count <= maximumChapterLength else {
            return "Keep the chapter title to 120 characters or fewer."
        }
        guard !synopsis.isEmpty else {
            return "Add a synopsis before publishing."
        }
        guard synopsis.unicodeScalars.count <= maximumSynopsisLength else {
            return "Keep the synopsis to 2,000 characters or fewer."
        }
        if requireContent && content.isEmpty {
            return "Add manuscript text before publishing."
        }
        guard content.unicodeScalars.count <= maximumContentLength else {
            return "Keep the manuscript to 50,000 characters or fewer."
        }
        return nil
    }
}

public struct UpdateStoryRequest: Codable {
    public let title: String?
    public let genre: String?
    public let chapter: String?
    public let synopsis: String?
    public let content: String?
    public let readTimeMinutes: Int?

    public init(
        title: String? = nil,
        genre: String? = nil,
        chapter: String? = nil,
        synopsis: String? = nil,
        content: String? = nil,
        readTimeMinutes: Int? = nil
    ) {
        self.title = title
        self.genre = genre
        self.chapter = chapter
        self.synopsis = synopsis
        self.content = content
        self.readTimeMinutes = readTimeMinutes
    }
}

public struct ShelfSyncItem: Codable, Equatable {
    public let storyId: UUID
    public let readingProgress: Double
    public let isBookmarked: Bool
    public let isCompleted: Bool
    public let updatedAtUtc: Date

    enum CodingKeys: String, CodingKey {
        case storyId, readingProgress, isBookmarked, isCompleted, updatedAtUtc
        case story_id, reading_progress, is_bookmarked, is_completed, updated_at_utc
    }

    public init(storyId: UUID, readingProgress: Double, isBookmarked: Bool, isCompleted: Bool, updatedAtUtc: Date = Date()) {
        self.storyId = storyId
        self.readingProgress = readingProgress
        self.isBookmarked = isBookmarked
        self.isCompleted = isCompleted
        self.updatedAtUtc = updatedAtUtc
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.storyId = try (container.decodeIfPresent(UUID.self, forKey: .storyId)
            ?? container.decode(UUID.self, forKey: .story_id))
        self.readingProgress = try (container.decodeIfPresent(Double.self, forKey: .readingProgress)
            ?? container.decode(Double.self, forKey: .reading_progress))
        self.isBookmarked = try (container.decodeIfPresent(Bool.self, forKey: .isBookmarked)
            ?? container.decode(Bool.self, forKey: .is_bookmarked))
        self.isCompleted = try (container.decodeIfPresent(Bool.self, forKey: .isCompleted)
            ?? container.decode(Bool.self, forKey: .is_completed))
        self.updatedAtUtc = try (container.decodeIfPresent(Date.self, forKey: .updatedAtUtc)
            ?? container.decode(Date.self, forKey: .updated_at_utc))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(storyId, forKey: .storyId)
        try container.encode(readingProgress, forKey: .readingProgress)
        try container.encode(isBookmarked, forKey: .isBookmarked)
        try container.encode(isCompleted, forKey: .isCompleted)
        try container.encode(updatedAtUtc, forKey: .updatedAtUtc)
    }
}

public struct ShelfSyncPayload: Codable {
    public let deviceId: UUID
    public let items: [ShelfSyncItem]

    enum CodingKeys: String, CodingKey {
        case deviceId, items
        case device_id
    }

    public init(deviceId: UUID, items: [ShelfSyncItem]) {
        self.deviceId = deviceId
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.deviceId = try (container.decodeIfPresent(UUID.self, forKey: .deviceId)
            ?? container.decode(UUID.self, forKey: .device_id))
        self.items = try container.decode([ShelfSyncItem].self, forKey: .items)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(deviceId, forKey: .deviceId)
        try container.encode(items, forKey: .items)
    }
}

public struct ShelfSyncResponse: Codable {
    public let status: String
    public let reconciledItems: [ShelfSyncItem]
    public let serverTimeUtc: Date

    enum CodingKeys: String, CodingKey {
        case status
        case reconciledItems, serverTimeUtc
        case reconciled_items, server_time_utc
    }

    public init(status: String = "ok", reconciledItems: [ShelfSyncItem], serverTimeUtc: Date) {
        self.status = status
        self.reconciledItems = reconciledItems
        self.serverTimeUtc = serverTimeUtc
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(String.self, forKey: .status) ?? "ok"
        self.reconciledItems = try (container.decodeIfPresent([ShelfSyncItem].self, forKey: .reconciledItems)
            ?? container.decode([ShelfSyncItem].self, forKey: .reconciled_items))
        self.serverTimeUtc = try (container.decodeIfPresent(Date.self, forKey: .serverTimeUtc)
            ?? container.decode(Date.self, forKey: .server_time_utc))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encode(reconciledItems, forKey: .reconciledItems)
        try container.encode(serverTimeUtc, forKey: .serverTimeUtc)
    }
}

public struct APIRequestError: Error, LocalizedError {
    public let message: String

    public var errorDescription: String? { message }
}

public struct AuthUserDTO: Codable {
    public let id: UUID
    public let email: String
    public let name: String
    public let handle: String
    public let bio: String
    public let avatarImageName: String?
    public let avatarImageUrl: String?
    public let createdAtUtc: Date
}

public struct ReadingSessionRequest: Codable, Sendable {
    public let id: UUID
    public let storyId: UUID
    public let secondsRead: Int
    public let readAtUtc: Date
    public let isCompleted: Bool

    public init(id: UUID = UUID(), storyId: UUID, secondsRead: Int, readAtUtc: Date = Date(), isCompleted: Bool) {
        self.id = id
        self.storyId = storyId
        self.secondsRead = secondsRead
        self.readAtUtc = readAtUtc
        self.isCompleted = isCompleted
    }
}

public struct ReadingStatsDTO: Codable, Sendable {
    public let storiesReadCount: Int
    public let totalMinutesRead: Int
    public let streakDays: Int
}

public struct ProfileUpdateRequest: Codable {
    public let name: String
    public let handle: String
    public let bio: String

    public init(name: String, handle: String, bio: String) {
        self.name = name
        self.handle = handle
        self.bio = bio
    }
}

public struct AuthTokenResponse: Codable {
    public let accessToken: String
    public let tokenType: String
    public let user: AuthUserDTO
}

public protocol StoryAPIServiceProtocol: Sendable {
    func fetchStories(genre: String?, search: String?, since: Date?) async throws -> [Story]
    func createStory(_ request: CreateStoryRequest, token: String) async throws -> Story
    func updateStory(id: UUID, _ request: UpdateStoryRequest, token: String) async throws -> Story
    func deleteStory(id: UUID, token: String) async throws
    func fetchMyStories(token: String) async throws -> [Story]
    func syncShelf(deviceId: UUID, token: String, items: [ShelfSyncItem]) async throws -> [ShelfSyncItem]
    func fetchShelf(deviceId: UUID, token: String) async throws -> [ShelfSyncItem]
    func fetchGutenbergStories(topic: String?, search: String?) async throws -> [Story]
    func fetchGutenbergStories(topic: String?, search: String?, sort: String?) async throws -> [Story]
    func fetchGutenbergStory(providerId: String) async throws -> Story
    func fetchStandardEbooksStories(topic: String?, search: String?) async throws -> [Story]
    func fetchMangaStories(search: String?) async throws -> [Story]
    func fetchChapters(for storyId: UUID, sourceProvider: String, providerId: String?) async throws -> [Chapter]
    func fetchGenres() async throws -> [GenreCategory]
    func fetchTopAuthors() async throws -> [Writer]
    func fetchUpdateFeed() async throws -> UpdateFeed
    func register(email: String, password: String, name: String, handle: String) async throws -> AuthTokenResponse
    func login(email: String, password: String) async throws -> AuthTokenResponse
    func requestPasswordReset(email: String) async throws
    func confirmPasswordReset(token: String, newPassword: String) async throws
    func fetchCurrentUser(token: String) async throws -> AuthUserDTO
    func updateProfile(_ request: ProfileUpdateRequest, token: String) async throws -> AuthUserDTO
    func deleteAccount(token: String) async throws
    func recordReadingSession(_ request: ReadingSessionRequest, token: String) async throws
    func fetchReadingStats(token: String) async throws -> ReadingStatsDTO
    func logout(token: String) async throws
}

public extension StoryAPIServiceProtocol {
    func fetchChapters(for storyId: UUID) async throws -> [Chapter] {
        try await fetchChapters(for: storyId, sourceProvider: "", providerId: nil)
    }

    func fetchStories(genre: String? = nil, search: String? = nil) async throws -> [Story] {
        try await fetchStories(genre: genre, search: search, since: nil)
    }

    func fetchGutenbergStories(topic: String? = nil, search: String? = nil) async throws -> [Story] {
        try await fetchGutenbergStories(topic: topic, search: search)
    }

    func fetchGutenbergStories(topic: String?, search: String?, sort: String?) async throws -> [Story] {
        try await fetchGutenbergStories(topic: topic, search: search)
    }

    func fetchStandardEbooksStories(topic: String? = nil, search: String? = nil) async throws -> [Story] {
        try await fetchStandardEbooksStories(topic: topic, search: search)
    }

    func fetchMangaStories(search: String? = nil) async throws -> [Story] {
        try await fetchMangaStories(search: search)
    }
}

public final class StoryAPIService: StoryAPIServiceProtocol {
    public nonisolated static let customBaseURLDefaultsKey = "fable_custom_api_base_url"
    public nonisolated static let cloudRenderBaseURLString = "https://fable-api-cbo8.onrender.com/api/v1"
    public nonisolated(unsafe) static var lastDevelopmentRecoveryToken: String?

    private let explicitBaseURL: URL?
    private let session: URLSession

    public nonisolated var baseURL: URL {
        Self.resolvedBaseURL(explicitBaseURL: explicitBaseURL)
    }

    nonisolated public init(baseURL: URL? = nil) {
        self.explicitBaseURL = baseURL
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20.0
        self.session = URLSession(configuration: config)
    }

    public nonisolated static func allowsCustomBaseURL(
        _ url: URL,
        requirePublicHTTPS: Bool
    ) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = url.host,
              !host.isEmpty,
              url.user == nil,
              url.password == nil,
              url.query == nil,
              url.fragment == nil else {
            return false
        }
        if requirePublicHTTPS {
            return PublicHTTPSURLPolicy.allows(url)
        }
        return true
    }

    private nonisolated static var enforcesPublicHTTPSBaseURL: Bool {
        #if !DEBUG
        return true
        #else
        return false
        #endif
    }

    public nonisolated static func resolvedBaseURL(
        explicitBaseURL: URL? = nil,
        defaults: UserDefaults = .standard
    ) -> URL {
        if let explicitBaseURL {
            return explicitBaseURL
        }
        if let custom = defaults.string(forKey: customBaseURLDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            if custom.contains(".app.lhr.life") || custom.contains("fd6e:") {
                defaults.removeObject(forKey: customBaseURLDefaultsKey)
            } else if let customURL = URL(string: normalizeBaseURLString(custom)),
                      allowsCustomBaseURL(customURL, requirePublicHTTPS: enforcesPublicHTTPSBaseURL) {
                return customURL
            } else if enforcesPublicHTTPSBaseURL {
                defaults.removeObject(forKey: customBaseURLDefaultsKey)
            }
        }
        let infoBaseURL = Bundle.main.object(forInfoDictionaryKey: "FABLE_API_BASE_URL") as? String
        let configuredBaseURL = ProcessInfo.processInfo.environment["FABLE_API_BASE_URL"] ?? infoBaseURL
        if let configuredURL = configuredBaseURL.flatMap({ URL(string: $0) }),
           allowsCustomBaseURL(configuredURL, requirePublicHTTPS: enforcesPublicHTTPSBaseURL) {
            return configuredURL
        }
        #if !DEBUG
        return URL(string: cloudRenderBaseURLString)!
        #else
        return URL(string: "http://127.0.0.1:8001/api/v1")!
        #endif
    }

    public nonisolated static func normalizeBaseURLString(_ rawValue: String) -> String {
        var trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
            return trimmed
        }
        if url.path.isEmpty || url.path == "/" {
            return trimmed + "/api/v1"
        }
        return trimmed
    }

    @discardableResult
    public nonisolated static func setCustomBaseURL(
        _ rawValue: String?,
        defaults: UserDefaults = .standard
    ) -> URL {
        guard let rawValue else {
            defaults.removeObject(forKey: customBaseURLDefaultsKey)
            return resolvedBaseURL(defaults: defaults)
        }
        let normalized = normalizeBaseURLString(rawValue)
        if normalized.isEmpty {
            defaults.removeObject(forKey: customBaseURLDefaultsKey)
        } else if let url = URL(string: normalized),
                  allowsCustomBaseURL(url, requirePublicHTTPS: enforcesPublicHTTPSBaseURL) {
            defaults.set(normalized, forKey: customBaseURLDefaultsKey)
        }
        return resolvedBaseURL(defaults: defaults)
    }

    static func providerRequest(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20.0
        return request
    }

    nonisolated static let iso8601DateDecodingStrategy: JSONDecoder.DateDecodingStrategy = .custom { decoder in
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let date = standard.date(from: string) {
            return date
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Expected ISO8601 date string, got \(string)"
        )
    }

    private func validateResponse(_ response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let detail = payload?["detail"] as? String
            throw APIRequestError(message: detail ?? "The server could not complete the request.")
        }
    }

    public func fetchStories(genre: String? = nil, search: String? = nil, since: Date? = nil) async throws -> [Story] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        let pageSize = 50
        var offset = 0
        var stories: [Story] = []
        var storyIDs = Set<UUID>()

        while true {
            guard var components = URLComponents(
                url: baseURL.appendingPathComponent("stories"),
                resolvingAgainstBaseURL: true
            ) else {
                throw URLError(.badURL)
            }
            var queryItems = [
                URLQueryItem(name: "limit", value: String(pageSize)),
                URLQueryItem(name: "offset", value: String(offset))
            ]
            if let genre, genre != "All" { queryItems.append(URLQueryItem(name: "genre", value: genre)) }
            if let search, !search.isEmpty { queryItems.append(URLQueryItem(name: "search", value: search)) }
            if let since {
                let formatter = ISO8601DateFormatter()
                queryItems.append(URLQueryItem(name: "since", value: formatter.string(from: since)))
            }
            components.queryItems = queryItems

            guard let targetURL = components.url else { throw URLError(.badURL) }
            let (data, response) = try await session.data(for: Self.providerRequest(for: targetURL))
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let page: [Story]
            if let directPage = try? decoder.decode([Story].self, from: data) {
                page = directPage
            } else {
                struct PagedStoryWrapper: Decodable {
                    let items: [Story]
                }
                page = try decoder.decode(PagedStoryWrapper.self, from: data).items
            }

            let newStories = page.filter { storyIDs.insert($0.id).inserted }
            stories.append(contentsOf: newStories)
            if page.count < pageSize || newStories.isEmpty {
                return stories
            }
            offset += page.count
        }
    }

    public func createStory(_ request: CreateStoryRequest, token: String) async throws -> Story {
        let url = baseURL.appendingPathComponent("stories")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        urlRequest.httpBody = try encoder.encode(request)

        let (data, response) = try await session.data(for: urlRequest)
        try validateResponse(response, data: data)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(Story.self, from: data)
    }

    public func updateStory(id: UUID, _ request: UpdateStoryRequest, token: String) async throws -> Story {
        let url = baseURL.appendingPathComponent("stories").appendingPathComponent(id.uuidString)
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "PATCH"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        urlRequest.httpBody = try encoder.encode(request)

        let (data, response) = try await session.data(for: urlRequest)
        try validateResponse(response, data: data)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(Story.self, from: data)
    }

    public func deleteStory(id: UUID, token: String) async throws {
        let url = baseURL.appendingPathComponent("stories").appendingPathComponent(id.uuidString)
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "DELETE"
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: urlRequest)
        try validateResponse(response, data: data)
    }

    public func fetchMyStories(token: String) async throws -> [Story] {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("me").appendingPathComponent("stories")
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, data: data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode([Story].self, from: data)
    }

    public func syncShelf(deviceId: UUID, token: String, items: [ShelfSyncItem]) async throws -> [ShelfSyncItem] {
        let url = baseURL.appendingPathComponent("shelf").appendingPathComponent("sync")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let payload = ShelfSyncPayload(deviceId: deviceId, items: items)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        urlRequest.httpBody = try encoder.encode(payload)

        let (data, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        let result = try decoder.decode(ShelfSyncResponse.self, from: data)
        return result.reconciledItems
    }

    private func fetchPublicCatalogStories(endpointComponent: String, topic: String? = nil, search: String? = nil, sort: String? = nil) async throws -> [Story] {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent("public").appendingPathComponent(endpointComponent),
            resolvingAgainstBaseURL: true
        ) else {
            throw URLError(.badURL)
        }
        var queryItems: [URLQueryItem] = []
        if let topic, topic != "All" { queryItems.append(URLQueryItem(name: "topic", value: topic)) }
        if let search, !search.isEmpty { queryItems.append(URLQueryItem(name: "search", value: search)) }
        if let sort, !sort.isEmpty { queryItems.append(URLQueryItem(name: "sort", value: sort)) }
        if !queryItems.isEmpty { components.queryItems = queryItems }

        guard let targetURL = components.url else { throw URLError(.badURL) }
        let (data, response) = try await session.data(for: Self.providerRequest(for: targetURL))
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode([Story].self, from: data)
    }

    public func fetchGutenbergStories(topic: String? = nil, search: String? = nil) async throws -> [Story] {
        try await fetchGutenbergStories(topic: topic, search: search, sort: nil)
    }

    public func fetchGutenbergStories(topic: String? = nil, search: String? = nil, sort: String?) async throws -> [Story] {
        try await fetchPublicCatalogStories(endpointComponent: "gutenberg", topic: topic, search: search, sort: sort)
    }

    public func fetchStandardEbooksStories(topic: String? = nil, search: String? = nil) async throws -> [Story] {
        try await fetchPublicCatalogStories(endpointComponent: "standard-ebooks", topic: topic, search: search)
    }

    public func fetchGutenbergStory(providerId: String) async throws -> Story {
        guard let gutenbergId = Int(providerId), gutenbergId > 0 else { throw URLError(.badURL) }
        let url = baseURL
            .appendingPathComponent("public")
            .appendingPathComponent("gutenberg")
            .appendingPathComponent(String(gutenbergId))
        let (data, response) = try await session.data(for: Self.providerRequest(for: url))
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(Story.self, from: data)
    }

    public func fetchChapters(for storyId: UUID, sourceProvider: String = "", providerId: String? = nil) async throws -> [Chapter] {
        if sourceProvider == "GUTENBERG", let providerId {
            guard let gutenbergId = Int(providerId), gutenbergId > 0 else {
                throw URLError(.badURL)
            }
            let url = baseURL
                .appendingPathComponent("public")
                .appendingPathComponent("gutenberg")
                .appendingPathComponent(String(gutenbergId))
                .appendingPathComponent("chapters")
            let (data, response) = try await session.data(for: Self.providerRequest(for: url))
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
            return try decoder.decode([Chapter].self, from: data)
        } else if sourceProvider == "GUTENBERG" {
            throw URLError(.badURL)
        } else if sourceProvider == "STANDARD_EBOOKS", let providerId, !providerId.isEmpty {
            guard var components = URLComponents(
                url: baseURL
                    .appendingPathComponent("public")
                    .appendingPathComponent("standard-ebooks")
                    .appendingPathComponent("chapters"),
                resolvingAgainstBaseURL: true
            ) else {
                throw URLError(.badURL)
            }
            components.queryItems = [URLQueryItem(name: "book_id", value: providerId)]
            guard let url = components.url else { throw URLError(.badURL) }
            let (data, response) = try await session.data(for: Self.providerRequest(for: url))
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
            return try decoder.decode([Chapter].self, from: data)
        } else if sourceProvider == "STANDARD_EBOOKS" {
            throw URLError(.badURL)
        } else if sourceProvider == "MANGADEX", let providerId, !providerId.isEmpty {
            return try await fetchMangaChapters(mangaId: providerId, storyId: storyId)
        } else {
            let url = baseURL
                .appendingPathComponent("stories")
                .appendingPathComponent(storyId.uuidString)
                .appendingPathComponent("chapters")
            if let (data, response) = try? await session.data(from: url),
               let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
                if let chapters = try? decoder.decode([Chapter].self, from: data), !chapters.isEmpty {
                    return chapters
                }
            }
            if let providerId, !providerId.isEmpty {
                return try await fetchMangaChapters(mangaId: providerId, storyId: storyId)
            }
            throw URLError(.badServerResponse)
        }
    }

    public func fetchMangaStories(search: String? = nil) async throws -> [Story] {
        // 1. Primary path: query Fable backend proxy cache to protect against rate limits
        var backendComponents = URLComponents(url: baseURL.appendingPathComponent("public").appendingPathComponent("manga"), resolvingAgainstBaseURL: true)
        if let search, !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            backendComponents?.queryItems = [
                URLQueryItem(name: "search", value: search.trimmingCharacters(in: .whitespacesAndNewlines))
            ]
        }
        if let targetURL = backendComponents?.url {
            let req = Self.providerRequest(for: targetURL)
            if let (data, response) = try? await session.data(for: req),
               let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
                if let stories = try? decoder.decode([Story].self, from: data), !stories.isEmpty {
                    return stories
                }
            }
        }

        // 2. Direct upstream fallback if backend proxy is offline or unreachable
        guard var components = URLComponents(string: "https://api.mangadex.org/manga") else {
            throw URLError(.badURL)
        }
        var queryItems = [
            URLQueryItem(name: "limit", value: "20"),
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "includes[]", value: "author"),
            URLQueryItem(name: "contentRating[]", value: "safe"),
            URLQueryItem(name: "contentRating[]", value: "suggestive")
        ]
        if let search, !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "title", value: search.trimmingCharacters(in: .whitespacesAndNewlines)))
        } else {
            queryItems.append(URLQueryItem(name: "order[followedCount]", value: "desc"))
        }
        components.queryItems = queryItems
        guard let targetURL = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: targetURL)
        request.setValue("Fable/1.0 (iOS client; https://github.com/ur1el0/Fable-IOS)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15.0

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataArray = root["data"] as? [[String: Any]] else {
            return []
        }

        return dataArray.compactMap { item -> Story? in
            guard let mangaId = item["id"] as? String,
                  Self.isValidMangaIdentifier(mangaId),
                  let attrs = item["attributes"] as? [String: Any] else {
                return nil
            }
            let titleDict = attrs["title"] as? [String: String] ?? [:]
            let title = titleDict["en"] ?? titleDict.values.first ?? "Untitled Manga"
            guard !title.isEmpty else { return nil }

            let descDict = attrs["description"] as? [String: String] ?? [:]
            let synopsis = descDict["en"] ?? ""
            let originalLanguage = (attrs["originalLanguage"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            var coverFileName: String?
            var authorName = "Manga Artist"
            if let relationships = item["relationships"] as? [[String: Any]] {
                for rel in relationships {
                    let type = rel["type"] as? String
                    if type == "cover_art", let relAttrs = rel["attributes"] as? [String: Any] {
                        coverFileName = relAttrs["fileName"] as? String
                    }
                    if type == "author", let relAttrs = rel["attributes"] as? [String: Any] {
                        if let name = relAttrs["name"] as? String, !name.isEmpty {
                            authorName = name
                        }
                    }
                }
            }

            let coverUrl: String? = coverFileName.flatMap { rawName in
                guard let safeMangaId = Self.percentEncodePathSegment(mangaId),
                      let safeFileName = Self.percentEncodePathSegment(rawName),
                      let url = URL(string: "https://uploads.mangadex.org/covers/\(safeMangaId)/\(safeFileName).256.jpg"),
                      PublicHTTPSURLPolicy.allows(url) else {
                    return nil
                }
                return url.absoluteString
            }

            let badge: String
            if let originalLanguage {
                if originalLanguage == "ko" || originalLanguage == "ko-ro" {
                    badge = "MANHWA"
                } else if originalLanguage == "zh" || originalLanguage == "zh-hk" || originalLanguage == "zh-ro" {
                    badge = "WEBTOON"
                } else {
                    badge = "MANGA"
                }
            } else {
                badge = "MANGA"
            }

            let deterministicId = MangaUUIDv5.storyID(mangaId: mangaId)
            return Story(
                id: deterministicId,
                title: String(title.prefix(120)),
                author: String(authorName.prefix(80)),
                genre: "Manga",
                excerpt: synopsis,
                coverImageUrl: coverUrl,
                badgeText: badge,
                contentFormat: .manga,
                sourceProvider: .mangadex,
                providerId: mangaId,
                originalLanguage: originalLanguage
            )
        }
    }

    static func isValidMangaIdentifier(_ value: String) -> Bool {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 64 else { return false }
        let scalars = cleaned.unicodeScalars
        guard let first = scalars.first,
              (first.value >= 48 && first.value <= 57)
                || (first.value >= 65 && first.value <= 90)
                || (first.value >= 97 && first.value <= 122) else {
            return false
        }
        return scalars.allSatisfy { scalar in
            let v = scalar.value
            return (v >= 48 && v <= 57)
                || (v >= 65 && v <= 90)
                || (v >= 97 && v <= 122)
                || v == 45 || v == 95
        }
    }

    static func percentEncodePathSegment(_ value: String) -> String? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed)
    }

    static func validatedMangaDexBaseURL(_ rawBase: String?) -> String? {
        guard let rawBase else { return nil }
        let trimmed = rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              PublicHTTPSURLPolicy.allows(url),
              url.query == nil,
              url.fragment == nil else {
            return nil
        }
        return trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
    }

    public func refreshMangaChapterPanelURLs(chapterId: String) async -> (dataSaver: [String], fullRes: [String])? {
        guard Self.isValidMangaIdentifier(chapterId),
              let safeChapterId = Self.percentEncodePathSegment(chapterId),
              let atHomeURL = URL(string: "https://api.mangadex.org/at-home/server/\(safeChapterId)"),
              PublicHTTPSURLPolicy.allows(atHomeURL) else {
            return nil
        }
        var request = URLRequest(url: atHomeURL)
        request.setValue("Fable/1.0 (iOS client; https://github.com/ur1el0/Fable-IOS)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10.0
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = Self.validatedMangaDexBaseURL(root["baseUrl"] as? String),
              let chObj = root["chapter"] as? [String: Any],
              let hash = chObj["hash"] as? String,
              let safeHash = Self.percentEncodePathSegment(hash) else {
            return nil
        }
        let saverFiles = chObj["dataSaver"] as? [String] ?? []
        let fullFiles = chObj["data"] as? [String] ?? []
        let dataSaver = saverFiles.compactMap { file -> String? in
            guard let safeFile = Self.percentEncodePathSegment(file) else { return nil }
            return "\(base)/data-saver/\(safeHash)/\(safeFile)"
        }
        let fullRes = fullFiles.compactMap { file -> String? in
            guard let safeFile = Self.percentEncodePathSegment(file) else { return nil }
            return "\(base)/data/\(safeHash)/\(safeFile)"
        }
        return (dataSaver, fullRes)
    }

    private func fetchMangaChapters(mangaId: String, storyId: UUID) async throws -> [Chapter] {
        guard Self.isValidMangaIdentifier(mangaId),
              let safeMangaId = Self.percentEncodePathSegment(mangaId) else {
            throw URLError(.badURL)
        }
        // 1. Primary path: query Fable backend proxy cache
        let backendUrl = baseURL
            .appendingPathComponent("public")
            .appendingPathComponent("manga")
            .appendingPathComponent(safeMangaId)
            .appendingPathComponent("chapters")
        let backendReq = Self.providerRequest(for: backendUrl)
        if let (data, response) = try? await session.data(for: backendReq),
           let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
            if let chapters = try? decoder.decode([Chapter].self, from: data), !chapters.isEmpty {
                return chapters
            }
        }

        // 2. Direct upstream fallback if backend proxy is offline or unreachable
        guard var components = URLComponents(string: "https://api.mangadex.org/manga/\(safeMangaId)/feed") else {
            throw URLError(.badURL)
        }
        components.queryItems = [
            URLQueryItem(name: "translatedLanguage[]", value: "en"),
            URLQueryItem(name: "order[chapter]", value: "asc"),
            URLQueryItem(name: "includeExternalUrl", value: "0"),
            URLQueryItem(name: "limit", value: "50")
        ]
        guard let url = components.url, PublicHTTPSURLPolicy.allows(url) else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.setValue("Fable/1.0 (iOS client; https://github.com/ur1el0/Fable-IOS)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15.0

        var chaptersData: [[String: Any]] = []
        if let (data, response) = try? await session.data(for: request),
           let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode),
           let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let items = root["data"] as? [[String: Any]] {
            chaptersData = items
        }

        // Fallback: If no direct chapters exist, allow external publisher links
        if chaptersData.isEmpty,
           var fallbackComponents = URLComponents(string: "https://api.mangadex.org/manga/\(safeMangaId)/feed") {
            fallbackComponents.queryItems = [
                URLQueryItem(name: "translatedLanguage[]", value: "en"),
                URLQueryItem(name: "order[chapter]", value: "asc"),
                URLQueryItem(name: "limit", value: "20")
            ]
            if let fallbackURL = fallbackComponents.url, PublicHTTPSURLPolicy.allows(fallbackURL) {
                var fallbackReq = URLRequest(url: fallbackURL)
                fallbackReq.setValue("Fable/1.0 (iOS client; https://github.com/ur1el0/Fable-IOS)", forHTTPHeaderField: "User-Agent")
                fallbackReq.timeoutInterval = 15.0
                if let (fbData, fbResp) = try? await session.data(for: fallbackReq),
                   let fbHttp = fbResp as? HTTPURLResponse, (200...299).contains(fbHttp.statusCode),
                   let fbRoot = (try? JSONSerialization.jsonObject(with: fbData)) as? [String: Any],
                   let fbItems = fbRoot["data"] as? [[String: Any]] {
                    chaptersData = fbItems
                }
            }
        }

        // Deduplicate by chapter number, selecting release with highest page count
        var candidatesByNumber: [Int: [String: Any]] = [:]
        for (index, ch) in chaptersData.enumerated() {
            guard let attrs = ch["attributes"] as? [String: Any] else { continue }
            let chNumStr = attrs["chapter"] as? String ?? "\(index + 1)"
            let chNum = Int(Double(chNumStr) ?? Double(index + 1))
            let pages = attrs["pages"] as? Int ?? 0

            if let existing = candidatesByNumber[chNum],
               let existingAttrs = existing["attributes"] as? [String: Any] {
                let existingPages = existingAttrs["pages"] as? Int ?? 0
                if pages > existingPages {
                    candidatesByNumber[chNum] = ch
                }
            } else {
                candidatesByNumber[chNum] = ch
            }
        }

        let sortedKeys = candidatesByNumber.keys.sorted()
        var chapters: [Chapter] = []

        for chNum in sortedKeys.prefix(20) {
            guard let ch = candidatesByNumber[chNum],
                  let chId = ch["id"] as? String,
                  Self.isValidMangaIdentifier(chId),
                  let attrs = ch["attributes"] as? [String: Any] else {
                continue
            }
            let chTitle = attrs["title"] as? String ?? ""
            let chNumStr = attrs["chapter"] as? String ?? "\(chNum)"
            let displayTitle = chTitle.isEmpty ? "Chapter \(chNumStr)" : "Ch. \(chNumStr) - \(chTitle)"
            let rawExternalUrl = (attrs["externalUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeExternalUrl: String? = rawExternalUrl.flatMap { value in
                guard let url = URL(string: value), PublicHTTPSURLPolicy.allows(url) else { return nil }
                return url.absoluteString
            }

            var dataSaverUrls: [String] = []
            var fullResUrls: [String] = []
            // Only request @at-home CDN panels if this is not an external publisher redirect
            if safeExternalUrl == nil,
               let refreshed = await refreshMangaChapterPanelURLs(chapterId: chId) {
                dataSaverUrls = refreshed.dataSaver
                fullResUrls = refreshed.fullRes
            }

            let resolvedPages = !dataSaverUrls.isEmpty ? dataSaverUrls : fullResUrls
            let chapterUUID = MangaUUIDv5.chapterID(chapterId: chId)
            chapters.append(
                Chapter(
                    id: chapterUUID,
                    storyId: storyId,
                    chapterNumber: chNum,
                    title: displayTitle,
                    content: safeExternalUrl ?? "",
                    wordCount: 0,
                    createdAtUtc: Date(),
                    pageUrls: resolvedPages,
                    dataSaverUrls: dataSaverUrls,
                    fullResUrls: fullResUrls,
                    externalUrl: safeExternalUrl
                )
            )
        }
        return chapters
    }

    public func fetchGenres() async throws -> [GenreCategory] {
        let url = baseURL.appendingPathComponent("genres")
        let (data, response) = try await session.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode([GenreCategory].self, from: data)
    }

    public func fetchTopAuthors() async throws -> [Writer] {
        let url = baseURL.appendingPathComponent("authors").appendingPathComponent("top")
        let (data, response) = try await session.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode([Writer].self, from: data)
    }

    public func fetchUpdateFeed() async throws -> UpdateFeed {
        let url = baseURL.appendingPathComponent("updates")
        let (data, response) = try await session.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(UpdateFeed.self, from: data)
    }

    public func fetchShelf(deviceId: UUID, token: String) async throws -> [ShelfSyncItem] {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent("shelf"),
            resolvingAgainstBaseURL: true
        ) else {
            throw URLError(.badURL)
        }
        components.queryItems = [URLQueryItem(name: "deviceId", value: deviceId.uuidString)]
        guard let targetURL = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: targetURL)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode([ShelfSyncItem].self, from: data)
    }

    public func register(email: String, password: String, name: String, handle: String = "") async throws -> AuthTokenResponse {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("register")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "email": email,
            "password": password,
            "name": name,
            "handle": handle
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, data: data)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(AuthTokenResponse.self, from: data)
    }

    public func login(email: String, password: String) async throws -> AuthTokenResponse {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("login")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = [
            "email": email,
            "password": password
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, data: data)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(AuthTokenResponse.self, from: data)
    }

    public func requestPasswordReset(email: String) async throws {
        Self.lastDevelopmentRecoveryToken = nil
        let bodyData = try JSONSerialization.data(withJSONObject: ["email": email])
        var candidateRoots: [URL] = [baseURL]
        if explicitBaseURL == nil {
            for fallbackString in [
                Bundle.main.object(forInfoDictionaryKey: "FABLE_API_BASE_URL") as? String,
                Self.cloudRenderBaseURLString
            ].compactMap({ $0 }) {
                if let fallbackURL = URL(string: fallbackString),
                   !candidateRoots.contains(where: { $0.absoluteString == fallbackURL.absoluteString }) {
                    candidateRoots.append(fallbackURL)
                }
            }
        }

        var lastError: Error?
        for root in candidateRoots {
            let url = root.appendingPathComponent("auth").appendingPathComponent("password-reset").appendingPathComponent("request")
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = bodyData
            request.timeoutInterval = 8.0

            do {
                let (data, response) = try await session.data(for: request)
                try validateResponse(response, data: data)
                if let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let recoveryToken = payload["recoveryToken"] as? String,
                   !recoveryToken.isEmpty {
                    Self.lastDevelopmentRecoveryToken = recoveryToken
                }
                return
            } catch {
                lastError = error
            }
        }
        throw lastError ?? APIRequestError(message: "The server could not complete the request.")
    }

    public func confirmPasswordReset(token: String, newPassword: String) async throws {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("password-reset").appendingPathComponent("confirm")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "token": token,
            "newPassword": newPassword,
        ])

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, data: data)
    }

    public func recordReadingSession(_ request: ReadingSessionRequest, token: String) async throws {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("me").appendingPathComponent("reading-sessions")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        urlRequest.httpBody = try encoder.encode(request)
        let (data, response) = try await session.data(for: urlRequest)
        try validateResponse(response, data: data)
    }

    public func fetchReadingStats(token: String) async throws -> ReadingStatsDTO {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("me").appendingPathComponent("stats")
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validateResponse(response, data: data)
        return try JSONDecoder().decode(ReadingStatsDTO.self, from: data)
    }

    public func logout(token: String) async throws {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("logout")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try validateResponse(response, data: data)
    }

    public func updateProfile(_ request: ProfileUpdateRequest, token: String) async throws -> AuthUserDTO {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("me")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "PATCH"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        urlRequest.httpBody = try JSONEncoder().encode(request)

        let (data, response) = try await session.data(for: urlRequest)
        try validateResponse(response, data: data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(AuthUserDTO.self, from: data)
    }

    public func deleteAccount(token: String) async throws {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("me")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "DELETE"
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: urlRequest)
        try validateResponse(response, data: data)
    }

    public func fetchCurrentUser(token: String) async throws -> AuthUserDTO {
        let url = baseURL.appendingPathComponent("auth").appendingPathComponent("me")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validateResponse(response, data: data)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = Self.iso8601DateDecodingStrategy
        return try decoder.decode(AuthUserDTO.self, from: data)
    }
}
