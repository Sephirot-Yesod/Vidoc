"""Alibaba Cloud ASR service using DashScope Paraformer API.

Local-first architecture: the client extracts audio locally and uploads it.
We temporarily store it on OSS for the ASR API, then delete it.

Uses the DashScope Paraformer-v2 model for recording file recognition
with word-level timestamps and speaker diarization.

API docs: https://www.alibabacloud.com/help/en/model-studio/paraformer-recorded-speech-recognition-restful-api
"""

import asyncio
import json
import uuid

import httpx

from app.core.config import settings
from app.services.oss import upload_from_local, generate_signed_url, delete_object

# Known Chinese filler words
FILLER_WORDS = {"呃", "嗯", "啊", "那个", "就是", "然后", "所以说", "这个"}

# DashScope API endpoints
DASHSCOPE_SUBMIT_URL = "https://dashscope.aliyuncs.com/api/v1/services/audio/asr/transcription"
DASHSCOPE_TASK_URL = "https://dashscope.aliyuncs.com/api/v1/tasks"


def _get_headers() -> dict:
    """Build auth headers for DashScope API."""
    return {
        "Authorization": f"Bearer {settings.DASHSCOPE_API_KEY}",
        "Content-Type": "application/json",
        "X-DashScope-Async": "enable",
    }


async def submit_asr_task(audio_url: str) -> str:
    """Submit a recording file recognition task to DashScope Paraformer.

    Returns the task_id for polling.
    """
    payload = {
        "model": "paraformer-v2",
        "input": {
            "file_urls": [audio_url],
        },
        "parameters": {
            "language_hints": ["zh", "en"],
            "diarization_enabled": True,        # Speaker diarization
        },
    }

    async with httpx.AsyncClient(timeout=30) as client:
        response = await client.post(
            DASHSCOPE_SUBMIT_URL,
            headers=_get_headers(),
            json=payload,
        )

    result = response.json()
    print(f"[ASR] Submit response: {response.status_code} {json.dumps(result, ensure_ascii=False)[:500]}")

    if response.status_code != 200:
        raise RuntimeError(f"ASR submission failed: {result}")

    task_id = result.get("output", {}).get("task_id")
    if not task_id:
        raise RuntimeError(f"ASR submission returned no task_id: {result}")

    return task_id


async def poll_asr_result(task_id: str, max_retries: int = 180, interval: int = 5) -> dict:
    """Poll for ASR task completion. Returns the full result dict."""
    url = f"{DASHSCOPE_TASK_URL}/{task_id}"
    headers = {
        "Authorization": f"Bearer {settings.DASHSCOPE_API_KEY}",
    }

    async with httpx.AsyncClient(timeout=30) as client:
        for i in range(max_retries):
            response = await client.get(url, headers=headers)
            result = response.json()
            status = result.get("output", {}).get("task_status", "")
            print(f"[ASR] Poll #{i+1}: status={status}")

            if status == "SUCCEEDED":
                return result
            elif status in ("RUNNING", "PENDING"):
                await asyncio.sleep(interval)
            else:
                raise RuntimeError(f"ASR task failed: {result}")

    raise TimeoutError("ASR task timed out")


async def fetch_transcription(transcription_url: str) -> dict:
    """Download the transcription JSON from the result URL."""
    async with httpx.AsyncClient(timeout=30) as client:
        response = await client.get(transcription_url)
        return response.json()


def parse_asr_result(asr_result: dict) -> list[dict]:
    """Parse DashScope Paraformer ASR result into word blocks.

    The result contains a list of file results, each with a transcription_url.
    The transcription JSON format:
    {
        "transcripts": [{
            "sentences": [{
                "begin_time": 100,
                "end_time": 3820,
                "text": "...",
                "speaker_id": 0,
                "words": [{"begin_time": 100, "end_time": 596, "text": "Hello", "punctuation": " "}, ...]
            }]
        }]
    }
    """
    word_blocks = []
    sort_order = 0

    transcripts = asr_result.get("transcripts", [])
    for transcript in transcripts:
        sentences = transcript.get("sentences", [])
        for sentence in sentences:
            speaker = str(sentence.get("speaker_id", 0))
            words = sentence.get("words", [])

            if words:
                for word_info in words:
                    text = word_info.get("text", "").strip()
                    if not text:
                        continue

                    start_ms = word_info.get("begin_time", 0)
                    end_ms = word_info.get("end_time", 0)

                    word_blocks.append({
                        "text": text,
                        "media_start": start_ms / 1000.0,
                        "media_end": end_ms / 1000.0,
                        "speaker_label": f"speaker_{speaker}",
                        "is_filler": text in FILLER_WORDS,
                        "sort_order": sort_order,
                    })
                    sort_order += 1
            else:
                # Fallback: use the whole sentence as one block
                text = sentence.get("text", "").strip()
                if not text:
                    continue

                start_ms = sentence.get("begin_time", 0)
                end_ms = sentence.get("end_time", 0)

                word_blocks.append({
                    "text": text,
                    "media_start": start_ms / 1000.0,
                    "media_end": end_ms / 1000.0,
                    "speaker_label": f"speaker_{speaker}",
                    "is_filler": text in FILLER_WORDS,
                    "sort_order": sort_order,
                })
                sort_order += 1

    print(f"[ASR] Parsed {len(word_blocks)} word blocks")
    return word_blocks


async def process_audio_asr(audio_path: str) -> list[dict]:
    """Full ASR pipeline for local-first architecture:

    1. Upload local audio file to OSS (temporary)
    2. Get signed URL for ASR
    3. Submit to DashScope Paraformer
    4. Poll for result
    5. Download transcription JSON
    6. Delete audio from OSS (cleanup)
    7. Return word blocks

    Returns a list of word block dicts ready for the client.
    """
    audio_oss_key = f"tmp-asr/{uuid.uuid4()}.wav"

    try:
        # Upload audio to OSS temporarily
        upload_from_local(audio_path, audio_oss_key)
        print(f"[ASR] Audio uploaded to OSS: {audio_oss_key}")

        # Get signed URL (valid for 2 hours)
        audio_url = generate_signed_url(audio_oss_key, expires=7200)
        print(f"[ASR] Signed URL generated")

        # Submit ASR task
        task_id = await submit_asr_task(audio_url)
        print(f"[ASR] Task submitted: {task_id}")

        # Poll for completion
        result = await poll_asr_result(task_id)
        print(f"[ASR] Task completed")

        # Get transcription URL from results
        results_list = result.get("output", {}).get("results", [])
        if not results_list:
            raise RuntimeError("ASR returned no results")

        first_result = results_list[0]
        subtask_status = first_result.get("subtask_status", "")
        if subtask_status != "SUCCEEDED":
            error_msg = first_result.get("message", "Unknown error")
            raise RuntimeError(f"ASR subtask failed: {error_msg}")

        transcription_url = first_result.get("transcription_url")
        if not transcription_url:
            raise RuntimeError("ASR returned no transcription_url")

        # Download and parse transcription
        transcription = await fetch_transcription(transcription_url)
        print(f"[ASR] Transcription downloaded")

        return parse_asr_result(transcription)

    finally:
        # Always clean up: delete the temporary audio from OSS
        try:
            delete_object(audio_oss_key)
            print(f"[ASR] Cleaned up OSS: {audio_oss_key}")
        except Exception:
            pass  # Best-effort cleanup
