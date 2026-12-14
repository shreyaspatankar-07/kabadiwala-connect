from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    PROJECT_NAME: str = "Kabadiwala Connect API"
    VERSION: str = "0.1.0"
    ENVIRONMENT: str = "development"
    DEBUG: bool = True

    # Database: strictly loaded from .env or container environment
    DATABASE_URL: str = Field(
        ...,
        description="Async PostgreSQL connection string (e.g. Supabase or PostGIS container)",
    )

    # Security: strictly loaded from .env or container environment
    SECRET_KEY: str = Field(
        ...,
        description="Cryptographic secret key for signing JWTs and HMAC tokens (min 32 chars in production)",
    )
    ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 60 * 24
    HANDOVER_WEIGHT_TOLERANCE_PERCENT: float = 10.0

    # Live SMS Gateway (Twilio / Fast2SMS) for real mobile phone OTP delivery
    TWILIO_ACCOUNT_SID: str | None = Field(default=None, description="Twilio Account SID")
    TWILIO_AUTH_TOKEN: str | None = Field(default=None, description="Twilio Auth Token")
    TWILIO_PHONE_NUMBER: str | None = Field(default=None, description="Twilio Sender Phone Number")
    FAST2SMS_API_KEY: str | None = Field(default=None, description="Fast2SMS API Key for India SMS route")

    # Hybrid Multilingual Voice-First Lot Intake (Groq STT + optional LLM parser)
    GROQ_API_KEY: str | None = Field(default=None, description="Groq API key for voice transcription and parsing")
    GROQ_STT_MODEL: str = Field(default="whisper-large-v3-turbo", description="Groq Whisper STT model")
    GROQ_PARSE_MODEL: str = Field(default="openai/gpt-oss-20b", description="Groq LLM fallback parser model")
    GROQ_ENABLE_LLM_PARSER: bool = Field(default=False, description="Enable optional LLM parser fallback")
    GROQ_TIMEOUT_SECONDS: float = Field(default=8.0, description="Overall deadline for voice parsing in seconds")

    @field_validator(
        "GROQ_API_KEY",
        "GROQ_STT_MODEL",
        "GROQ_PARSE_MODEL",
        "TWILIO_ACCOUNT_SID",
        "TWILIO_AUTH_TOKEN",
        "TWILIO_PHONE_NUMBER",
        "FAST2SMS_API_KEY",
        mode="after",
    )
    @classmethod
    def _strip_env_whitespace(cls, value: str | None) -> str | None:
        """Strip stray whitespace/newlines that secret managers leave in env vars.

        A trailing newline in ``GROQ_API_KEY`` becomes an illegal HTTP header
        value, so httpcore raises ``LocalProtocolError`` before the request ever
        leaves the process and callers only see a generic 503.
        """
        return value.strip() if isinstance(value, str) else value

    model_config = SettingsConfigDict(
        env_file=(".env", "backend/.env", "../.env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )


settings = Settings()
