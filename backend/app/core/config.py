"""Application configuration loaded from environment variables.

Slimmed down for local-first architecture — no Redis, no Celery, no STS.
"""

from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    # App
    APP_NAME: str = "Vidoc API"
    DEBUG: bool = False
    SECRET_KEY: str = "change-me-in-production"

    # Database
    DATABASE_URL: str = "postgresql+asyncpg://vidoc:vidoc@localhost:5432/vidoc"

    # CORS
    CORS_ORIGINS: list[str] = ["*"]

    # JWT
    JWT_SECRET_KEY: str = "jwt-secret-change-me"
    JWT_ALGORITHM: str = "HS256"
    JWT_ACCESS_TOKEN_EXPIRE_MINUTES: int = 30
    JWT_REFRESH_TOKEN_EXPIRE_DAYS: int = 30

    # Alibaba Cloud (OSS for temporary ASR audio)
    ALIYUN_ACCESS_KEY_ID: str = ""
    ALIYUN_ACCESS_KEY_SECRET: str = ""
    ALIYUN_OSS_BUCKET: str = "vidoc-media"
    ALIYUN_OSS_REGION: str = "cn-shanghai"
    ALIYUN_OSS_ENDPOINT: str = "https://oss-cn-shanghai.aliyuncs.com"
    ALIYUN_ASR_APP_KEY: str = ""  # Legacy NLS AppKey (no longer used)
    ALIYUN_SMS_SIGN_NAME: str = "Vidoc"
    ALIYUN_SMS_TEMPLATE_CODE: str = ""

    # DashScope (Paraformer ASR)
    DASHSCOPE_API_KEY: str = ""

    # WeChat Pay
    WECHAT_PAY_MCH_ID: str = ""
    WECHAT_PAY_API_KEY: str = ""
    WECHAT_PAY_APP_ID: str = ""
    WECHAT_PAY_CERT_SERIAL_NO: str = ""
    WECHAT_PAY_PRIVATE_KEY_PATH: str = ""

    # Alipay
    ALIPAY_APP_ID: str = ""
    ALIPAY_PRIVATE_KEY: str = ""
    ALIPAY_PUBLIC_KEY: str = ""

    # WeChat OAuth
    WECHAT_OAUTH_APP_ID: str = ""
    WECHAT_OAUTH_APP_SECRET: str = ""

    model_config = {"env_file": ".env", "env_file_encoding": "utf-8"}


settings = Settings()
