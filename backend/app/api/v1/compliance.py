"""Compliance & Audits API router with strict recycler_id scoping."""

from datetime import UTC, datetime
from typing import Annotated, Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, get_db, require_role
from app.core.errors import ForbiddenError
from app.models.schema import Transaction, User
from app.models.system_config import SystemConfig

router = APIRouter(prefix="/compliance", tags=["Compliance & Audits"])


class ComplianceUpdatePayload(BaseModel):
    consented_capacity_mt: float | None = Field(default=None, gt=0)
    form_v: dict[str, Any] | None = None
    epr_recovery: dict[str, Any] | None = None
    hazardous_manifests: list[dict[str, Any]] | None = None
    pollution_monitoring: dict[str, Any] | None = None
    safety_fire: dict[str, Any] | None = None
    itad_destruction: list[dict[str, Any]] | None = None


def _default_compliance_state(recycler_id: str) -> dict[str, Any]:
    return {
        "consented_capacity_mt": 250.0,
        "form_v": {
            "financial_year": "2025-26",
            "due_date": "2026-09-30",
            "submitted": False,
            "water_consumption_kl_day": 1.8,
            "power_consumption_kwh": 4200.0,
            "notes": "",
        },
        "epr_recovery": {
            "monthly_electricity_kwh": 4200.0,
            "target_recovery_pct": 85.0,
            "battery_rules_compliant": True,
        },
        "hazardous_manifests": [
            {
                "manifest_id": f"F10-{recycler_id}-001",
                "lot_id": "KC-MH-2609-C71E",
                "waste_type": "Lead-Acid SLA / Electrolyte Residue",
                "quantity_kg": 24.0,
                "tsdf_facility": "Mumbai Waste Management Ltd (Taloja TSDF)",
                "disposal_status": "manifest_issued",
                "date": "2026-09-25",
            }
        ],
        "pollution_monitoring": {
            "cto_number": f"MPCB/CTO/2025/{recycler_id}",
            "cto_valid_till": "2027-08-31",
            "stack_emission_report": "NABL_Stack_Q3_2026.pdf",
            "aaq_report": "NABL_AAQ_Q3_2026.pdf",
            "etp_report": "",
        },
        "safety_fire": {
            "fire_noc_number": f"MIDC/FIRE/NOC/{recycler_id}-2026",
            "fire_noc_valid_till": "2027-03-31",
            "checklist": {
                "ppe_gloves_masks": True,
                "machine_guarding": True,
                "fume_extraction": True,
                "eyewash_station": False,
                "fire_extinguishers": True,
            },
        },
        "itad_destruction": [
            {
                "certificate_id": f"ITAD-{recycler_id}-001",
                "lot_id": "KC-MH-2609-A48F",
                "drive_serial": "WD-WCAV5D981234",
                "media_type": "Enterprise SATA HDD / SSD",
                "sanitization_method": "NIST SP 800-88 Purge + Physical Shred",
                "destroyed_at": "2026-09-25T15:30:00Z",
                "verified_by": recycler_id,
            }
        ],
    }


def _assert_recycler_scope(current_user: User, recycler_id: str) -> None:
    if current_user.role.value == "recycler":
        if not current_user.recycler_id or current_user.recycler_id != recycler_id:
            raise ForbiddenError("You can only access compliance & audit records for your own recycler ID.")


async def _compute_live_totals(recycler_id: str, db: AsyncSession) -> tuple[float, dict[str, float]]:
    tx_res = await db.execute(
        select(Transaction).where(
            Transaction.recycler_id == recycler_id,
            Transaction.recycler_confirmed.is_(True),
        )
    )
    txs = tx_res.scalars().all()
    verified_intake_kg = sum(float(t.weight_kg or 0) for t in txs)

    cfg_res = await db.execute(
        select(SystemConfig).where(SystemConfig.key.like("recovered_fractions:%"))
    )
    configs = cfg_res.scalars().all()
    totals = {
        "copper_kg": 0.0,
        "iron_kg": 0.0,
        "aluminium_kg": 0.0,
        "precious_metals_g": 0.0,
        "hazardous_residue_kg": 0.0,
    }
    for c in configs:
        val = c.value or {}
        if val.get("recycler_id") == recycler_id:
            for k in totals:
                totals[k] += float(val.get(k, 0.0) or 0.0)

    return round(verified_intake_kg, 2), {k: round(v, 2) for k, v in totals.items()}


def _compute_readiness(state: dict[str, Any]) -> int:
    checks: list[bool] = [
        bool(state.get("form_v", {}).get("submitted")),
        bool(state.get("epr_recovery", {}).get("battery_rules_compliant")),
        len(state.get("hazardous_manifests", [])) > 0,
        bool(state.get("pollution_monitoring", {}).get("cto_number"))
        and bool(state.get("pollution_monitoring", {}).get("stack_emission_report")),
        bool(state.get("safety_fire", {}).get("fire_noc_number")),
        len(state.get("itad_destruction", [])) > 0,
    ]
    checklist = state.get("safety_fire", {}).get("checklist", {})
    if checklist:
        checks.extend(bool(v) for v in checklist.values())
    passed = sum(1 for c in checks if c)
    return round((passed / max(len(checks), 1)) * 100)


@router.get(
    "/{recycler_id}",
    dependencies=[Depends(require_role(["recycler", "admin"]))],
    summary="Get compliance & audit state for a recycler",
)
async def get_compliance_audit(
    recycler_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    _assert_recycler_scope(current_user, recycler_id)

    cfg_key = f"compliance_audit:{recycler_id}"
    res = await db.execute(select(SystemConfig).where(SystemConfig.key == cfg_key))
    cfg = res.scalar_one_or_none()
    state = _default_compliance_state(recycler_id)
    if cfg and isinstance(cfg.value, dict):
        for k, v in cfg.value.items():
            state[k] = v

    verified_intake_kg, recovered_totals = await _compute_live_totals(recycler_id, db)
    consented_mt = float(state.get("consented_capacity_mt") or 250.0)
    # Show baseline 14.8 MT if no live confirmed lots yet, or actual intake in MT when present
    utilized_mt = round(verified_intake_kg / 1000.0, 2) if verified_intake_kg > 0 else 14.8

    return {
        "recycler_id": recycler_id,
        "readiness_percent": _compute_readiness(state),
        "consented_capacity_mt": consented_mt,
        "utilized_capacity_mt": utilized_mt,
        "next_deadline": state.get("form_v", {}).get("due_date") or "2026-09-30",
        "verified_intake_kg": verified_intake_kg,
        "recovered_totals": recovered_totals,
        **state,
        "updated_at": datetime.now(UTC).isoformat(),
    }


@router.put(
    "/{recycler_id}",
    dependencies=[Depends(require_role(["recycler", "admin"]))],
    summary="Update compliance & audit sections for a recycler",
)
async def update_compliance_audit(
    recycler_id: str,
    payload: ComplianceUpdatePayload,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    _assert_recycler_scope(current_user, recycler_id)

    cfg_key = f"compliance_audit:{recycler_id}"
    res = await db.execute(select(SystemConfig).where(SystemConfig.key == cfg_key))
    cfg = res.scalar_one_or_none()
    state = _default_compliance_state(recycler_id)
    if cfg and isinstance(cfg.value, dict):
        state.update(cfg.value)

    updates = payload.model_dump(exclude_none=True)
    for k, v in updates.items():
        state[k] = v

    if cfg:
        cfg.value = state
    else:
        db.add(
            SystemConfig(
                key=cfg_key,
                value=state,
                description=f"Compliance & audit records for {recycler_id}",
            )
        )
    await db.commit()

    return await get_compliance_audit(recycler_id=recycler_id, db=db, current_user=current_user)


@router.get(
    "/{recycler_id}/downstream-fractions",
    dependencies=[Depends(require_role(["recycler", "admin"]))],
    summary="List saved recovered metal fractions for a recycler's lots",
)
async def get_downstream_fractions(
    recycler_id: str,
    db: Annotated[AsyncSession, Depends(get_db)],
    current_user: Annotated[User, Depends(get_current_user)],
):
    _assert_recycler_scope(current_user, recycler_id)
    cfg_res = await db.execute(
        select(SystemConfig).where(SystemConfig.key.like("recovered_fractions:%"))
    )
    items: dict[str, Any] = {}
    for c in cfg_res.scalars().all():
        val = c.value or {}
        if val.get("recycler_id") == recycler_id and val.get("lot_id"):
            items[str(val["lot_id"])] = val
    return {"recycler_id": recycler_id, "fractions": items}
