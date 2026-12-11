from __future__ import annotations

from enum import StrEnum

from pydantic import BaseModel, Field


class JobStatus(StrEnum):
    queued = "queued"
    processing = "processing"
    completed = "completed"
    failed = "failed"
    cancelled = "cancelled"


class QualityTarget(StrEnum):
    auto = "auto"
    uhd_2160p = "uhd_2160p"
    qhd_1440p = "qhd_1440p"
    fhd_1080p = "fhd_1080p"
    hd_720p = "hd_720p"
    sd_480p = "sd_480p"
    low_360p = "low_360p"
    audio_only = "audio_only"


class CodecPreference(StrEnum):
    auto = "auto"
    h264 = "h264"
    h265 = "h265"


class EncodingQuality(StrEnum):
    compact = "compact"
    balanced = "balanced"
    high = "high"


class TranscodeRequest(BaseModel):
    quality: QualityTarget = Field(
        QualityTarget.auto,
        description="Desired output quality preset (use audio_only for AAC extraction)",
    )
    codec: CodecPreference = Field(CodecPreference.auto, description="Preferred codec for output")
    quality_profile: EncodingQuality = Field(
        EncodingQuality.balanced,
        description="Compression profile controlling the bitrate-quality envelope",
    )
