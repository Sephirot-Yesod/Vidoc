"""Auth API endpoints: login, register, OAuth, SMS."""

import random
import string
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.security import (
    create_access_token,
    create_refresh_token,
    get_current_user,
    hash_password,
    verify_password,
)
from app.models.user import InviteCodeModel, SubscriptionModel, UserModel
from app.schemas.auth import (
    EmailLoginRequest,
    OAuthCallbackRequest,
    PhoneLoginRequest,
    RegisterRequest,
    SMSCodeRequest,
    TokenResponse,
    UserResponse,
)
from app.services.sms import send_sms_code, verify_sms_code
from app.services.oauth import get_wechat_user_info

router = APIRouter()


@router.post("/sms-code")
async def send_verification_code(
    req: SMSCodeRequest, db: AsyncSession = Depends(get_db)
):
    """Send SMS verification code to the given phone number."""
    code = "".join(random.choices(string.digits, k=6))
    await send_sms_code(req.phone, code)
    # In production, store the code in Redis with TTL
    return {"message": "验证码已发送"}


@router.post("/login", response_model=TokenResponse)
async def login(req: PhoneLoginRequest | EmailLoginRequest, db: AsyncSession = Depends(get_db)):
    """Login via phone + SMS code or email + password."""
    user = None

    if isinstance(req, PhoneLoginRequest):
        # Verify SMS code
        if not await verify_sms_code(req.phone, req.code):
            raise HTTPException(status_code=400, detail="验证码无效或已过期")
        result = await db.execute(
            select(UserModel).where(UserModel.phone == req.phone)
        )
        user = result.scalar_one_or_none()
        if user is None:
            # Auto-register on first phone login
            user = UserModel(phone=req.phone, nickname=f"用户{req.phone[-4:]}")
            db.add(user)
            await db.flush()
    else:
        result = await db.execute(
            select(UserModel).where(UserModel.email == req.email)
        )
        user = result.scalar_one_or_none()
        if user is None or not verify_password(req.password, user.password_hash or ""):
            raise HTTPException(status_code=401, detail="邮箱或密码错误")

    access_token = create_access_token(user.id)
    refresh_token = create_refresh_token(user.id)
    return TokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
        expires_in=1800,
    )


@router.post("/register", response_model=TokenResponse)
async def register(req: RegisterRequest, db: AsyncSession = Depends(get_db)):
    """Register a new account with email + password. Optional invite code for trial."""
    # Check if email already exists
    result = await db.execute(
        select(UserModel).where(UserModel.email == req.email)
    )
    if result.scalar_one_or_none():
        raise HTTPException(status_code=400, detail="该邮箱已注册")

    # Validate invite code if provided
    if req.invite_code:
        code_result = await db.execute(
            select(InviteCodeModel).where(
                InviteCodeModel.code == req.invite_code,
                InviteCodeModel.is_active == True,
            )
        )
        invite = code_result.scalar_one_or_none()
        if invite is None or invite.current_uses >= invite.max_uses:
            raise HTTPException(status_code=400, detail="邀请码无效或已用完")
        invite.current_uses += 1

    user = UserModel(
        email=req.email,
        password_hash=hash_password(req.password),
        nickname=req.email.split("@")[0],
    )
    db.add(user)
    await db.flush()

    # Grant trial subscription if invite code was used
    if req.invite_code:
        trial = SubscriptionModel(
            user_id=user.id,
            plan_type="trial",
            status="active",
            starts_at=datetime.now(timezone.utc),
            expires_at=datetime.now(timezone.utc) + timedelta(days=7),
        )
        db.add(trial)

    access_token = create_access_token(user.id)
    refresh_token = create_refresh_token(user.id)
    return TokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
        expires_in=1800,
    )


@router.post("/oauth/{provider}", response_model=TokenResponse)
async def oauth_login(
    provider: str, req: OAuthCallbackRequest, db: AsyncSession = Depends(get_db)
):
    """Handle OAuth login callback from WeChat, Douyin, etc."""
    if provider == "wechat":
        wechat_user = await get_wechat_user_info(req.code)
        result = await db.execute(
            select(UserModel).where(UserModel.wechat_openid == wechat_user["openid"])
        )
        user = result.scalar_one_or_none()
        if user is None:
            user = UserModel(
                wechat_openid=wechat_user["openid"],
                nickname=wechat_user.get("nickname"),
                avatar_url=wechat_user.get("headimgurl"),
            )
            db.add(user)
            await db.flush()
    else:
        raise HTTPException(status_code=400, detail=f"不支持的登录方式: {provider}")

    access_token = create_access_token(user.id)
    refresh_token = create_refresh_token(user.id)
    return TokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
        expires_in=1800,
    )


@router.get("/me", response_model=UserResponse)
async def get_me(current_user: UserModel = Depends(get_current_user)):
    """Get current authenticated user profile."""
    return current_user
