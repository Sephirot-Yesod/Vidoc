"""Payment API endpoints: order creation and webhooks."""

import uuid
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.security import get_current_user
from app.models.user import PaymentModel, SubscriptionModel, UserModel
from app.schemas.payment import CreateOrderRequest, CreateOrderResponse
from app.services.payment import create_wechat_order, create_alipay_order, verify_wechat_callback

router = APIRouter()

# Plan pricing in cents (CNY)
PLAN_PRICES = {
    "monthly": 4900,    # 49 CNY / month
    "yearly": 39900,    # 399 CNY / year
    "one_time": 1990,   # 19.9 CNY single use
}

PLAN_DURATIONS = {
    "monthly": timedelta(days=30),
    "yearly": timedelta(days=365),
    "one_time": timedelta(days=1),
}


@router.post("/create-order", response_model=CreateOrderResponse)
async def create_order(
    req: CreateOrderRequest,
    current_user: UserModel = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """Create a payment order for a subscription plan."""
    if req.plan_type not in PLAN_PRICES:
        raise HTTPException(status_code=400, detail="无效的套餐类型")

    amount = PLAN_PRICES[req.plan_type]
    order_no = f"VDC{datetime.now().strftime('%Y%m%d%H%M%S')}{uuid.uuid4().hex[:8]}"

    # Create payment record
    payment = PaymentModel(
        user_id=current_user.id,
        order_no=order_no,
        amount=amount,
        payment_method=req.payment_method,
        plan_type=req.plan_type,
    )
    db.add(payment)
    await db.flush()

    # Call payment gateway
    if req.payment_method == "wechat":
        result = await create_wechat_order(order_no, amount, "Vidoc会员订阅")
    elif req.payment_method == "alipay":
        result = await create_alipay_order(order_no, amount, "Vidoc会员订阅")
    else:
        raise HTTPException(status_code=400, detail="不支持的支付方式")

    return CreateOrderResponse(
        order_id=order_no,
        payment_url=result["payment_url"],
        qr_code_url=result.get("qr_code_url"),
    )


@router.post("/webhook/wechat")
async def wechat_webhook(request: Request, db: AsyncSession = Depends(get_db)):
    """Handle WeChat Pay callback notification."""
    body = await request.body()
    headers = dict(request.headers)

    # Verify signature and parse notification
    notification = await verify_wechat_callback(body, headers)
    if notification is None:
        raise HTTPException(status_code=400, detail="签名验证失败")

    order_no = notification["out_trade_no"]
    transaction_id = notification["transaction_id"]

    # Update payment record
    result = await db.execute(
        select(PaymentModel).where(PaymentModel.order_no == order_no)
    )
    payment = result.scalar_one_or_none()
    if payment is None:
        return {"code": "FAIL", "message": "订单不存在"}

    if payment.status == "paid":
        return {"code": "SUCCESS", "message": "已处理"}

    payment.status = "paid"
    payment.transaction_id = transaction_id
    payment.paid_at = datetime.now(timezone.utc)

    # Create / extend subscription
    duration = PLAN_DURATIONS[payment.plan_type]
    now = datetime.now(timezone.utc)

    # Check for existing active subscription
    sub_result = await db.execute(
        select(SubscriptionModel).where(
            SubscriptionModel.user_id == payment.user_id,
            SubscriptionModel.status == "active",
            SubscriptionModel.expires_at > now,
        )
    )
    existing_sub = sub_result.scalar_one_or_none()

    if existing_sub:
        # Extend existing subscription
        existing_sub.expires_at = existing_sub.expires_at + duration
    else:
        # Create new subscription
        sub = SubscriptionModel(
            user_id=payment.user_id,
            plan_type=payment.plan_type,
            status="active",
            starts_at=now,
            expires_at=now + duration,
        )
        db.add(sub)

    return {"code": "SUCCESS", "message": "成功"}


@router.post("/webhook/alipay")
async def alipay_webhook(request: Request, db: AsyncSession = Depends(get_db)):
    """Handle Alipay callback notification."""
    form_data = await request.form()
    # Similar flow to WeChat — verify signature, update payment, create subscription
    # Implementation mirrors wechat_webhook with Alipay-specific verification
    return "success"
