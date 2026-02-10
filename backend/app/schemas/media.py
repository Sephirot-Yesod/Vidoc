"""Media and transcription Pydantic schemas.

Local-first: no upload token or process media requests.
Only transcription-related schemas remain.
"""

from pydantic import BaseModel


class WordBlockResponse(BaseModel):
    text: str
    speaker_label: str | None = None
    media_start: float
    media_end: float
    is_filler: bool = False
    sort_order: int


class TranscribeResponse(BaseModel):
    task_id: str
    status: str


class TranscriptionStatusResponse(BaseModel):
    task_id: str
    status: str  # "processing", "completed", "failed"
    word_blocks: list[WordBlockResponse] | None = None
    error_message: str | None = None
