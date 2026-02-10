"""OAuth integration for social login (WeChat, Douyin, etc.)."""

import httpx

from app.core.config import settings


async def get_wechat_user_info(auth_code: str) -> dict:
    """Exchange WeChat auth code for access token and fetch user info.

    Returns dict with keys: openid, nickname, headimgurl, etc.
    """
    # Step 1: Exchange code for access token
    token_url = "https://api.weixin.qq.com/sns/oauth2/access_token"
    params = {
        "appid": settings.WECHAT_OAUTH_APP_ID,
        "secret": settings.WECHAT_OAUTH_APP_SECRET,
        "code": auth_code,
        "grant_type": "authorization_code",
    }

    async with httpx.AsyncClient() as client:
        resp = await client.get(token_url, params=params)
        resp.raise_for_status()
        token_data = resp.json()

    if "errcode" in token_data:
        raise RuntimeError(f"WeChat auth failed: {token_data}")

    access_token = token_data["access_token"]
    openid = token_data["openid"]

    # Step 2: Fetch user profile
    userinfo_url = "https://api.weixin.qq.com/sns/userinfo"
    params = {
        "access_token": access_token,
        "openid": openid,
        "lang": "zh_CN",
    }

    async with httpx.AsyncClient() as client:
        resp = await client.get(userinfo_url, params=params)
        resp.raise_for_status()
        user_data = resp.json()

    if "errcode" in user_data:
        raise RuntimeError(f"WeChat userinfo failed: {user_data}")

    return user_data


async def get_douyin_user_info(auth_code: str) -> dict:
    """Exchange Douyin auth code for user info.

    Note: Douyin OAuth requires separate app registration.
    """
    # Douyin OAuth flow (placeholder — requires Douyin Open Platform credentials)
    raise NotImplementedError("抖音OAuth尚未实现")


async def get_xiaohongshu_user_info(auth_code: str) -> dict:
    """Exchange Xiaohongshu auth code for user info.

    Note: Xiaohongshu Open API access is limited.
    """
    raise NotImplementedError("小红书OAuth尚未实现")
