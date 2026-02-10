"""SMS verification code service via Alibaba Cloud SMS."""

import json

from alibabacloud_dysmsapi20170525.client import Client as DysmsClient
from alibabacloud_dysmsapi20170525.models import SendSmsRequest
from alibabacloud_tea_openapi.models import Config as OpenApiConfig

from app.core.config import settings

# In production, use Redis to store and verify codes
_code_store: dict[str, str] = {}


async def send_sms_code(phone: str, code: str) -> None:
    """Send an SMS verification code to the given phone number."""
    config = OpenApiConfig(
        access_key_id=settings.ALIYUN_ACCESS_KEY_ID,
        access_key_secret=settings.ALIYUN_ACCESS_KEY_SECRET,
        endpoint="dysmsapi.aliyuncs.com",
    )
    client = DysmsClient(config)

    request = SendSmsRequest(
        phone_numbers=phone,
        sign_name=settings.ALIYUN_SMS_SIGN_NAME,
        template_code=settings.ALIYUN_SMS_TEMPLATE_CODE,
        template_param=json.dumps({"code": code}),
    )

    response = client.send_sms(request)
    if response.body.code != "OK":
        raise RuntimeError(f"SMS send failed: {response.body.message}")

    # Store code for verification (use Redis with TTL in production)
    _code_store[phone] = code


async def verify_sms_code(phone: str, code: str) -> bool:
    """Verify an SMS code. Returns True if valid."""
    stored = _code_store.get(phone)
    if stored and stored == code:
        del _code_store[phone]
        return True
    return False
