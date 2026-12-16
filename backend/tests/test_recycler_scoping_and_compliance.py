"""Tests for strict recycler_id scoping, rate-card endpoints, recovered fractions, and compliance."""

from datetime import UTC, date, datetime

import pytest
from geoalchemy2.elements import WKTElement
from httpx import ASGITransport, AsyncClient
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_db
from app.core.security import create_access_token
from app.main import app
from app.models.schema import (
    AuthorizationBody,
    AuthorizationStatus,
    Collector,
    DownstreamStatus,
    PreferredLanguage,
    Recycler,
    Traceability,
    Transaction,
    TransactionStatus,
    User,
    UserRole,
)


@pytest.mark.asyncio
async def test_recycler_scoping_lots_rate_card_and_compliance(db_session: AsyncSession):
    # Seed collectors, recyclers REC-A and REC-B, users, and a lot assigned to REC-B
    db_session.add(
        Collector(
            collector_id="KC-C-TEST1",
            phone="+919999900001",
            preferred_language=PreferredLanguage.MR,
            operating_area="Mumbai Suburban",
        )
    )
    db_session.add_all(
        [
            Recycler(
                id="REC-A",
                name="Recycler A",
                facility_location=WKTElement("POINT(72.87 19.07)", srid=4326),
                materials_accepted=["PCB", "Cables"],
                authorization_number="MPCB/REC-A",
                authorization_body=AuthorizationBody.SPCB,
                authorization_status=AuthorizationStatus.VERIFIED,
                authorization_valid_till=date(2027, 12, 31),
                phone="+919820011111",
                offered_rates={"PCB": 430.0, "Cables": 690.0},
                service_area={"districts": ["Mumbai"]},
            ),
            Recycler(
                id="REC-B",
                name="Recycler B",
                facility_location=WKTElement("POINT(73.85 18.52)", srid=4326),
                materials_accepted=["Batteries"],
                authorization_number="MPCB/REC-B",
                authorization_body=AuthorizationBody.SPCB,
                authorization_status=AuthorizationStatus.VERIFIED,
                authorization_valid_till=date(2027, 12, 31),
                phone="+919820022222",
                offered_rates={"Batteries": 145.0},
                service_area={"districts": ["Pune"]},
            ),
        ]
    )
    user_a = User(
        email="rec-a@test.in",
        role=UserRole.RECYCLER,
        recycler_id="REC-A",
        hashed_password="x",
        is_active=True,
    )
    user_b = User(
        email="rec-b@test.in",
        role=UserRole.RECYCLER,
        recycler_id="REC-B",
        hashed_password="x",
        is_active=True,
    )
    db_session.add_all([user_a, user_b])
    await db_session.flush()
    db_session.add(
        Transaction(
            lot_id="KC-MH-2609-RECB1",
            collector_id="KC-C-TEST1",
            recycler_id="REC-B",
            category="Batteries",
            weight_kg=20.0,
            quoted_price=2900.0,
            final_price=2900.0,
            collection_location=WKTElement("POINT(73.85 18.52)", srid=4326),
            transaction_status=TransactionStatus.HANDED_OVER,
            collector_confirmed=True,
            recycler_confirmed=True,
        )
    )
    db_session.add(
        Traceability(
            lot_id="KC-MH-2609-RECB1",
            photo_hashes=["abc123"],
            weight_kg=20.0,
            timestamp=datetime.now(UTC),
            gps_lat=18.52,
            gps_lng=73.85,
            location=WKTElement("POINT(73.85 18.52)", srid=4326),
            handover_ref_no="H6-RECB",
            qr_payload="{}",
            recycler_confirmation=True,
            downstream_status=DownstreamStatus.RECEIVED,
            record_hash="0" * 64,
            prev_hash="0" * 64,
        )
    )
    await db_session.commit()

    async def override_db():
        yield db_session

    app.dependency_overrides[get_db] = override_db
    token_a = create_access_token(subject=str(user_a.id), role="recycler", extra_claims={"recycler_id": "REC-A"})
    token_b = create_access_token(subject=str(user_b.id), role="recycler", extra_claims={"recycler_id": "REC-B"})

    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            # 1. REC-A cannot read REC-B's lot, rate-card, or compliance
            r1 = await client.get(
                "/api/v1/lots/KC-MH-2609-RECB1",
                headers={"Authorization": f"Bearer {token_a}"},
            )
            assert r1.status_code == 403

            r2 = await client.get(
                "/api/v1/recyclers/REC-B/rate-card",
                headers={"Authorization": f"Bearer {token_a}"},
            )
            assert r2.status_code == 403

            r3 = await client.get(
                "/api/v1/compliance/REC-B",
                headers={"Authorization": f"Bearer {token_a}"},
            )
            assert r3.status_code == 403

            # 2. REC-A can read its own live rate card
            r_me = await client.get(
                "/api/v1/recyclers/me/rate-card",
                headers={"Authorization": f"Bearer {token_a}"},
            )
            assert r_me.status_code == 200
            assert r_me.json()["recycler_id"] == "REC-A"
            assert r_me.json()["offered_rates"]["PCB"] == 430.0

            # 3. REC-B can update downstream Step 3 with recovered fractions
            r_down = await client.post(
                "/api/v1/handover/KC-MH-2609-RECB1/downstream",
                headers={"Authorization": f"Bearer {token_b}"},
                json={
                    "status": "processed",
                    "recovered_fractions": {
                        "copper_kg": 2.5,
                        "iron_kg": 4.0,
                        "aluminium_kg": 1.2,
                        "precious_metals_g": 3.5,
                        "hazardous_residue_kg": 5.0,
                    },
                },
            )
            assert r_down.status_code == 200
            assert r_down.json()["recovered_fractions"]["copper_kg"] == 2.5

            # 4. REC-B compliance aggregates intake & recovered fractions and saves updates
            r_comp = await client.get(
                "/api/v1/compliance/REC-B",
                headers={"Authorization": f"Bearer {token_b}"},
            )
            assert r_comp.status_code == 200
            comp_data = r_comp.json()
            assert comp_data["verified_intake_kg"] == 20.0
            assert comp_data["recovered_totals"]["copper_kg"] == 2.5

            r_put = await client.put(
                "/api/v1/compliance/REC-B",
                headers={"Authorization": f"Bearer {token_b}"},
                json={"form_v": {"financial_year": "2025-26", "due_date": "2026-09-30", "submitted": True}},
            )
            assert r_put.status_code == 200
            assert r_put.json()["form_v"]["submitted"] is True
    finally:
        app.dependency_overrides.clear()


@pytest.mark.asyncio
async def test_seed_multi_recyclers_removes_legacy_recyclers(db_session: AsyncSession):
    from sqlalchemy import select

    from app.data_pipeline.multi_recycler_seed import seed_multi_recyclers

    db_session.add(
        Recycler(
            id="REC-SYNTH-LEGACY",
            name="JNARDDC Certified Circular Metals",
            facility_location=WKTElement("POINT(72.87 19.07)", srid=4326),
            materials_accepted=["PCB"],
            authorization_number="LEGACY/001",
            authorization_body=AuthorizationBody.CPCB,
            authorization_status=AuthorizationStatus.VERIFIED,
            authorization_valid_till=date(2027, 12, 31),
            phone="+919820000000",
        )
    )
    await db_session.commit()

    count = await seed_multi_recyclers(db_session)
    assert count == 3

    rows = (await db_session.execute(select(Recycler).order_by(Recycler.id))).scalars().all()
    assert [r.id for r in rows] == ["REC-A", "REC-B", "REC-C"]
    assert [r.name for r in rows] == [
        "Authorized Recycler A",
        "Authorized Recycler B",
        "Authorized Recycler C",
    ]


@pytest.mark.asyncio
async def test_collector_handover_sync_lookup_and_pickups_alias(db_session: AsyncSession):
    from app.data_pipeline.multi_recycler_seed import seed_multi_recyclers

    await seed_multi_recyclers(db_session)
    user_a = User(
        email="rec-a-sync@test.in",
        role=UserRole.RECYCLER,
        recycler_id="REC-A",
        hashed_password="x",
        is_active=True,
    )
    db_session.add(user_a)

    # Collector account used by the mobile push paths (was previously a hardcoded fallback)
    db_session.add(
        Collector(
            collector_id="KC-C-DEMO99",
            phone="+919999900099",
            preferred_language=PreferredLanguage.MR,
            operating_area="Mumbai Suburban",
        )
    )
    collector_user = User(
        phone="+919999900099",
        role=UserRole.COLLECTOR,
        collector_id="KC-C-DEMO99",
    )
    db_session.add(collector_user)
    await db_session.commit()
    await db_session.refresh(collector_user)

    async def override_db():
        yield db_session

    app.dependency_overrides[get_db] = override_db
    token_a = create_access_token(
        subject=str(user_a.id),
        role="recycler",
        extra_claims={"recycler_id": "REC-A"},
    )
    collector_token = create_access_token(
        subject=str(collector_user.id),
        role="collector",
        extra_claims={"collector_id": "KC-C-DEMO99"},
    )
    collector_headers = {"Authorization": f"Bearer {collector_token}"}

    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            # 1. Mobile collector pushes lot + handover code 3ZRAL3 for REC-A
            lot_res = await client.post(
                "/api/v1/lots",
                headers=collector_headers,
                json={
                    "lot_id": "KC-MH-2612-3ZRAL",
                    "client_lot_id": "client-uuid-3zral3",
                    "recycler_id": "REC-A",
                    "category": "PCB",
                    "weight_kg": 4.5,
                    "quoted_price": 1890.0,
                    "collection_lat": 19.076,
                    "collection_lng": 72.8777,
                },
            )
            assert lot_res.status_code == 201
            assert lot_res.json()["lot_id"] == "KC-MH-2612-3ZRAL"
            assert lot_res.json()["recycler_id"] == "REC-A"

            hnd_res = await client.post(
                "/api/v1/handover",
                headers=collector_headers,
                json={
                    "lot_id": "KC-MH-2612-3ZRAL",
                    "short_code": "3ZRAL3",
                    "recycler_id": "REC-A",
                    "collector_id": "KC-C-DEMO99",
                    "category": "PCB",
                    "weight_kg": 4.5,
                    "quoted_price": 1890.0,
                },
            )
            assert hnd_res.status_code == 201
            assert hnd_res.json()["handover_ref_no"] == "3ZRAL3"

            # 2. Both /handover/lookup/3ZRAL3 and /verify/3ZRAL3 resolve cleanly
            lookup_res = await client.get("/api/v1/handover/lookup/3ZRAL3")
            assert lookup_res.status_code == 200
            assert lookup_res.json()["lot_id"] == "KC-MH-2612-3ZRAL"

            verify_res = await client.get("/api/v1/verify/3ZRAL3")
            assert verify_res.status_code == 200
            assert verify_res.json()["is_valid"] is True

            # 3. REC-A's Matched Lots immediately contains the synced lot
            lots_a = await client.get(
                "/api/v1/lots",
                headers={"Authorization": f"Bearer {token_a}"},
            )
            assert lots_a.status_code == 200
            assert any(item["lot_id"] == "KC-MH-2612-3ZRAL" for item in lots_a.json())

            # 4. Citizen /pickups POST & GET alias works
            pk_post = await client.post(
                "/api/v1/pickups",
                json={
                    "lat": 19.076,
                    "lng": 72.8777,
                    "address": "Dadar West, Mumbai",
                    "photos": ["https://example.com/scrap.jpg"],
                    "phone": "+919820012345",
                    "otp": "123456",
                    "weight_category": "5–20 kg",
                    "preferred_time_slot": "Immediate (Next 2 Hours)",
                },
            )
            assert pk_post.status_code == 201
            pk_list = await client.get("/api/v1/pickups")
            assert pk_list.status_code == 200
            assert any(p["address_text"] == "Dadar West, Mumbai" for p in pk_list.json())
    finally:
        app.dependency_overrides.clear()


@pytest.mark.asyncio
async def test_long_collector_id_real_ref_no_and_two_way_settlement(db_session: AsyncSession):
    from app.data_pipeline.multi_recycler_seed import seed_multi_recyclers

    await seed_multi_recyclers(db_session)
    user_a = User(
        email="rec-a-settle@test.in",
        role=UserRole.RECYCLER,
        recycler_id="REC-A",
        hashed_password="x",
        is_active=True,
    )
    db_session.add(user_a)

    long_collector_id = "KC-C-6D75E97E-B530-4374-B86E-2DC9C6CDE24B"
    db_session.add(
        Collector(
            collector_id=long_collector_id,
            phone="+919999900098",
            preferred_language=PreferredLanguage.MR,
            operating_area="Mumbai Suburban",
        )
    )
    collector_user = User(
        phone="+919999900098",
        role=UserRole.COLLECTOR,
        collector_id=long_collector_id,
    )
    db_session.add(collector_user)
    await db_session.commit()
    await db_session.refresh(collector_user)

    async def override_db():
        yield db_session

    app.dependency_overrides[get_db] = override_db
    token_a = create_access_token(
        subject=str(user_a.id),
        role="recycler",
        extra_claims={"recycler_id": "REC-A"},
    )
    collector_token = create_access_token(
        subject=str(collector_user.id),
        role="collector",
        extra_claims={"collector_id": long_collector_id},
    )
    collector_headers = {"Authorization": f"Bearer {collector_token}"}

    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            lot_res = await client.post(
                "/api/v1/lots",
                headers=collector_headers,
                json={
                    "lot_id": "KC-MH-2612-5B52D",
                    "client_lot_id": "client-uuid-j9rvzl",
                    "recycler_id": "REC-A",
                    "category": "PCB",
                    "weight_kg": 10.0,
                    "quoted_price": 4200.0,
                    "collection_lat": 19.076,
                    "collection_lng": 72.8777,
                },
            )
            assert lot_res.status_code == 201

            hnd_res = await client.post(
                "/api/v1/handover",
                headers=collector_headers,
                json={
                    "lot_id": "KC-MH-2612-5B52D",
                    "short_code": "J9RVZL",
                    "recycler_id": "REC-A",
                    "collector_id": long_collector_id,
                    "category": "PCB",
                    "weight_kg": 10.0,
                    "quoted_price": 4200.0,
                },
            )
            assert hnd_res.status_code == 201

            # 1. Matched Lots returns real handover_ref_no == J9RVZL
            lots_a = await client.get(
                "/api/v1/lots",
                headers={"Authorization": f"Bearer {token_a}"},
            )
            assert lots_a.status_code == 200
            matched = [x for x in lots_a.json() if x["lot_id"] == "KC-MH-2612-5B52D"]
            assert len(matched) == 1
            assert matched[0]["handover_ref_no"] == "J9RVZL"

            # 2. Verify J9RVZL returns tamper_free
            v_res = await client.get("/api/v1/verify/J9RVZL")
            assert v_res.status_code == 200
            assert v_res.json()["integrity_status"] == "tamper_free"

            # 3. Recycler confirms handover -> recycler_confirmed=True, collector_confirmed=False
            c_res = await client.post(
                "/api/v1/handover/confirm",
                headers={"Authorization": f"Bearer {token_a}"},
                json={
                    "handover_ref_no": "J9RVZL",
                    "measured_weight_kg": 10.0,
                    "final_price": 4200.0,
                    "payment_mode": "digital_paid",
                },
            )
            assert c_res.status_code == 200

            # 4. Collector confirms payment received -> Double Confirmed
            col_res = await client.post(
                "/api/v1/handover/KC-MH-2612-5B52D/collector-confirm",
                headers=collector_headers,
            )
            assert col_res.status_code == 200
            col_data = col_res.json()
            assert col_data["collector_confirmed"] is True
            assert col_data["recycler_confirmed"] is True
            assert col_data["transaction_status"] == "confirmed"
    finally:
        app.dependency_overrides.clear()


@pytest.mark.asyncio
async def test_create_pickup_then_get_pickups_returns_created_request(db_session: AsyncSession):
    async def override_db():
        yield db_session

    app.dependency_overrides[get_db] = override_db
    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            create_res = await client.post(
                "/api/v1/pickup/create",
                json={
                    "lat": 20.9320,
                    "lng": 77.7523,
                    "address": "Rajapeth, Amravati",
                    "categories": [],
                    "photos": ["https://example.com/scrap1.jpg"],
                    "phone": "+919820055555",
                    "otp": "123456",
                    "weight_category": "5–20 kg",
                    "preferred_time_slot": "Immediate (Next 2 Hours)",
                },
            )
            assert create_res.status_code == 201
            created = create_res.json()
            assert created["status"] == "CREATED"

            list_res = await client.get(
                "/api/v1/pickups",
                params={"lat": 20.9159137, "lng": 77.7675588, "radius_meters": 50000.0},
            )
            assert list_res.status_code == 200
            items = list_res.json()
            assert len(items) == 1
            item = items[0]
            assert item["id"] == created["id"]
            assert item["public_code"] == created["public_code"]
            assert item["status"] == "CREATED"
            assert item["citizen_phone"] == "+919820055555"
            assert item["customer_name"] is None
            assert item["address_text"] == "Rajapeth, Amravati"
            assert item["photo_urls"] == ["https://example.com/scrap1.jpg"]
            assert item["weight_category"] == "5–20 kg"
            assert item["preferred_time_slot"] == "Immediate (Next 2 Hours)"
            assert item["lat"] == pytest.approx(20.9320, abs=1e-4)
            assert item["lng"] == pytest.approx(77.7523, abs=1e-4)
            assert item["distance_km"] is not None
    finally:
        app.dependency_overrides.clear()
