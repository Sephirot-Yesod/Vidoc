"""Auth-related Pydantic schemas."""

from uuid import UUID
from datetime import datetime
from pydantic import BaseModel, EmailStr


class SMSCodeRequest(BaseModel):
    phone: str


class PhoneLoginRequest(BaseModel):
    phone: str
    code: str


class EmailLoginRequest(BaseModel):
    email: EmailStr
    password: str


class RegisterRequest(BaseModel):
    email: EmailStr
    password: str
    invite_code: str | None = None


class OAuthCallbackRequest(BaseModel):
    code: str


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    expires_in: int
    token_type: str = "bearer"


class UserResponse(BaseModel):
    id: UUID
    phone: str | None = None
    email: str | None = None
    nickname: str | None = None
    avatar_url: str | None = None
    subscription: "SubscriptionResponse | None" = None
    created_at: datetime

    model_config = {"from_attributes": True}


class SubscriptionResponse(BaseModel):
    id: UUID
    plan_type: str
    status: str
    starts_at: datetime
    expires_at: datetime

    model_config = {"from_attributes": True}
