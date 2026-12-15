#if DEBUG
import Foundation

@MainActor
public struct AuthTests {
    public static func runAllTests() async -> (passed: Int, total: Int, failures: [String]) {
        var passed = 0
        var total = 0
        var failures: [String] = []

        func assert(_ condition: Bool, _ testName: String) {
            total += 1
            if condition {
                passed += 1
            } else {
                failures.append(testName)
            }
        }

        let suiteName = "fable.diagnostics.auth.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName) ?? UserDefaults()
        defer {
            isolatedDefaults.removePersistentDomain(forName: suiteName)
        }

        let isolatedKeychain = EphemeralKeychainStore()
        let liveSessionIdBefore = AuthManager.shared.currentSession?.id
        let liveAuthBefore = AuthManager.shared.isAuthenticated
        let liveViewModelUserBefore = AuthViewModel.shared.currentUser?.id

        let auth = AuthManager.makeIsolated(
            keychainStore: isolatedKeychain,
            userDefaults: isolatedDefaults
        )
        auth.signOut()

        // Test 1: Invalid email format rejection
        let invalidEmailResult = await auth.signIn(email: "not-an-email", password: "password123")
        assert(!invalidEmailResult && auth.authErrorMessage == "Please enter a valid email address.", "Reject Invalid Email")

        // Test 2: Password length enforcement (>= 6)
        let shortPasswordResult = await auth.signIn(email: "test@fable.app", password: "123")
        assert(!shortPasswordResult && auth.authErrorMessage == "Password must be at least 6 characters.", "Enforce Minimum Password Length")

        // Test 3: Guest session generation on isolated manager
        auth.continueAsGuest()
        assert(auth.isAuthenticated && auth.isGuestMode && auth.currentSession?.name == "Guest", "Guest Session Generation")
        auth.signOut()

        // Test 4: Isolated AuthViewModel <-> paired AuthManager sync without mutating live singletons
        let authViewModel = AuthViewModel.makeIsolated(
            keychainStore: isolatedKeychain,
            userDefaults: isolatedDefaults,
            pairedAuthManager: auth
        )
        authViewModel.continueAsGuest()
        let guestSession = authViewModel.currentUser
        let hasGuestAuthState: Bool
        if case .signedIn(let session) = authViewModel.authState {
            hasGuestAuthState = session.isGuest && session.id == guestSession?.id
        } else {
            hasGuestAuthState = false
        }
        assert(
            guestSession?.isGuest == true && hasGuestAuthState && auth.isGuestMode,
            "Guest Session Generation Through Auth View Model"
        )

        // Test 5: Isolated sign-out state cleanup & live session preservation
        authViewModel.logout()
        assert(
            authViewModel.currentUser == nil
                && auth.currentSession == nil
                && !auth.isAuthenticated
                && isolatedKeychain.readAccessToken() == nil
                && isolatedKeychain.readData(key: "userSession") == nil,
            "Sign Out State Cleanup"
        )
        assert(
            AuthManager.shared.currentSession?.id == liveSessionIdBefore
                && AuthManager.shared.isAuthenticated == liveAuthBefore
                && AuthViewModel.shared.currentUser?.id == liveViewModelUserBefore,
            "Preserve Live Session During Diagnostics"
        )

        return (passed, total, failures)
    }
}
#endif
