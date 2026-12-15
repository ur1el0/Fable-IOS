import SwiftUI
import Combine

@MainActor
public final class AuthManager: ObservableObject {
    public static let shared = AuthManager(
        apiService: StoryAPIService(),
        keychainStore: KeychainStore.shared,
        userDefaults: .standard,
        isSharedInstance: true
    )

    private let sessionStorageKey = "fable_persisted_session_v1"
    private let pendingProfileKeyPrefix = "fable_pending_profile_"
    private let apiService: StoryAPIServiceProtocol
    private let keychain: KeychainStoring
    private let userDefaults: UserDefaults
    private let isSharedInstance: Bool

    @Published public private(set) var currentSession: UserSession?
    @Published public private(set) var isAuthenticated: Bool = false
    @Published public private(set) var isGuestMode: Bool = false
    @Published public var authErrorMessage: String?
    @Published public var isLoading: Bool = false

    public convenience init(apiService: StoryAPIServiceProtocol = StoryAPIService()) {
        self.init(
            apiService: apiService,
            keychainStore: KeychainStore.shared,
            userDefaults: .standard,
            isSharedInstance: false
        )
    }

    init(
        apiService: StoryAPIServiceProtocol = StoryAPIService(),
        keychainStore: KeychainStoring,
        userDefaults: UserDefaults = .standard,
        isSharedInstance: Bool = false
    ) {
        self.apiService = apiService
        self.keychain = keychainStore
        self.userDefaults = userDefaults
        self.isSharedInstance = isSharedInstance
        restoreSession()
    }

    public static func makeIsolated(
        apiService: StoryAPIServiceProtocol = StoryAPIService(),
        keychainStore: KeychainStoring = EphemeralKeychainStore(),
        userDefaults: UserDefaults
    ) -> AuthManager {
        AuthManager(
            apiService: apiService,
            keychainStore: keychainStore,
            userDefaults: userDefaults,
            isSharedInstance: false
        )
    }

    // MARK: - Session Restoration
    private func restoreSession() {
        if let sessionData = keychain.readData(key: "userSession"),
           let session = try? JSONDecoder().decode(UserSession.self, from: sessionData) {
            restore(session)
            return
        }

        guard let data = userDefaults.data(forKey: sessionStorageKey) else {
            return
        }
        do {
            let session = try JSONDecoder().decode(UserSession.self, from: data)
            guard session.isGuest || hasServerAccessToken else {
                keychain.deleteData(key: "userSession")
                keychain.deleteAccessToken()
                userDefaults.removeObject(forKey: sessionStorageKey)
                return
            }
            if let encoded = try? JSONEncoder().encode(session) {
                if keychain.saveData(key: "userSession", data: encoded) {
                    userDefaults.removeObject(forKey: sessionStorageKey)
                } else if !session.isGuest {
                    userDefaults.removeObject(forKey: sessionStorageKey)
                    return
                }
            }
            restore(session)
        } catch {
            userDefaults.removeObject(forKey: sessionStorageKey)
        }
    }

    private var hasServerAccessToken: Bool {
        guard let token = keychain.readAccessToken() else { return false }
        return !token.hasPrefix("fable_token_") && !token.hasPrefix("token_")
    }

    private func restore(_ session: UserSession) {
        guard session.isGuest || hasServerAccessToken else {
            keychain.deleteData(key: "userSession")
            keychain.deleteAccessToken()
            return
        }
        if session.isGuest {
            keychain.deleteAccessToken()
        }
        currentSession = session
        isAuthenticated = true
        isGuestMode = session.isGuest
    }

    private func makeSession(from user: AuthUserDTO) -> UserSession {
        UserSession(
            id: user.id,
            name: user.name,
            handle: user.handle,
            email: user.email,
            bio: user.bio,
            avatarName: user.avatarImageUrl ?? user.avatarImageName,
            joinedDate: user.createdAtUtc
        )
    }

    @discardableResult
    func persistSession(_ session: UserSession, accessToken: String?) -> Bool {
        do {
            let data = try JSONEncoder().encode(session)
            if session.isGuest {
                // Guest metadata has no credentials and remains usable without Keychain access.
                if keychain.saveData(key: "userSession", data: data) {
                    userDefaults.removeObject(forKey: sessionStorageKey)
                } else {
                    userDefaults.set(data, forKey: sessionStorageKey)
                }
                keychain.deleteAccessToken()
                acceptSession(session)
                return true
            }

            guard let token = accessToken ?? keychain.readAccessToken(),
                  !token.isEmpty,
                  !token.hasPrefix("fable_token_"),
                  !token.hasPrefix("token_") else {
                failSecurePersistence(message: "A valid access token is required to sign in securely.")
                return false
            }

            guard keychain.saveData(key: "userSession", data: data),
                  keychain.saveAccessToken(token) else {
                failSecurePersistence(message: "Failed to secure the local user session.")
                return false
            }

            userDefaults.removeObject(forKey: sessionStorageKey)
            acceptSession(session)
            return true
        } catch {
            authErrorMessage = "Failed to secure local user session."
            return false
        }
    }

    private func failSecurePersistence(message: String) {
        clearLocalSession()
        authErrorMessage = message
        if isSharedInstance {
            AuthViewModel.shared.adoptSignedOutState()
        }
    }

    func clearLocalSession() {
        keychain.deleteData(key: "userSession")
        keychain.deleteAccessToken()
        userDefaults.removeObject(forKey: sessionStorageKey)
        currentSession = nil
        isAuthenticated = false
        isGuestMode = false
        authErrorMessage = nil
    }

    func acceptSession(_ session: UserSession) {
        currentSession = session
        isAuthenticated = true
        isGuestMode = session.isGuest
        authErrorMessage = nil
        if isSharedInstance {
            AuthViewModel.shared.adoptSession(session)
        }
    }

    public func signIn(email: String, password: String) async -> Bool {
        isLoading = true
        authErrorMessage = nil
        defer { isLoading = false }

        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedEmail.contains("@"), trimmedEmail.contains(".") else {
            authErrorMessage = "Please enter a valid email address."
            return false
        }
        guard password.count >= 6 else {
            authErrorMessage = "Password must be at least 6 characters."
            return false
        }

        do {
            let response = try await apiService.login(email: trimmedEmail, password: password)
            return persistSession(makeSession(from: response.user), accessToken: response.accessToken)
        } catch let error as APIRequestError {
            authErrorMessage = error.message
            return false
        } catch {
            authErrorMessage = "Sign in failed. Check your connection."
            return false
        }
    }

    public func signUp(name: String, handle: String, email: String, password: String) async -> Bool {
        isLoading = true
        authErrorMessage = nil
        defer { isLoading = false }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            authErrorMessage = "Author name cannot be blank."
            return false
        }
        guard trimmedEmail.contains("@"), trimmedEmail.contains(".") else {
            authErrorMessage = "Please provide a valid email."
            return false
        }
        guard password.count >= 12 else {
            authErrorMessage = "Password must be at least 12 characters."
            return false
        }

        do {
            let response = try await apiService.register(email: trimmedEmail, password: password, name: trimmedName, handle: handle)
            let session = makeSession(from: response.user)
            return persistSession(session, accessToken: response.accessToken)
        } catch let error as APIRequestError {
            authErrorMessage = error.message
            return false
        } catch {
            authErrorMessage = "Account creation failed. Check your connection."
            return false
        }
    }

    public func continueAsGuest() {
        let guest = UserSession.guest()
        _ = persistSession(guest, accessToken: nil)
    }

    public func updateProfile(name: String, handle: String, bio: String, avatarName: String? = nil) async -> Bool {
        guard var session = currentSession else { return false }
        let previousSession = session
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            authErrorMessage = "Display name cannot be blank."
            return false
        }
        let cleanHandle = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        session.name = cleanName
        session.handle = cleanHandle.isEmpty || cleanHandle.hasPrefix("@") ? cleanHandle : "@\(cleanHandle)"
        session.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        if let avatarName { session.avatarName = avatarName }
        guard persistSession(session, accessToken: nil) else { return false }
        guard !session.isGuest else { return true }

        let request = ProfileUpdateRequest(name: session.name, handle: session.handle, bio: session.bio)
        let pendingKey = pendingProfileKeyPrefix + session.id.uuidString
        if let data = try? JSONEncoder().encode(request) {
            userDefaults.set(data, forKey: pendingKey)
        }
        guard let token = keychain.readAccessToken() else {
            authErrorMessage = "Profile saved locally. It will sync after the next sign in."
            return false
        }

        do {
            let user = try await apiService.updateProfile(request, token: token)
            var updatedSession = makeSession(from: user)
            if let customAvatar = session.avatarName, !customAvatar.isEmpty {
                updatedSession.avatarName = customAvatar
            }
            guard persistSession(updatedSession, accessToken: token) else { return false }
            userDefaults.removeObject(forKey: pendingKey)
            authErrorMessage = nil
            return true
        } catch let error as APIRequestError {
            _ = persistSession(previousSession, accessToken: token)
            userDefaults.removeObject(forKey: pendingKey)
            authErrorMessage = error.message
            return false
        } catch {
            authErrorMessage = "Profile saved locally and queued to sync when online."
            return true
        }
    }

    public func deleteAccount() async -> Bool {
        guard let session = currentSession, !session.isGuest,
              let token = keychain.readAccessToken() else {
            authErrorMessage = "Sign in again to delete this account."
            return false
        }

        do {
            try await apiService.deleteAccount(token: token)
            clearLocalSessionState(for: session.id)
            return true
        } catch let error as APIRequestError {
            authErrorMessage = error.message
            return false
        } catch {
            authErrorMessage = "Unable to delete account right now. Please try again."
            return false
        }
    }

    private func clearLocalSessionState(for userId: UUID?) {
        if let userId {
            userDefaults.removeObject(forKey: pendingProfileKeyPrefix + userId.uuidString)
        }
        keychain.deleteData(key: "userSession")
        keychain.deleteAccessToken()
        userDefaults.removeObject(forKey: sessionStorageKey)
        self.currentSession = nil
        self.isAuthenticated = false
        self.isGuestMode = false
        self.authErrorMessage = nil
        if isSharedInstance {
            AuthViewModel.shared.adoptSignedOutState()
        }
    }

    public func syncPendingProfile() async {
        guard let session = currentSession, !session.isGuest,
              let token = keychain.readAccessToken() else { return }
        let pendingKey = pendingProfileKeyPrefix + session.id.uuidString
        guard let data = userDefaults.data(forKey: pendingKey),
              let request = try? JSONDecoder().decode(ProfileUpdateRequest.self, from: data) else { return }

        do {
            let user = try await apiService.updateProfile(request, token: token)
            _ = persistSession(makeSession(from: user), accessToken: token)
            userDefaults.removeObject(forKey: pendingKey)
        } catch {
            authErrorMessage = "Profile update remains queued while the backend is unavailable."
        }
    }

    public func signOut() {
        if let session = currentSession, !session.isGuest,
           let token = keychain.readAccessToken() {
            Task { try? await apiService.logout(token: token) }
        }
        clearLocalSessionState(for: currentSession?.id)
    }
}
