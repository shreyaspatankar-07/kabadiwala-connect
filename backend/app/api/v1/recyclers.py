"""Recyclers API router with admin approval workflow."""

from typing import Annotated

from fastapi import APIRouter, Depends, Query, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, get_db, require_role
from app.core.errors import ForbiddenError
from app.models.schema import User
from app.schemas.recyclers import (
    RecyclerCreate,
    RecyclerNearbyResponse,
    RecyclerRateCardResponse,
    RecyclerResponse,
    RecyclerUpdate,
)
from app.services.recyclers_service import RecyclersService

router = APIRouter(prefix="/recyclers", tags=["Recyclers"])


@router.get(
    "/nearby",
    response_model=list[RecyclerNearbyResponse],
    summary="Find authorized recyclers nearby",
)
async def get_nearby_recyclers(
    lat: Annotated[float, Query(ge=-90.0, le=90.0, description="Collector latitude")],
    lng: Annotated[float, Query(ge=-180.0, le=180.0, description="Collector longitude")],
    db: Annotated[AsyncSession, Depends(get_db)],
    radius_km: Annotated[float, Query(gt=0, description="Search radius in kilometers")] = 25.0,
    category: Annotated[str | None, Query(description="Filter by accepted material category")] = None,
):
    return await RecyclersService.get_nearby_recyclers(lat=lat, lng=lng, radius_km=radius_km, category=category, db=db)


@router.get("", response_model=list[RecyclerResponse], summary="List authorized recyclers")
async def list_recyclers(
    db: Annotated[AsyncSession, Depends(get_db)],
    status: Annotated[str | None, Query(description="Filter by authorization status")] = None,
    category: Annotated[str | None, Query(description="Filter by accepted category")] = None,
):
    return await RecyclersService.list_recyclers(db, status=status, category=category)


@router.get(
    "/me/rate-card",
    response_model=RecyclerRateCardResponse,
    dependencies=[Depends(require_role(["recycler", "admin"]))],
    summary="Get the authenticated recycler's live rate card",
)
async def get_my_rate_card(
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    if not current_user.recycler_id:
        raise ForbiddenError("Account is not linked to a recycler facility.")
    r = await RecyclersService.get_recycler(current_user.recycler_id, db)
    return RecyclerRateCardResponse(
        recycler_id=r.id,
        recycler_name=r.name,
        authorization_number=r.authorization_number,
        authorization_valid_till=r.authorization_valid_till,
        materials_accepted=r.materials_accepted,
        service_area=r.service_area,
        offered_rates={k: float(v) for k, v in (r.offered_rates or {}).items()},
        updated_at=r.updated_at,
    )


@router.put(
    "/me",
    response_model=RecyclerResponse,
    dependencies=[Depends(require_role(["recycler", "admin"]))],
    summary="Update the authenticated recycler's profile & rate card",
)
async def update_my_recycler_profile(
    data: RecyclerUpdate,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    if not current_user.recycler_id:
        raise ForbiddenError("Account is not linked to a recycler facility.")
    return await RecyclersService.update_recycler(current_user.recycler_id, data, db)


@router.get(
    "/{recycler_id}/rate-card",
    response_model=RecyclerRateCardResponse,
    dependencies=[Depends(require_role(["recycler", "admin"]))],
    summary="Get a recycler's live rate card (strictly scoped for recycler role)",
)
async def get_recycler_rate_card(
    recycler_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    if current_user.role.value == "recycler" and current_user.recycler_id != recycler_id:
        raise ForbiddenError("You can only view your own recycler rate card.")
    r = await RecyclersService.get_recycler(recycler_id, db)
    return RecyclerRateCardResponse(
        recycler_id=r.id,
        recycler_name=r.name,
        authorization_number=r.authorization_number,
        authorization_valid_till=r.authorization_valid_till,
        materials_accepted=r.materials_accepted,
        service_area=r.service_area,
        offered_rates={k: float(v) for k, v in (r.offered_rates or {}).items()},
        updated_at=r.updated_at,
    )


@router.put(
    "/{recycler_id}/rate-card",
    response_model=RecyclerResponse,
    dependencies=[Depends(require_role(["recycler", "admin"]))],
    summary="Update a recycler's live rate card",
)
async def update_recycler_rate_card(
    recycler_id: str,
    data: RecyclerUpdate,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    if current_user.role.value == "recycler" and current_user.recycler_id != recycler_id:
        raise ForbiddenError("You can only update your own recycler rate card.")
    return await RecyclersService.update_recycler(recycler_id, data, db)


@router.get("/{recycler_id}", response_model=RecyclerResponse, summary="Get recycler by ID")
async def get_recycler(
    recycler_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
):
    return await RecyclersService.get_recycler(recycler_id, db)


@router.post(
    "",
    response_model=RecyclerResponse,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_role(["admin", "recycler"]))],
    summary="Register a new recycler facility",
)
async def create_recycler(
    data: RecyclerCreate,
    db: Annotated[AsyncSession, Depends(get_db)],
):
    return await RecyclersService.create_recycler(data, db)


@router.put(
    "/me",
    response_model=RecyclerResponse,
    dependencies=[Depends(require_role(["admin", "recycler"]))],
    summary="Update authenticated recycler profile & rate card",
)
async def update_my_recycler_profile(
    data: RecyclerUpdate,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    if not current_user.recycler_id:
        raise ForbiddenError("Account is not linked to a recycler facility.")
    return await RecyclersService.update_recycler(current_user.recycler_id, data, db)


@router.put(
    "/{recycler_id}/rate-card",
    response_model=RecyclerResponse,
    dependencies=[Depends(require_role(["admin", "recycler"]))],
    summary="Update recycler rate card & accepted materials",
)
@router.put(
    "/{recycler_id}",
    response_model=RecyclerResponse,
    dependencies=[Depends(require_role(["admin", "recycler"]))],
    summary="Update recycler details",
)
async def update_recycler(
    recycler_id: str,
    data: RecyclerUpdate,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    if current_user.role.value == "recycler" and current_user.recycler_id != recycler_id:
        raise ForbiddenError("You can only update your own recycler profile.")
    return await RecyclersService.update_recycler(recycler_id, data, db)


@router.post(
    "/{recycler_id}/verify",
    response_model=RecyclerResponse,
    dependencies=[Depends(require_role(["admin"]))],
    summary="Admin approves & verifies recycler authorization",
)
async def verify_recycler(
    recycler_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
):
    return await RecyclersService.update_verification_status(recycler_id, "verified", db)


@router.post(
    "/{recycler_id}/suspend",
    response_model=RecyclerResponse,
    dependencies=[Depends(require_role(["admin"]))],
    summary="Admin suspends recycler authorization",
)
async def suspend_recycler(
    recycler_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
):
    return await RecyclersService.update_verification_status(recycler_id, "suspended", db)


@router.post(
    "/jobs/audit-expired",
    summary="Audit job: auto-flag recyclers with expired EPR authorization",
    dependencies=[Depends(require_role(["admin"]))],
)
async def audit_expired_authorizations(db: Annotated[AsyncSession, Depends(get_db)]):
    count = await RecyclersService.check_expired_authorizations(db)
    return {"status": "audit_complete", "expired_records_flagged": count}
