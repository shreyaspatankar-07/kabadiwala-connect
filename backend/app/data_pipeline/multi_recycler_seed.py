"""Idempotent seed for the three authorized multi-recycler demo accounts.

These three recyclers (REC-A / REC-B / REC-C) back the portal demo logins and
the collector's recycler-selection flow. The seed is safe to run repeatedly:
existing rows are updated in place, missing rows are inserted.

Run: ``py -3.11 -m app.data_pipeline.multi_recycler_seed``
"""

from __future__ import annotations

import asyncio
from datetime import date
from typing import Any

from geoalchemy2.elements import WKTElement
from sqlalchemy import delete, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.schema import (
    AuthorizationBody,
    AuthorizationStatus,
    Recycler,
    Transaction,
)

MULTI_RECYCLERS: list[dict[str, Any]] = [
    {
        "id": "REC-A",
        "name": "Authorized Recycler A",
        "materials_accepted": ["PCB", "Cables", "LCD", "Motors_Magnets"],
        "authorization_number": "MPCB/EPR/2024/REC-A01",
        "phone": "+91-98200-10001",
        "email": "recycler-a@kabadiwaconnect.xyz",
        "lat": 20.9320,
        "lng": 77.7523,
        "district": "Amravati",
        "offered_rates": {
            "PCB": 420.0,
            "Cables": 310.0,
            "LCD": 95.0,
            "Motors_Magnets": 190.0,
        },
    },
    {
        "id": "REC-B",
        "name": "Authorized Recycler B",
        "materials_accepted": ["Batteries", "Motors_Magnets", "Cables"],
        "authorization_number": "MPCB/EPR/2024/REC-B02",
        "phone": "+91-98200-10002",
        "email": "recycler-b@kabadiwaconnect.xyz",
        "lat": 18.5204,
        "lng": 73.8567,
        "district": "Pune",
        "offered_rates": {
            "Batteries": 120.0,
            "Motors_Magnets": 175.0,
            "Cables": 295.0,
        },
    },
    {
        "id": "REC-C",
        "name": "Authorized Recycler C",
        "materials_accepted": ["PCB", "CRT", "Mixed_Plastics", "Other"],
        "authorization_number": "MPCB/EPR/2024/REC-C03",
        "phone": "+91-98200-10003",
        "email": "recycler-c@kabadiwaconnect.xyz",
        "lat": 19.0760,
        "lng": 72.8777,
        "district": "Mumbai",
        "offered_rates": {
            "PCB": 400.0,
            "CRT": 45.0,
            "Mixed_Plastics": 35.0,
            "Other": 80.0,
        },
    },
]

ACTIVE_RECYCLER_IDS = tuple(r["id"] for r in MULTI_RECYCLERS)


async def seed_multi_recyclers(db: AsyncSession, commit: bool = True) -> int:
    """Insert or update REC-A/B/C and remove any legacy demo recyclers."""
    await db.execute(
        update(Transaction)
        .where(Transaction.recycler_id.is_not(None), Transaction.recycler_id.notin_(ACTIVE_RECYCLER_IDS))
        .values(recycler_id=None)
    )
    await db.execute(delete(Recycler).where(Recycler.id.notin_(ACTIVE_RECYCLER_IDS)))

    seeded = 0
    for data in MULTI_RECYCLERS:
        existing = await db.get(Recycler, data["id"])
        point = WKTElement(f"POINT({data['lng']} {data['lat']})", srid=4326)
        if existing is None:
            existing = Recycler(
                id=data["id"],
                name=data["name"],
                facility_location=point,
                materials_accepted=list(data["materials_accepted"]),
                authorization_number=data["authorization_number"],
                authorization_body=AuthorizationBody.SPCB,
                authorization_status=AuthorizationStatus.VERIFIED,
                authorization_valid_till=date(2028, 12, 31),
                phone=data["phone"],
                offered_rates=dict(data["offered_rates"]),
                pickup_available=True,
                pickup_radius_km=35.0,
                service_area={"districts": [data["district"]]},
                rating=4.5,
            )
            db.add(existing)
        else:
            existing.name = data["name"]
            existing.facility_location = point
            existing.materials_accepted = list(data["materials_accepted"])
            existing.authorization_number = data["authorization_number"]
            existing.authorization_status = AuthorizationStatus.VERIFIED
            existing.phone = data["phone"]
            existing.offered_rates = dict(data["offered_rates"])
            existing.pickup_available = True
            existing.service_area = {"districts": [data["district"]]}
        seeded += 1
    if commit:
        await db.commit()
    return seeded


async def _main() -> None:
    from app.core.database import AsyncSessionLocal

    async with AsyncSessionLocal() as session:
        count = await seed_multi_recyclers(session)
        print(f"[MULTI-RECYCLER SEED] Seeded/updated {count} recyclers (REC-A, REC-B, REC-C).")


if __name__ == "__main__":
    asyncio.run(_main())
