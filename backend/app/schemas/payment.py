"""Payment-related Pydantic schemas."""

from pydantic import BaseModel


class CreateOrderRequest(BaseModel):
    plan_type: str          # monthly, yearly, one_time
    payment_method: str     # wechat, alipay


class CreateOrderResponse(BaseModel):
    order_id: str
    payment_url: str
    qr_code_url: str | None = None
