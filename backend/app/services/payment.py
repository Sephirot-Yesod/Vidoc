"""Payment gateway integration for WeChat Pay and Alipay."""

from wechatpayv3 import WeChatPay, WeChatPayType

from app.core.config import settings


def _get_wechat_pay_client() -> WeChatPay:
    """Initialize WeChat Pay V3 client."""
    private_key_path = settings.WECHAT_PAY_PRIVATE_KEY_PATH
    private_key = ""
    if private_key_path:
        with open(private_key_path, "r") as f:
            private_key = f.read()

    return WeChatPay(
        wechatpay_type=WeChatPayType.NATIVE,
        mchid=settings.WECHAT_PAY_MCH_ID,
        private_key=private_key,
        cert_serial_no=settings.WECHAT_PAY_CERT_SERIAL_NO,
        appid=settings.WECHAT_PAY_APP_ID,
        apiv3_key=settings.WECHAT_PAY_API_KEY,
    )


async def create_wechat_order(order_no: str, amount: int, description: str) -> dict:
    """Create a WeChat Pay Native (QR code) order.

    Args:
        order_no: Unique order number
        amount: Amount in cents (CNY)
        description: Order description

    Returns:
        dict with payment_url and qr_code_url
    """
    client = _get_wechat_pay_client()

    code, result = client.pay(
        description=description,
        out_trade_no=order_no,
        amount={"total": amount, "currency": "CNY"},
        notify_url=f"{settings.APP_NAME}/api/payment/webhook/wechat",
    )

    if code != 200:
        raise RuntimeError(f"WeChat Pay order creation failed: {result}")

    return {
        "payment_url": result.get("code_url", ""),
        "qr_code_url": result.get("code_url", ""),
    }


async def create_alipay_order(order_no: str, amount: int, description: str) -> dict:
    """Create an Alipay PC payment order.

    Args:
        order_no: Unique order number
        amount: Amount in cents (CNY)
        description: Order description

    Returns:
        dict with payment_url
    """
    # Alipay SDK integration
    # Using the Alipay SDK to create a PC payment page URL
    # In production, use alipay-sdk-python or alipay-sdk-python3

    amount_yuan = amount / 100.0

    # Placeholder: construct Alipay payment URL
    # Real implementation would use the Alipay SDK
    payment_url = (
        f"https://openapi.alipay.com/gateway.do?"
        f"app_id={settings.ALIPAY_APP_ID}&"
        f"out_trade_no={order_no}&"
        f"total_amount={amount_yuan:.2f}&"
        f"subject={description}"
    )

    return {
        "payment_url": payment_url,
        "qr_code_url": None,
    }


async def verify_wechat_callback(body: bytes, headers: dict) -> dict | None:
    """Verify WeChat Pay callback signature and parse notification.

    Returns parsed notification dict, or None if verification fails.
    """
    client = _get_wechat_pay_client()

    try:
        result = client.callback(headers=headers, body=body.decode("utf-8"))
        if result:
            return result
    except Exception:
        pass

    return None
