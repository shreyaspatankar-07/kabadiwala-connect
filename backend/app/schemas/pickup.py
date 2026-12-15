"""Pydantic v2 schemas for Doorstep Citizen Pickup Requests."""

import uuid
from datetime import datetime
from typing import Any

from pydantic import AliasChoices, BaseModel, ConfigDict, Field


class PickupCreateSchema(BaseModel):
    """Payload to create a citizen doorstep pickup request."""

    lat: float = Field(
        ...,
        validation_alias=AliasChoices("lat", "latitude"),
        ge=-90.0,
        le=90.0,
        description="Citizen latitude coordinate",
    )
    lng: float = Field(
        ...,
        validation_alias=AliasChoices("lng", "longitude"),
        ge=-180.0,
        le=180.0,
        description="Citizen longitude coordinate",
    )
    address: str | None = Field(
        default=None,
        validation_alias=AliasChoices("address", "address_text", "addressText"),
        description="Optional textual street/locality address",
    )
    categories: list[str] = Field(
        default_factory=list,
        description="Selected e-waste categories (optional for photo-first citizen submissions; classified on-site)",
    )
    photos: list[str] = Field(
        default_factory=list,
        validation_alias=AliasChoices("photos", "photo_urls", "photoUrls"),
        description="Scrap photo URLs (Supabase storage CDN)",
    )
    phone: str = Field(
        ...,
        validation_alias=AliasChoices("phone", "citizen_phone", "citizenPhone"),
        min_length=10,
        max_length=20,
        description="Citizen mobile number",
    )
    customer_name: str | None = Field(
        default=None,
        validation_alias=AliasChoices("customer_name", "customerName", "full_name", "fullName"),
        max_length=120,
        description="Citizen full name shown to the collector on the pickup order card",
    )
    otp: str = Field(
        default="123456",
        description="Single-use SMS OTP verification code",
    )
    weight_category: str | None = Field(
        default=None,
        validation_alias=AliasChoices("weight_category", "weightCategory"),
        max_length=32,
        description="Optional approximate weight bracket (e.g. 'light', 'medium', 'heavy')",
    )
    preferred_time_slot: str | None = Field(
        default=None,
        validation_alias=AliasChoices("preferred_time_slot", "time_slot", "timeSlot"),
        max_length=64,
        description="Preferred pickup time window (e.g. 'Morning 9 AM - 12 PM')",
    )
    notes: str | None = Field(
        default=None,
        validation_alias=AliasChoices("notes", "items_note", "itemsNote", "description"),
        max_length=500,
        description="Optional free-text description of the items the citizen is selling",
    )

    model_config = ConfigDict(populate_by_name=True)


class PickupResponseSchema(BaseModel):
    """Detailed response for a pickup request."""

    id: uuid.UUID
    public_code: str
    status: str
    categories: list[str]
    photo_urls: list[str]
    customer_name: str | None = None
    citizen_phone: str | None = None
    address_text: str | None = None
    weight_category: str | None = None
    preferred_time_slot: str | None = None
    notes: str | None = None
    latitude: float
    longitude: float
    lat: float | None = None
    lng: float | None = None
    estimated_distance_km: float | None = None
    distance_km: float | None = None
    assigned_collector_id: str | None = None
    created_at: datetime
    updated_at: datetime

    model_config = ConfigDict(from_attributes=True)


class PickupStatusSchema(BaseModel):
    """Citizen live-tracking status payload."""

    public_code: str
    status: str
    collector_assigned: bool
    collector_id: str | None = None
    arrival_eta: str | None = None
    updated_at: datetime | None = None

    model_config = ConfigDict(from_attributes=True)


class PickupNearbyRequest(BaseModel):
    """Query parameters for nearby collector pickup discovery."""

    lat: float = Field(ge=-90.0, le=90.0)
    lng: float = Field(ge=-180.0, le=180.0)
    radius_meters: float = Field(default=2500.0, gt=0, le=50000.0)


class PickupCompleteSchema(BaseModel):
    """Completion payload linking lot ID."""

    lot_id: str | None = Field(default=None, description="Optional offline or online lot ID")
