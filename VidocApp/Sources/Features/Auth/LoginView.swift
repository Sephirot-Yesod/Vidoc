import SwiftUI

/// Login / Registration view supporting phone, email, and WeChat OAuth.
struct LoginView: View {
    @EnvironmentObject var appState: AppState

    @State private var loginMode: LoginMode = .phone
    @State private var phone: String = ""
    @State private var smsCode: String = ""
    @State private var email: String = ""
    @State private var password: String = ""
    @State private var inviteCode: String = ""
    @State private var isRegistering: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var smsSent: Bool = false
    @State private var smsCountdown: Int = 0

    enum LoginMode: String, CaseIterable {
        case phone = "手机登录"
        case email = "邮箱登录"
        case wechat = "微信登录"
    }

    private let apiClient = APIClient.shared

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                // Logo
                VStack(spacing: 8) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 48))
                        .foregroundStyle(.blue)
                    Text("Vidoc")
                        .font(.largeTitle.bold())
                    Text("文本驱动的智能视频编辑")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                // Login mode picker
                Picker("登录方式", selection: $loginMode) {
                    ForEach(LoginMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 300)

                // Login form
                VStack(spacing: 16) {
                    switch loginMode {
                    case .phone:
                        phoneLoginForm
                    case .email:
                        emailLoginForm
                    case .wechat:
                        wechatLoginView
                    }
                }
                .frame(width: 300)

                // Error message
                if let error = errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(40)
            .background(.ultraThinMaterial)
            .cornerRadius(16)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [.blue.opacity(0.1), .purple.opacity(0.1)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    // MARK: - Phone Login

    private var phoneLoginForm: some View {
        VStack(spacing: 12) {
            TextField("手机号", text: $phone)
                .textFieldStyle(.roundedBorder)

            HStack {
                TextField("验证码", text: $smsCode)
                    .textFieldStyle(.roundedBorder)

                Button(action: sendSMSCode) {
                    Text(smsCountdown > 0 ? "\(smsCountdown)s" : "获取验证码")
                }
                .disabled(phone.isEmpty || smsCountdown > 0)
                .buttonStyle(.bordered)
            }

            Button(action: loginWithPhone) {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                } else {
                    Text("登录")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(phone.isEmpty || smsCode.isEmpty || isLoading)
            .controlSize(.large)
        }
    }

    // MARK: - Email Login

    private var emailLoginForm: some View {
        VStack(spacing: 12) {
            TextField("邮箱", text: $email)
                .textFieldStyle(.roundedBorder)

            SecureField("密码", text: $password)
                .textFieldStyle(.roundedBorder)

            if isRegistering {
                TextField("邀请码（可选）", text: $inviteCode)
                    .textFieldStyle(.roundedBorder)
            }

            Button(action: isRegistering ? register : loginWithEmail) {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                } else {
                    Text(isRegistering ? "注册" : "登录")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(email.isEmpty || password.isEmpty || isLoading)
            .controlSize(.large)

            Button(action: { isRegistering.toggle() }) {
                Text(isRegistering ? "已有账号？登录" : "没有账号？注册")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
    }

    // MARK: - WeChat Login

    private var wechatLoginView: some View {
        VStack(spacing: 16) {
            Image(systemName: "qrcode")
                .font(.system(size: 80))
                .foregroundStyle(.secondary)

            Text("请使用微信扫描二维码登录")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("打开微信授权") {
                initiateWeChatLogin()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    // MARK: - Actions

    private func sendSMSCode() {
        Task {
            do {
                try await apiClient.sendSMSCode(phone: phone)
                smsSent = true
                smsCountdown = 60
                startCountdown()
            } catch {
                errorMessage = "发送验证码失败"
            }
        }
    }

    private func startCountdown() {
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            if smsCountdown > 0 {
                smsCountdown -= 1
            } else {
                timer.invalidate()
            }
        }
    }

    private func loginWithPhone() {
        isLoading = true
        errorMessage = nil
        Task { @MainActor in
            do {
                let tokens = try await apiClient.loginWithPhone(phone: phone, code: smsCode)
                handleLoginSuccess(tokens: tokens)
            } catch {
                errorMessage = "登录失败：\(error.localizedDescription)"
            }
            isLoading = false
        }
    }

    private func loginWithEmail() {
        isLoading = true
        errorMessage = nil
        Task { @MainActor in
            do {
                let tokens = try await apiClient.loginWithEmail(email: email, password: password)
                handleLoginSuccess(tokens: tokens)
            } catch {
                errorMessage = "登录失败：邮箱或密码错误"
            }
            isLoading = false
        }
    }

    private func register() {
        isLoading = true
        errorMessage = nil
        Task { @MainActor in
            do {
                let code = inviteCode.isEmpty ? nil : inviteCode
                let tokens = try await apiClient.register(
                    email: email,
                    password: password,
                    inviteCode: code
                )
                handleLoginSuccess(tokens: tokens)
            } catch {
                errorMessage = "注册失败：\(error.localizedDescription)"
            }
            isLoading = false
        }
    }

    private func initiateWeChatLogin() {
        // In production: open WeChat OAuth URL in the default browser
        // and handle the callback via a custom URL scheme
        errorMessage = "微信登录即将开放"
    }

    private func handleLoginSuccess(tokens: AuthTokens) {
        KeychainHelper.save(key: "access_token", value: tokens.accessToken)
        KeychainHelper.save(key: "refresh_token", value: tokens.refreshToken)
        apiClient.setAccessToken(tokens.accessToken)
        appState.restoreSession()
    }
}
