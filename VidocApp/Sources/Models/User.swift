import Foundation

/// User account model.
struct User: Identifiable, Codable {
    let id: UUID
    var phone: String?
    var email: String?
    var nickname: String?
    var avatarURL: String?
    var subscription: Subscription?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        phone: String? = nil,
        email: String? = nil,
        nickname: String? = nil,
        avatarURL: String? = nil,
        subscription: Subscription? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.phone = phone
        self.email = email
        self.nickname = nickname
        self.avatarURL = avatarURL
        self.subscription = subscription
        self.createdAt = createdAt
    }
}

/// Subscription / membership model.
struct Subscription: Codable {
    let id: UUID
    var planType: PlanType
    var status: SubscriptionStatus
    var startsAt: Date
    var expiresAt: Date

    enum PlanType: String, Codable {
        case trial          // 试用期
        case monthly        // 月包
        case yearly         // 年包
        case oneTime        // 单次购买
    }

    enum SubscriptionStatus: String, Codable {
        case active
        case expired
        case cancelled
    }

    var isActive: Bool {
        status == .active && expiresAt > Date()
    }
}

/// Authentication tokens returned from the backend.
/// Note: No custom CodingKeys needed — the decoder's .convertFromSnakeCase
/// strategy automatically maps access_token → accessToken, etc.
struct AuthTokens: Codable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    let tokenType: String?
}
