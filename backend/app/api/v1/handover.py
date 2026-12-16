"""Handover API router for QR generation, recycler confirmation, and downstream EPR tracking."""

from typing import Annotated, Any

from fastapi import APIRouter, Depends, status
from pydantic import AliasChoices, BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, get_db, get_optional_current_user, require_role
from app.core.errors import BadRequestError, ForbiddenError
from app.models.schema import User, UserRole
from app.schemas.handover import (
    DownstreamStatusResponse,
    DownstreamStatusUpdate,
    HandoverConfirmRequest,
    HandoverConfirmResponse,
    HandoverInitiateRequest,
    HandoverInitiateResponse,
    HandoverVerificationResponse,
)
from app.services.handover_service import HandoverService

router = APIRouter(prefix="/handover", tags=["Handover & Traceability"])


class CollectorHandoverSyncPayload(BaseModel):
    lot_id: str
    short_code: str = Field(
        ...,
        validation_alias=AliasChoices("short_code", "handover_ref_no"),
        min_length=4,
        max_length=16,
    )
    recycler_id: str | None = None
    collector_id: str | None = None
    category: str = "PCB"
    weight_kg: float = Field(default=1.0, gt=0)
    quoted_price: float = Field(default=0.0, ge=0)
    gps_lat: float = 19.0760
    gps_lng: float = 72.8777
    photo_hashes: list[str] = Field(default_factory=list)
    timestamp: str | None = None
    qr_payload: str | None = None
    signature: str | None = None


@router.get(
    "/lookup/{handover_ref_no}",
    response_model=HandoverVerificationResponse,
    summary="Lookup handover record by 6-character short code",
)
async def lookup_handover(
    handover_ref_no: str,
    db: Annotated[AsyncSession, Depends(get_db)],
):
    return await HandoverService.verify_handover_public(
        handover_ref_no=handover_ref_no.strip().upper(),
        db=db,
    )


@router.post(
    "",
    status_code=status.HTTP_201_CREATED,
    summary="Push collector-initiated handover record with 6-character short code",
)
async def sync_collector_handover(
    data: CollectorHandoverSyncPayload,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
) -> dict[str, Any]:
    from datetime import UTC, datetime
    import hashlib
    import json
    from geoalchemy2.elements import WKTElement
    from sqlalchemy import select
    from app.models.schema import (
        Collector,
        DownstreamStatus,
        PreferredLanguage,
        Traceability,
        Transaction,
        TransactionStatus,
    )

    effective_collector_id = (
        (current_user.collector_id if current_user and current_user.collector_id else None)
        or data.collector_id
    )
    if not effective_collector_id:
        from app.core.errors import BadRequestError

        raise BadRequestError(
            "collector_id is required: authenticate as a collector or supply a valid collector_id."
        )
    col_res = await db.execute(
        select(Collector).where(Collector.collector_id == effective_collector_id)
    )
    if col_res.scalar_one_or_none() is None:
        db.add(
            Collector(
                collector_id=effective_collector_id,
                preferred_language=PreferredLanguage.MR,
                operating_area="Maharashtra",
            )
        )
        await db.flush()

    clean_code = data.short_code.strip().upper()
    now_utc = datetime.now(UTC)
    pt = WKTElement(f"POINT({data.gps_lng} {data.gps_lat})", srid=4326)

    tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == data.lot_id))
    tx = tx_res.scalar_one_or_none()
    if tx:
        tx.transaction_status = TransactionStatus.HANDOVER_PENDING
        tx.weight_kg = data.weight_kg
        if data.recycler_id:
            tx.recycler_id = data.recycler_id
        if data.quoted_price > 0:
            tx.quoted_price = data.quoted_price
            tx.final_price = data.quoted_price
    else:
        db.add(
            Transaction(
                lot_id=data.lot_id,
                collector_id=effective_collector_id,
                recycler_id=data.recycler_id,
                category=data.category,
                weight_kg=data.weight_kg,
                quoted_price=data.quoted_price,
                final_price=data.quoted_price,
                collection_location=pt,
                transaction_status=TransactionStatus.HANDOVER_PENDING,
                created_at=now_utc,
            )
        )
        await db.flush()

    qr_str = data.qr_payload
    if not qr_str:
        payload_dict: dict[str, Any] = {
            "lot_id": data.lot_id,
            "handover_ref_no": clean_code,
            "weight_kg": round(data.weight_kg, 2),
            "gps_lat": round(data.gps_lat, 6),
            "gps_lng": round(data.gps_lng, 6),
            "timestamp": data.timestamp or now_utc.isoformat(),
            "recycler_id": data.recycler_id,
        }
        payload_dict["signature"] = data.signature or HandoverService.sign_payload(payload_dict)
        qr_str = json.dumps(payload_dict, separators=(",", ":"))

    trace_res = await db.execute(select(Traceability).where(Traceability.lot_id == data.lot_id))
    trace = trace_res.scalar_one_or_none()
    if trace:
        trace.handover_ref_no = clean_code
        trace.qr_payload = qr_str
        trace.weight_kg = data.weight_kg
    else:
        rec_hash = hashlib.sha256(f"{qr_str}:{'0' * 64}".encode()).hexdigest()
        db.add(
            Traceability(
                lot_id=data.lot_id,
                photo_hashes=data.photo_hashes,
                weight_kg=data.weight_kg,
                timestamp=now_utc,
                gps_lat=data.gps_lat,
                gps_lng=data.gps_lng,
                location=pt,
                handover_ref_no=clean_code,
                qr_payload=qr_str,
                recycler_confirmation=False,
                downstream_status=DownstreamStatus.RECEIVED,
                record_hash=rec_hash,
                prev_hash="0" * 64,
                created_at=now_utc,
            )
        )

    await db.commit()
    return {
        "status": "synced",
        "lot_id": data.lot_id,
        "handover_ref_no": clean_code,
        "recycler_id": data.recycler_id,
    }


@router.post(
    "/initiate",
    response_model=HandoverInitiateResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Initiate verifiable handover and generate signed QR payload",
    dependencies=[Depends(require_role(["collector", "admin"]))],
)
async def initiate_handover(
    data: HandoverInitiateRequest,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    """Collector initiates handover, producing a unique 6-character short code

    and a tamper-evident HMAC-SHA256 signed QR payload.
    """
    return await HandoverService.initiate_handover(
        data=data,
        db=db,
        collector_id=current_user.id,
    )


@router.post(
    "/confirm",
    response_model=HandoverConfirmResponse,
    summary="Recycler confirms physical handover via QR scan or short code",
    dependencies=[Depends(require_role(["recycler", "admin"]))],
)
async def confirm_handover(
    data: HandoverConfirmRequest,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    """Recycler confirms physical handover by scanning the signed QR code or entering the 6-character code.

    Enforces weight mismatch tolerance (10%) and appends to the immutable hash chain.
    """
    # Strict scoping: recycler can only confirm handovers for their own recycler ID
    if current_user.role.value == "recycler":
        if not current_user.recycler_id:
            from app.core.errors import ForbiddenError

            raise ForbiddenError("Recycler account is missing an assigned recycler_id.")
        effective_recycler_id = current_user.recycler_id
    else:
        effective_recycler_id = current_user.recycler_id or data.recycler_id
    return await HandoverService.confirm_handover(
        data=data,
        db=db,
        recycler_id=effective_recycler_id,
    )


@router.post(
    "/{lot_id}/downstream",
    response_model=DownstreamStatusResponse,
    summary="Update EPR downstream processing lifecycle stage",
    dependencies=[Depends(require_role(["recycler", "admin"]))],
)
async def update_downstream_status(
    lot_id: str,
    data: DownstreamStatusUpdate,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    """Updates downstream lifecycle progress (received -> dismantled -> processed -> certificate_issued)."""
    # Strict scoping: recycler can only update their own lots
    if current_user.recycler_id and current_user.role.value == "recycler":
        # Verify the lot belongs to this recycler
        from app.models.schema import Transaction
        from sqlalchemy import select

        tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == lot_id))
        tx = tx_res.scalar_one_or_none()
        if not tx or tx.recycler_id != current_user.recycler_id:
            from app.core.errors import ForbiddenError

            raise ForbiddenError("You can only update downstream status for your own lots.")
    return await HandoverService.update_downstream_status(
        lot_id=lot_id,
        status_str=data.status,
        db=db,
        recycler_id=current_user.recycler_id if current_user.role.value == "recycler" else None,
        recovered_fractions=data.recovered_fractions,
    )


@router.post(
    "/{lot_id}/collector-confirm",
    summary="Collector confirms handover verification & payment received (Double Confirmed)",
    dependencies=[Depends(require_role(["collector", "admin"]))],
)
async def collector_confirm_handover(
    lot_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    from sqlalchemy import select

    from app.models.schema import Transaction

    tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == lot_id))
    tx = tx_res.scalar_one_or_none()
    if not tx:
        from app.core.errors import NotFoundError

        raise NotFoundError("Transaction", lot_id)

    if current_user.role == UserRole.COLLECTOR and tx.collector_id != current_user.collector_id:
        raise ForbiddenError("You can only confirm handovers for your own lots.")

    return await HandoverService.collector_confirm_handover(lot_id=lot_id, db=db)
