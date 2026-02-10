"""Media transcription API endpoints.

Local-first: the macOS app extracts audio locally and uploads it here.
We temporarily store it on OSS, run ASR, and return word blocks.
No permanent video/audio storage.
"""

import asyncio
import tempfile
import uuid
from pathlib import Path

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.security import get_current_user
from app.models.user import UserModel
from app.services.asr import process_audio_asr, poll_asr_result, parse_asr_result

router = APIRouter()

# In-memory task store (for simplicity; use Redis/DB for production at scale)
_tasks: dict[str, dict] = {}


@router.post("/transcribe")
async def transcribe_audio(
    file: UploadFile = File(...),
    current_user: UserModel = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """Accept an audio file upload and start ASR transcription.

    The client extracts audio from video locally and uploads the .wav file here.
    We temporarily upload to OSS for the Alibaba ASR API, then clean up.

    Returns a task_id for polling.
    """
    if not file.filename:
        raise HTTPException(status_code=400, detail="缺少文件名")

    # Save uploaded file to temp location
    task_id = str(uuid.uuid4())
    suffix = Path(file.filename).suffix or ".wav"

    with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as tmp:
        content = await file.read()
        tmp.write(content)
        tmp_path = tmp.name

    # Start ASR processing in background
    _tasks[task_id] = {"status": "processing", "word_blocks": None, "error": None}

    asyncio.create_task(_run_asr(task_id, tmp_path))

    return {"task_id": task_id, "status": "processing"}


@router.get("/transcribe/{task_id}")
async def get_transcription_status(
    task_id: str,
):
    """Poll ASR transcription status.

    No auth required — the task UUID acts as an access token.
    This avoids 401 errors when JWT expires during long ASR processing.
    """
    task = _tasks.get(task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="任务不存在")

    return {
        "task_id": task_id,
        "status": task["status"],
        "word_blocks": task["word_blocks"],
        "error_message": task["error"],
    }


async def _run_asr(task_id: str, audio_path: str):
    """Background coroutine to run ASR pipeline and update task status."""
    try:
        word_blocks = await process_audio_asr(audio_path)
        _tasks[task_id] = {
            "status": "completed",
            "word_blocks": word_blocks,
            "error": None,
        }
    except Exception as e:
        _tasks[task_id] = {
            "status": "failed",
            "word_blocks": None,
            "error": str(e),
        }
    finally:
        # Clean up temp file
        try:
            Path(audio_path).unlink(missing_ok=True)
        except Exception:
            pass
