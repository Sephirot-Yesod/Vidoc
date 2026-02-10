import SwiftUI
import Combine

/// Global application state managing auth, current project, and navigation.
final class AppState: ObservableObject {
    @Published var isAuthenticated: Bool = false
    @Published var currentUser: User?
    @Published var navigationSelection: NavigationItem = .editor

    enum NavigationItem: Hashable {
        case editor
        case projects
        case settings
        case account
    }

    private let apiClient = APIClient.shared
    private var cancellables = Set<AnyCancellable>()

    init() {
        // Restore session from keychain on launch
        restoreSession()
    }

    func restoreSession() {
        guard let token = KeychainHelper.load(key: "access_token") else {
            print("[AppState] No access token in keychain")
            return
        }
        print("[AppState] Found token, restoring session...")
        apiClient.setAccessToken(token)
        // Validate token by fetching user profile
        Task { @MainActor in
            do {
                let user = try await apiClient.fetchCurrentUser()
                self.currentUser = user
                self.isAuthenticated = true
                print("[AppState] Session restored, user: \(user.email ?? "no email")")
            } catch {
                print("[AppState] Session restore failed: \(error)")
                // Token expired or invalid
                KeychainHelper.delete(key: "access_token")
                KeychainHelper.delete(key: "refresh_token")
            }
        }
    }

    func logout() {
        isAuthenticated = false
        currentUser = nil
        KeychainHelper.delete(key: "access_token")
        KeychainHelper.delete(key: "refresh_token")
        apiClient.clearTokens()
    }
}
