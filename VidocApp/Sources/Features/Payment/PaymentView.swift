import SwiftUI

/// Membership and payment view showing subscription plans.
struct PaymentView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedPlan: PlanType = .monthly
    @State private var paymentMethod: PaymentMethod = .wechat
    @State private var isProcessing: Bool = false
    @State private var showQRCode: Bool = false
    @State private var qrCodeURL: String?
    @State private var errorMessage: String?

    private let apiClient = APIClient.shared

    enum PlanType: String, CaseIterable {
        case monthly = "monthly"
        case yearly = "yearly"
        case oneTime = "one_time"

        var displayName: String {
            switch self {
            case .monthly: return "月度会员"
            case .yearly: return "年度会员"
            case .oneTime: return "单次使用"
            }
        }

        var price: String {
            switch self {
            case .monthly: return "¥49/月"
            case .yearly: return "¥399/年"
            case .oneTime: return "¥19.9/次"
            }
        }

        var description: String {
            switch self {
            case .monthly: return "按月付费，随时取消"
            case .yearly: return "年付更优惠，节省32%"
            case .oneTime: return "单次导出，按需购买"
            }
        }

        var badge: String? {
            switch self {
            case .yearly: return "推荐"
            default: return nil
            }
        }
    }

    enum PaymentMethod: String, CaseIterable {
        case wechat = "wechat"
        case alipay = "alipay"

        var displayName: String {
            switch self {
            case .wechat: return "微信支付"
            case .alipay: return "支付宝"
            }
        }

        var icon: String {
            switch self {
            case .wechat: return "message.fill"
            case .alipay: return "creditcard.fill"
            }
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            Text("选择会员套餐")
                .font(.title2.bold())

            // Plan selection
            HStack(spacing: 16) {
                ForEach(PlanType.allCases, id: \.self) { plan in
                    PlanCard(
                        plan: plan,
                        isSelected: selectedPlan == plan,
                        onSelect: { selectedPlan = plan }
                    )
                }
            }

            Divider()

            // Payment method
            VStack(alignment: .leading, spacing: 12) {
                Text("支付方式")
                    .font(.headline)

                HStack(spacing: 12) {
                    ForEach(PaymentMethod.allCases, id: \.self) { method in
                        Button(action: { paymentMethod = method }) {
                            HStack {
                                Image(systemName: method.icon)
                                Text(method.displayName)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(paymentMethod == method ? Color.accentColor.opacity(0.1) : Color.clear)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(paymentMethod == method ? Color.accentColor : Color.gray.opacity(0.3))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Error
            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            // Pay button
            Button(action: createOrder) {
                if isProcessing {
                    ProgressView()
                        .scaleEffect(0.7)
                } else {
                    Text("立即支付 \(selectedPlan.price)")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isProcessing)
            .frame(width: 300)
        }
        .padding(32)
        .sheet(isPresented: $showQRCode) {
            QRCodePaymentView(qrURL: qrCodeURL ?? "")
        }
    }

    private func createOrder() {
        isProcessing = true
        errorMessage = nil

        Task { @MainActor in
            do {
                let order = try await apiClient.createPaymentOrder(
                    planType: selectedPlan.rawValue,
                    paymentMethod: paymentMethod.rawValue
                )

                if let qr = order.qrCodeUrl {
                    qrCodeURL = qr
                    showQRCode = true
                } else {
                    // Open payment URL in browser
                    if let url = URL(string: order.paymentUrl) {
                        NSWorkspace.shared.open(url)
                    }
                }
            } catch {
                errorMessage = "创建订单失败：\(error.localizedDescription)"
            }
            isProcessing = false
        }
    }
}

/// Card showing a subscription plan option.
struct PlanCard: View {
    let plan: PaymentView.PlanType
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 12) {
                if let badge = plan.badge {
                    Text(badge)
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.accentColor)
                        .cornerRadius(4)
                } else {
                    Spacer().frame(height: 18)
                }

                Text(plan.displayName)
                    .font(.headline)

                Text(plan.price)
                    .font(.title2.bold())
                    .foregroundStyle(Color.accentColor)

                Text(plan.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .frame(width: 180)
            .background(isSelected ? Color.accentColor.opacity(0.08) : Color.clear)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.gray.opacity(0.2), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

/// QR code payment view (shown in a sheet).
struct QRCodePaymentView: View {
    let qrURL: String
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text("请扫码支付")
                .font(.headline)

            // QR code placeholder — in production use CIFilter to generate QR
            Image(systemName: "qrcode")
                .font(.system(size: 120))
                .foregroundStyle(.primary)

            Text("使用微信/支付宝扫描二维码完成支付")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("完成") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(width: 320, height: 340)
    }
}
