"""Alibaba Cloud OSS operations — slimmed down for local-first architecture.

Only used for temporary audio storage during ASR processing.
No STS credential generation (client no longer uploads to OSS directly).
"""

import oss2

from app.core.config import settings


def get_oss_bucket() -> oss2.Bucket:
    """Get an authenticated OSS bucket instance."""
    auth = oss2.Auth(settings.ALIYUN_ACCESS_KEY_ID, settings.ALIYUN_ACCESS_KEY_SECRET)
    return oss2.Bucket(auth, settings.ALIYUN_OSS_ENDPOINT, settings.ALIYUN_OSS_BUCKET)


def generate_signed_url(oss_key: str, expires: int = 3600) -> str | None:
    """Generate a signed download URL for an OSS object."""
    if not oss_key:
        return None
    bucket = get_oss_bucket()
    return bucket.sign_url("GET", oss_key, expires)


def upload_from_local(local_path: str, oss_key: str) -> None:
    """Upload a local file to OSS."""
    bucket = get_oss_bucket()
    bucket.put_object_from_file(oss_key, local_path)


def delete_object(oss_key: str) -> None:
    """Delete an object from OSS (cleanup after ASR)."""
    bucket = get_oss_bucket()
    bucket.delete_object(oss_key)
