"""API v1 endpoints for Citizen Doorstep Pickup & Spatial Dispatching."""

import secrets
import uuid
from datetime import UTC, datetime
from typing import Annotated

from fastapi import APIRouter, Depends, Query, status
from geoalchemy2 import Geometry
from geoalchemy2.elements import WKTElement
from geoalchemy2.shape import to_shape
from sqlalchemy import cast, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_db, get_optional_current_user
from app.core.errors import BadRequestError, ConflictError, NotFoundError
from app.matching.scoring import haversine_distance_km
from app.models.pickup import PickupRequest, PickupStatus
from app.models.schema import User
from app.schemas.pickup import (
    PickupCompleteSchema,
    PickupCreateSchema,
    PickupResponseSchema,
    PickupStatusSchema,
)

router = APIRouter(prefix="/pickup", tags=["Citizen Doorstep Pickup"])
pickups_alias_router = APIRouter(prefix="/pickups", tags=["Citizen Doorstep Pickup"])


def _extract_lat_lng(location) -> tuple[float, float]:
    try:
        pt = to_shape(location)
        return float(pt.y), float(pt.x)
    except Exception:
        if isinstance(location, str) and "POINT" in location:
            cleaned = location.replace("POINT", "").replace("(", "").replace(")", "").strip()
            parts = cleaned.split()
            if len(parts) >= 2:
                return float(parts[1]), float(parts[0])
        return 0.0, 0.0


def _build_pickup_response(
    req: PickupRequest,
    lat: float,
    lng: float,
    collector_lat: float | None = None,
    collector_lng: float | None = None,
) -> PickupResponseSchema:
    dist_km: float | None = None
    if collector_lat is not None and collector_lng is not None and lat != 0.0 and lng != 0.0:
        dist_km = round(haversine_distance_km(collector_lat, collector_lng, lat, lng), 2)

    return PickupResponseSchema(
        id=req.id,
        public_code=req.public_code,
        status=req.status.value,
        categories=req.categories or [],
        photo_urls=req.photo_urls or [],
        customer_name=req.customer_name,
        citizen_phone=req.citizen_phone,
        address_text=req.address_text,
        weight_category=req.weight_category,
        preferred_time_slot=req.preferred_time_slot,
        notes=req.notes,
        latitude=lat,
        longitude=lng,
        lat=lat,
        lng=lng,
        estimated_distance_km=dist_km,
        distance_km=dist_km,
        assigned_collector_id=str(req.assigned_collector_id) if req.assigned_collector_id else None,
        created_at=req.created_at,
        updated_at=req.updated_at,
    )


def _to_response_dto(
    req: PickupRequest, collector_lat: float | None = None, collector_lng: float | None = None
) -> PickupResponseSchema:
    lat, lng = _extract_lat_lng(req.location)
    return _build_pickup_response(
        req,
        lat=lat,
        lng=lng,
        collector_lat=collector_lat,
        collector_lng=collector_lng,
    )


@router.post(
    "/create",
    response_model=PickupResponseSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Create citizen pickup request (Zero-registration)",
)
@router.post(
    "",
    response_model=PickupResponseSchema,
    status_code=status.HTTP_201_CREATED,
    include_in_schema=False,
)
@pickups_alias_router.post(
    "",
    response_model=PickupResponseSchema,
    status_code=status.HTTP_201_CREATED,
    summary="Create citizen pickup request (pickups alias)",
)
async def create_pickup_request(
    payload: PickupCreateSchema,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> PickupResponseSchema:
    """Public endpoint for households to book an on-demand scrap pickup."""
    if not payload.otp or len(payload.otp) < 4:
        raise BadRequestError("Invalid verification OTP. Please provide a valid OTP.")

    year = datetime.now(UTC).year
    code_suffix = secrets.token_hex(3).upper()
    public_code = f"PR-MH-{year}-{code_suffix}"

    wkt_location = WKTElement(f"POINT({payload.lng} {payload.lat})", srid=4326)

    pickup = PickupRequest(
        public_code=public_code,
        citizen_phone=payload.phone,
        citizen_user_id=current_user.id if current_user else None,
        customer_name=(
            (payload.customer_name or "").strip()
            or (current_user.name if current_user else None)
            or None
        ),
        location=wkt_location,
        address_text=payload.address,
        categories=payload.categories or [],
        photo_urls=list(payload.photos or []),
        weight_category=payload.weight_category,
        preferred_time_slot=payload.preferred_time_slot,
        notes=(payload.notes or "").strip() or None,
        status=PickupStatus.CREATED,
    )

    db.add(pickup)
    await db.commit()
    await db.refresh(pickup)

    return _build_pickup_response(pickup, lat=float(payload.lat), lng=float(payload.lng))


@router.get(
    "/track/{public_code}",
    response_model=PickupStatusSchema,
    summary="Track pickup status by public code",
)
async def track_pickup_status(
    public_code: str,
    db: Annotated[AsyncSession, Depends(get_db)],
) -> PickupStatusSchema:
    """Public endpoint for citizens to track their pickup progress."""
    stmt = select(PickupRequest).where(PickupRequest.public_code == public_code.strip().upper())
    result = await db.execute(stmt)
    pickup = result.scalar_one_or_none()

    if not pickup:
        raise NotFoundError("PickupRequest", public_code)

    is_assigned = pickup.assigned_collector_id is not None or pickup.status in (
        PickupStatus.ACCEPTED,
        PickupStatus.ARRIVED,
        PickupStatus.COMPLETED,
    )

    eta = None
    if pickup.status == PickupStatus.ACCEPTED:
        eta = "5–10 mins (Collector on the way)"
    elif pickup.status == PickupStatus.ARRIVED:
        eta = "Collector arrived at doorstep"
    elif pickup.status == PickupStatus.COMPLETED:
        eta = "Completed"

    return PickupStatusSchema(
        public_code=pickup.public_code,
        status=pickup.status.value,
        collector_assigned=is_assigned,
        collector_id=str(pickup.assigned_collector_id) if pickup.assigned_collector_id else None,
        arrival_eta=eta,
        updated_at=pickup.updated_at,
    )


@router.get(
    "/my-requests",
    response_model=list[PickupResponseSchema],
    summary="List pickup requests created by citizen or current user",
)
async def get_my_pickup_requests(
    phone: str | None = Query(None, description="Citizen phone number"),
    db: Annotated[AsyncSession, Depends(get_db)] = None,
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> list[PickupResponseSchema]:
    """Retrieve pickup requests for citizen dashboard by phone or logged-in user.

    A portal booking is linked to the authenticated account (``citizen_user_id``)
    and to the phone number typed into the form. Either identifier is enough to
    list the booking, so a citizen whose profile has no phone yet still sees the
    pickup they just created on the web portal.
    """
    identity_filters = []
    if phone:
        identity_filters.append(PickupRequest.citizen_phone == phone)
    if current_user:
        if current_user.phone:
            identity_filters.append(PickupRequest.citizen_phone == current_user.phone)
        identity_filters.append(PickupRequest.citizen_user_id == current_user.id)

    if not identity_filters:
        # Never leak the whole pickup table to an anonymous caller.
        return []

    stmt = (
        select(PickupRequest)
        .where(or_(*identity_filters))
        .order_by(PickupRequest.created_at.desc())
    )
    result = await db.execute(stmt)
    pickups = result.scalars().all()
    return [_to_response_dto(p) for p in pickups]


@pickups_alias_router.get(
    "",
    response_model=list[PickupResponseSchema],
    summary="List open citizen doorstep pickups (newest first)",
)
async def list_open_pickups(
    db: Annotated[AsyncSession, Depends(get_db)],
    lat: float | None = Query(default=None, ge=-90.0, le=90.0),
    lng: float | None = Query(default=None, ge=-180.0, le=180.0),
    radius_meters: float = Query(default=50000.0, gt=0),
) -> list[PickupResponseSchema]:
    bind = db.get_bind()
    dialect_name = bind.dialect.name if bind is not None else ""
    is_pg = dialect_name == "postgresql"

    base_filters = [
        PickupRequest.status.in_([PickupStatus.CREATED, PickupStatus.DISPATCHED]),
        PickupRequest.assigned_collector_id.is_(None),
    ]

    if is_pg:
        geom = cast(PickupRequest.location, Geometry)
        stmt = (
            select(
                PickupRequest,
                func.ST_Y(geom).label("extracted_lat"),
                func.ST_X(geom).label("extracted_lng"),
            )
            .where(*base_filters)
            .order_by(PickupRequest.created_at.desc())
            .limit(100)
        )
        result = await db.execute(stmt)
        rows = result.all()

        radius_km = radius_meters / 1000.0
        responses: list[PickupResponseSchema] = []
        for req, extracted_lat, extracted_lng in rows:
            r_lat = float(extracted_lat) if extracted_lat is not None else 0.0
            r_lng = float(extracted_lng) if extracted_lng is not None else 0.0
            if r_lat == 0.0 and r_lng == 0.0:
                r_lat, r_lng = _extract_lat_lng(req.location)

            if lat is not None and lng is not None and r_lat != 0.0 and r_lng != 0.0:
                if haversine_distance_km(lat, lng, r_lat, r_lng) > radius_km:
                    continue

            responses.append(
                _build_pickup_response(
                    req,
                    lat=r_lat,
                    lng=r_lng,
                    collector_lat=lat,
                    collector_lng=lng,
                )
            )
        return responses

    stmt = (
        select(PickupRequest)
        .where(*base_filters)
        .order_by(PickupRequest.created_at.desc())
        .limit(100)
    )
    result = await db.execute(stmt)
    pickups = result.scalars().all()
    if lat is not None and lng is not None:
        radius_km = radius_meters / 1000.0
        filtered: list[PickupResponseSchema] = []
        for req in pickups:
            r_lat, r_lng = _extract_lat_lng(req.location)
            if haversine_distance_km(lat, lng, r_lat, r_lng) <= radius_km:
                filtered.append(_to_response_dto(req, collector_lat=lat, collector_lng=lng))
        return filtered
    return [_to_response_dto(req) for req in pickups]


@router.get(
    "/nearby",
    response_model=list[PickupResponseSchema],
    summary="Get nearby pickup requests for collectors",
)
async def get_nearby_pickups(
    lat: float = Query(..., ge=-90.0, le=90.0, description="Collector current latitude"),
    lng: float = Query(..., ge=-180.0, le=180.0, description="Collector current longitude"),
    radius_meters: float = Query(2500.0, gt=0, description="Spatial search radius in meters"),
    db: Annotated[AsyncSession, Depends(get_db)] = None,
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> list[PickupResponseSchema]:
    """Finds open pickup requests within radius_meters (default 2.5 km)."""
    responses = await list_open_pickups(db=db, lat=lat, lng=lng, radius_meters=radius_meters)
    responses.sort(key=lambda x: x.estimated_distance_km or 999.0)
    return responses


@router.post(
    "/{request_id}/accept",
    response_model=PickupResponseSchema,
    summary="Accept a pickup request (Atomically locks row)",
)
async def accept_pickup(
    request_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> PickupResponseSchema:
    """Collector accepts a pickup request, locking the record."""
    req_uuid: uuid.UUID | None = None
    try:
        req_uuid = uuid.UUID(request_id)
    except ValueError:
        pass

    if req_uuid:
        stmt = select(PickupRequest).where(PickupRequest.id == req_uuid).with_for_update()
    else:
        stmt = select(PickupRequest).where(PickupRequest.public_code == request_id.strip().upper()).with_for_update()

    result = await db.execute(stmt)
    pickup = result.scalar_one_or_none()

    if not pickup:
        raise NotFoundError("PickupRequest", request_id)

    if pickup.status not in (PickupStatus.CREATED, PickupStatus.DISPATCHED):
        raise ConflictError(f"Cannot accept request with status '{pickup.status.value}'. Already taken or resolved.")

    pickup.status = PickupStatus.ACCEPTED
    if current_user:
        pickup.assigned_collector_id = current_user.id
    pickup.updated_at = datetime.now(UTC)

    await db.commit()
    await db.refresh(pickup)

    return _to_response_dto(pickup)


@router.post(
    "/{request_id}/decline",
    summary="Collector declines a pickup request locally without blocking other collectors",
)
async def decline_pickup(
    request_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> dict[str, str]:
    return {"status": "declined", "request_id": request_id}


@router.post(
    "/{request_id}/arrived",
    response_model=PickupResponseSchema,
    summary="Mark collector arrival at citizen doorstep",
)
async def mark_arrived(
    request_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> PickupResponseSchema:
    """Updates status to ARRIVED when collector reaches destination."""
    req_uuid: uuid.UUID | None = None
    try:
        req_uuid = uuid.UUID(request_id)
    except ValueError:
        pass

    if req_uuid:
        stmt = select(PickupRequest).where(PickupRequest.id == req_uuid)
    else:
        stmt = select(PickupRequest).where(PickupRequest.public_code == request_id.strip().upper())

    result = await db.execute(stmt)
    pickup = result.scalar_one_or_none()

    if not pickup:
        raise NotFoundError("PickupRequest", request_id)

    pickup.status = PickupStatus.ARRIVED
    pickup.updated_at = datetime.now(UTC)

    await db.commit()
    await db.refresh(pickup)

    return _to_response_dto(pickup)


@router.post(
    "/{request_id}/decline",
    summary="Collector declines a pickup request locally without blocking other collectors",
)
async def decline_pickup(
    request_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> dict[str, str]:
    return {"status": "declined", "request_id": request_id}


@router.post(
    "/{request_id}/complete",
    response_model=PickupResponseSchema,
    summary="Mark pickup completed after offline lot handover",
)
async def complete_pickup(
    request_id: str,
    payload: PickupCompleteSchema,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> PickupResponseSchema:
    """Transitions status to COMPLETED and optionally links lot ID."""
    req_uuid: uuid.UUID | None = None
    try:
        req_uuid = uuid.UUID(request_id)
    except ValueError:
        pass

    if req_uuid:
        stmt = select(PickupRequest).where(PickupRequest.id == req_uuid)
    else:
        stmt = select(PickupRequest).where(PickupRequest.public_code == request_id.strip().upper())

    result = await db.execute(stmt)
    pickup = result.scalar_one_or_none()

    if not pickup:
        raise NotFoundError("PickupRequest", request_id)

    pickup.status = PickupStatus.COMPLETED
    pickup.updated_at = datetime.now(UTC)

    await db.commit()
    await db.refresh(pickup)

    return _to_response_dto(pickup)


@router.post(
    "/{request_id}/decline",
    summary="Collector declines a pickup request locally without blocking other collectors",
)
async def decline_pickup(
    request_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> dict[str, str]:
    return {"status": "declined", "request_id": request_id}


@router.get(
    "/{request_id}",
    response_model=PickupResponseSchema,
    summary="Get pickup request details",
)
async def get_pickup_details(
    request_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
) -> PickupResponseSchema:
    req_uuid: uuid.UUID | None = None
    try:
        req_uuid = uuid.UUID(request_id)
    except ValueError:
        pass

    if req_uuid:
        stmt = select(PickupRequest).where(PickupRequest.id == req_uuid)
    else:
        stmt = select(PickupRequest).where(PickupRequest.public_code == request_id.strip().upper())

    result = await db.execute(stmt)
    pickup = result.scalar_one_or_none()

    if not pickup:
        raise NotFoundError("PickupRequest", request_id)

    return _to_response_dto(pickup)