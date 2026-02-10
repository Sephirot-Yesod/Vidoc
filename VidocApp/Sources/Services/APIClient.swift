import Foundation

/// Central API client for communicating with the Vidoc backend.
/// In the local-first architecture, only auth, subscription, and ASR transcription
/// go through the backend. Video storage, editing, and rendering are all local.
final class APIClient {
    static let shared = APIClient()

    private var baseURL: URL
    private var accessToken: String?
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    private init() {
        // Default to localhost for development; configure via environment or settings
        self.baseURL = URL(string: "http://127.0.0.1:8000/api")!
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600  // Long timeout for audio upload
        self.session = URLSession(configuration: config)

        self.decoder = JSONDecoder()
        // ISO8601 with fractional seconds support
        let iso8601Formatter = ISO8601DateFormatter()
        iso8601Formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)
            if let date = iso8601Formatter.date(from: dateString) {
                return date
            }
            // Fallback without fractional seconds
            let fallback = ISO8601DateFormatter()
            fallback.formatOptions = [.withInternetDateTime]
            if let date = fallback.date(from: dateString) {
                return date
            }
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Cannot decode date: \(dateString)"
            ))
        }
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        self.encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
    }

    func setBaseURL(_ url: URL) {
        self.baseURL = url
    }

    func setAccessToken(_ token: String) {
        self.accessToken = token
    }

    func clearTokens() {
        self.accessToken = nil
    }

    // MARK: - Auth Endpoints

    /// Send SMS verification code.
    func sendSMSCode(phone: String) async throws {
        let body = ["phone": phone]
        let _: EmptyResponse = try await post("/auth/sms-code", body: body)
    }

    /// Login with phone + SMS code.
    func loginWithPhone(phone: String, code: String) async throws -> AuthTokens {
        let body = ["phone": phone, "code": code]
        return try await post("/auth/login", body: body)
    }

    /// Login with email + password.
    func loginWithEmail(email: String, password: String) async throws -> AuthTokens {
        let body = ["email": email, "password": password]
        return try await post("/auth/login", body: body)
    }

    /// Register with email.
    func register(email: String, password: String, inviteCode: String?) async throws -> AuthTokens {
        var body = ["email": email, "password": password]
        if let code = inviteCode {
            body["invite_code"] = code
        }
        return try await post("/auth/register", body: body)
    }

    /// OAuth login callback.
    func oauthLogin(provider: String, code: String) async throws -> AuthTokens {
        let body = ["code": code]
        return try await post("/auth/oauth/\(provider)", body: body)
    }

    /// Fetch current authenticated user.
    func fetchCurrentUser() async throws -> User {
        return try await get("/auth/me")
    }

    // MARK: - ASR Transcription Endpoints

    /// Upload an extracted audio file for ASR transcription.
    /// Returns a task ID for polling.
    func transcribeAudio(fileURL: URL) async throws -> TranscribeResponse {
        let url = buildURL("/media/transcribe")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyAuth(&request)

        let boundary = UUID().uuidString
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )

        // Build multipart body
        var bodyData = Data()
        let fileData = try Data(contentsOf: fileURL)
        let fileName = fileURL.lastPathComponent

        bodyData.append("--\(boundary)\r\n".data(using: .utf8)!)
        bodyData.append(
            "Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!
        )
        bodyData.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        bodyData.append(fileData)
        bodyData.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = bodyData

        let (data, response) = try await session.data(for: request)
        try validateResponse(response)
        return try decoder.decode(TranscribeResponse.self, from: data)
    }

    /// Poll for ASR transcription status.
    func getTranscriptionStatus(taskId: String) async throws -> TranscriptionResult {
        return try await get("/media/transcribe/\(taskId)")
    }

    // MARK: - Payment Endpoints

    /// Create a payment order.
    func createPaymentOrder(planType: String, paymentMethod: String) async throws -> PaymentOrder {
        let body = ["plan_type": planType, "payment_method": paymentMethod]
        return try await post("/payment/create-order", body: body)
    }

    // MARK: - HTTP Helpers

    private func buildURL(_ path: String) -> URL {
        // Use string concatenation instead of appendingPathComponent
        // to avoid percent-encoding issues with leading slashes.
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        return URL(string: base + cleanPath)!
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let url = buildURL(path)
        print("[APIClient] GET \(url.absoluteString)")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyAuth(&request)
        do {
            let (data, response) = try await session.data(for: request)
            let httpResp = response as? HTTPURLResponse
            let respBody = String(data: data, encoding: .utf8) ?? ""
            print("[APIClient] GET Response: \(httpResp?.statusCode ?? -1) \(respBody)")
            try validateResponse(response)
            return try decoder.decode(T.self, from: data)
        } catch {
            print("[APIClient] GET Error: \(error)")
            throw error
        }
    }

    private func post<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        let url = buildURL(path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&request)
        request.httpBody = try encoder.encode(body)
        if let bodyData = request.httpBody, let bodyStr = String(data: bodyData, encoding: .utf8) {
            print("[APIClient] POST \(url.absoluteString) body: \(bodyStr)")
        }
        do {
            let (data, response) = try await session.data(for: request)
            let httpResp = response as? HTTPURLResponse
            let respBody = String(data: data, encoding: .utf8) ?? ""
            print("[APIClient] Response: \(httpResp?.statusCode ?? -1) \(respBody)")
            try validateResponse(response)
            return try decoder.decode(T.self, from: data)
        } catch {
            print("[APIClient] Error: \(error)")
            throw error
        }
    }

    private func applyAuth(_ request: inout URLRequest) {
        if let token = accessToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    private func validateResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw APIError.httpError(statusCode: http.statusCode)
        }
    }
}

// MARK: - Supporting Types

enum APIError: LocalizedError {
    case invalidResponse
    case httpError(statusCode: Int)
    case decodingError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "无效的服务器响应"
        case .httpError(let code): return "服务器错误 (\(code))"
        case .decodingError(let error): return "数据解析错误: \(error.localizedDescription)"
        }
    }
}

struct EmptyBody: Encodable {}
struct EmptyResponse: Decodable {}

/// Response from POST /media/transcribe
struct TranscribeResponse: Codable {
    let taskId: String
    let status: String
}

/// Response from GET /media/transcribe/{task_id}
struct TranscriptionResult: Codable {
    let taskId: String
    let status: String  // "processing", "completed", "failed"
    let wordBlocks: [WordBlockPayload]?
    let errorMessage: String?
}

struct WordBlockPayload: Codable {
    let text: String
    let speakerLabel: String?
    let mediaStart: Double
    let mediaEnd: Double
    let isFiller: Bool
    let sortOrder: Int
}

/// Timeline segment for building AVMutableComposition (local use).
struct TimelineSegment: Codable {
    let mediaStart: Double
    let mediaEnd: Double
}

struct PaymentOrder: Codable {
    let orderId: String
    let paymentUrl: String
    let qrCodeUrl: String?
}
