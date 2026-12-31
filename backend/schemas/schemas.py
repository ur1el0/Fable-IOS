from datetime import datetime, timezone
from uuid import UUID, uuid4
from typing import Optional
from pydantic import BaseModel, Field, field_validator

from core.email_validation import normalize_email_address

class ChapterDTO(BaseModel):
    id: UUID
    story_id: UUID = Field(..., serialization_alias="storyId")
    chapter_number: int = Field(..., ge=0, serialization_alias="chapterNumber")
    title: str
    content: Optional[str] = ""
    word_count: int = Field(default=0, serialization_alias="wordCount")
    created_at_utc: datetime = Field(..., serialization_alias="createdAtUtc")
    page_urls: list[str] = Field(default_factory=list, serialization_alias="pageUrls")
    data_saver_urls: list[str] = Field(default_factory=list, serialization_alias="dataSaverUrls")
    full_res_urls: list[str] = Field(default_factory=list, serialization_alias="fullResUrls")
    external_url: Optional[str] = Field(default=None, serialization_alias="externalUrl")

    model_config = {
        "populate_by_name": True
    }

class StoryDTO(BaseModel):
    id: UUID
    title: str = Field(..., min_length=1, max_length=120)
    author: str = Field(..., min_length=1, max_length=80)
    genre: str
    chapter: str = ""
    synopsis: str
    content: str
    read_time_minutes: int = Field(default=0, ge=0, serialization_alias="readTimeMinutes")
    is_bookmarked: bool = Field(default=False, serialization_alias="isBookmarked")
    is_completed: bool = Field(default=False, serialization_alias="isCompleted")
    created_at_utc: datetime = Field(..., serialization_alias="createdAtUtc")
    updated_at_utc: datetime = Field(..., serialization_alias="updatedAtUtc")
    cover_image_name: Optional[str] = Field(default=None, serialization_alias="coverImageName")
    hero_image_name: Optional[str] = Field(default=None, serialization_alias="heroImageName")
    cover_image_url: Optional[str] = Field(default=None, serialization_alias="coverImageUrl")
    total_pages: int = Field(default=0, serialization_alias="totalPages")
    current_page: int = Field(default=1, serialization_alias="currentPage")
    progress_percent: int = Field(default=0, serialization_alias="progressPercent")
    rating: Optional[float] = Field(default=None, serialization_alias="rating")
    saves_count: str = Field(default="0", serialization_alias="savesCount")
    reads_count: str = Field(default="0", serialization_alias="readsCount")
    is_tale_of_the_day: bool = Field(default=False, serialization_alias="isTaleOfTheDay")
    is_recent_submission: bool = Field(default=False, serialization_alias="isRecentSubmission")
    is_curator_spotlight: bool = Field(default=False, serialization_alias="isCuratorSpotlight")
    badge_text: Optional[str] = Field(default=None, serialization_alias="badgeText")
    total_chapters: int = Field(default=0, serialization_alias="totalChapters")
    content_format: str = Field(default="PROSE", serialization_alias="contentFormat")
    source_provider: str = Field(default="FABLE_ORIGINAL", serialization_alias="sourceProvider")
    provider_id: Optional[str] = Field(default=None, serialization_alias="providerId")
    original_language: Optional[str] = Field(default=None, serialization_alias="originalLanguage")
    provider_download_count: Optional[int] = Field(default=None, serialization_alias="providerDownloadCount")
    owner_user_id: Optional[UUID] = Field(default=None, serialization_alias="ownerUserId")
    chapters: Optional[list[ChapterDTO]] = None

    model_config = {
        "populate_by_name": True
    }

class GenreDTO(BaseModel):
    id: UUID
    name: str
    story_count: int = Field(default=0, serialization_alias="storyCount")
    readers_count: str = Field(default="0", serialization_alias="readersCount")
    description: str = ""
    image_name: str = Field(default="", serialization_alias="imageName")
    image_url: Optional[str] = Field(default=None, serialization_alias="imageUrl")

    model_config = {
        "populate_by_name": True
    }

class WriterDTO(BaseModel):
    id: UUID
    name: str
    avatar_image_name: str = Field(default="", serialization_alias="avatarImageName")
    avatar_image_url: Optional[str] = Field(default=None, serialization_alias="avatarImageUrl")
    story_count: int = Field(default=0, serialization_alias="storyCount")
    rating: Optional[float] = Field(default=None, serialization_alias="rating")

    model_config = {
        "populate_by_name": True
    }

class UpdateFeedDTO(BaseModel):
    tale_of_the_day: Optional[StoryDTO] = Field(default=None, serialization_alias="taleOfTheDay")
    curator_spotlight: Optional[StoryDTO] = Field(default=None, serialization_alias="curatorSpotlight")
    recent_submissions: list[StoryDTO] = Field(default_factory=list, serialization_alias="recentSubmissions")
    total_stories: int = Field(default=0, serialization_alias="totalStories")
    timestamp_utc: datetime = Field(..., serialization_alias="timestampUtc")

    model_config = {
        "populate_by_name": True
    }

class CreateStoryRequest(BaseModel):
    title: str = Field(..., min_length=1, max_length=120)
    genre: str = Field(..., min_length=1, max_length=50)
    chapter: Optional[str] = Field(default=None, max_length=120)
    synopsis: str = Field(..., max_length=2_000)
    content: str = Field(..., max_length=50_000)
    read_time_minutes: int = Field(default=0, ge=0, alias="readTimeMinutes")
    content_format: Optional[str] = Field(default="PROSE", max_length=20, alias="contentFormat")

    model_config = {
        "populate_by_name": True,
        "extra": "forbid",
    }


class UpdateStoryRequest(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1, max_length=120)
    genre: Optional[str] = Field(default=None, min_length=1, max_length=50)
    chapter: Optional[str] = Field(default=None, max_length=120)
    synopsis: Optional[str] = Field(default=None, max_length=2_000)
    content: Optional[str] = Field(default=None, max_length=50_000)
    read_time_minutes: Optional[int] = Field(default=None, ge=0, alias="readTimeMinutes")

    model_config = {
        "populate_by_name": True,
        "extra": "forbid",
    }

class ShelfSyncItemDTO(BaseModel):
    story_id: UUID = Field(..., alias="storyId", serialization_alias="storyId")
    reading_progress: float = Field(..., ge=0.0, le=1.0, alias="readingProgress", serialization_alias="readingProgress")
    is_bookmarked: bool = Field(..., alias="isBookmarked", serialization_alias="isBookmarked")
    is_completed: bool = Field(..., alias="isCompleted", serialization_alias="isCompleted")
    updated_at_utc: datetime = Field(..., alias="updatedAtUtc", serialization_alias="updatedAtUtc")

    model_config = {
        "populate_by_name": True
    }

class ShelfSyncPayload(BaseModel):
    device_id: UUID = Field(..., alias="deviceId", serialization_alias="deviceId")
    items: list[ShelfSyncItemDTO]

    model_config = {
        "populate_by_name": True
    }

class ShelfSyncResponse(BaseModel):
    status: str = "ok"
    reconciled_items: list[ShelfSyncItemDTO] = Field(..., serialization_alias="reconciledItems")
    server_time_utc: datetime = Field(..., serialization_alias="serverTimeUtc")

    model_config = {
        "populate_by_name": True
    }

class UserDTO(BaseModel):
    id: UUID
    email: str
    name: str
    handle: str = ""
    bio: str = ""
    avatar_image_name: Optional[str] = Field(default=None, serialization_alias="avatarImageName")
    avatar_image_url: Optional[str] = Field(default=None, serialization_alias="avatarImageUrl")
    created_at_utc: datetime = Field(..., serialization_alias="createdAtUtc")

    model_config = {
        "populate_by_name": True
    }

class LoginRequest(BaseModel):
    email: str = Field(..., min_length=3, max_length=320)
    password: str = Field(..., max_length=128)

    @field_validator("email")
    @classmethod
    def validate_email_address(cls, value: str) -> str:
        return normalize_email_address(value)

class RegisterRequest(BaseModel):
    email: str = Field(..., min_length=3, max_length=320)
    password: str = Field(..., min_length=12, max_length=128)
    name: str = Field(..., min_length=1, max_length=80)
    handle: str = Field(default="", max_length=40)

    @field_validator("email")
    @classmethod
    def validate_email_address(cls, value: str) -> str:
        return normalize_email_address(value)


class PasswordResetRequest(BaseModel):
    email: str = Field(..., min_length=3, max_length=320)

    @field_validator("email")
    @classmethod
    def validate_email_address(cls, value: str) -> str:
        return normalize_email_address(value)

    model_config = {"extra": "forbid"}


class PasswordResetConfirmRequest(BaseModel):
    token: str = Field(..., min_length=43, max_length=128)
    new_password: str = Field(..., min_length=12, max_length=128, alias="newPassword")

    model_config = {"populate_by_name": True, "extra": "forbid"}

class ProfileUpdateRequest(BaseModel):
    name: str = Field(..., min_length=1, max_length=80)
    handle: str = Field(default="", max_length=40)
    bio: str = Field(default="", max_length=500)

class AuthResponse(BaseModel):
    access_token: str = Field(..., serialization_alias="accessToken")
    token_type: str = Field(default="bearer", serialization_alias="tokenType")
    user: UserDTO

    model_config = {
        "populate_by_name": True
    }


class ReadingSessionRequest(BaseModel):
    id: UUID
    story_id: UUID = Field(..., alias="storyId", serialization_alias="storyId")
    seconds_read: int = Field(..., ge=3, le=86400, alias="secondsRead", serialization_alias="secondsRead")
    read_at_utc: datetime = Field(..., alias="readAtUtc", serialization_alias="readAtUtc")
    is_completed: bool = Field(default=False, alias="isCompleted", serialization_alias="isCompleted")

    model_config = {"populate_by_name": True, "extra": "forbid"}


class ReadingStatsDTO(BaseModel):
    stories_read_count: int = Field(..., serialization_alias="storiesReadCount")
    total_minutes_read: int = Field(..., serialization_alias="totalMinutesRead")
    streak_days: int = Field(..., serialization_alias="streakDays")

    model_config = {"populate_by_name": True}

class HealthResponse(BaseModel):
    status: str = "healthy"
    database: str = "connected"
    timestamp_utc: datetime
