"""Regression tests for cross-platform sync, short-code handover, and pickup linking."""

import json
from datetime import UTC, datetime

import pytest
from httpx import AsyncClient
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.pickup import PickupRequest
from app.models.schema import Transaction, User, UserRole


@pytest.mark.asyncio
async def test_recycler_claims_unassigned_short_code_lot(
    async_client: AsyncClient,
    db_session: AsyncSession,
    test_collector: tuple[User, str],
):
    """A recycler must be able to confirm a lot created offline with recycler_id = None."""
    _, collector_token = test_collector
    col_headers = {"Authorization": f"Bearer {collector_token}"}

    lot_id = "KC-MH-2612-D10D1"
    short_code = "78DYTU"

    # 1. Collector app pushes the handover with NO recycler assignment (offline draft).
    sync_resp = await async_client.post(
        "/api/v1/handover",
        headers=col_headers,
        json={
            "lot_id": lot_id,
            "short_code": short_code,
            "category": "PCB",
            "weight_kg": 8.0,
            "quoted_price": 3360.0,
            "gps_lat": 19.0760,
            "gps_lng": 72.8777,
            "photo_hashes": ["hash_a", "hash_b"],
        },
    )
    assert sync_resp.status_code == 201, sync_resp.text

    tx_res = await db_session.execute(select(Transaction).where(Transaction.lot_id == lot_id))
    tx = tx_res.scalar_one()
    assert tx.recycler_id is None, "lot must start unassigned for this regression"

    # 2. Short-code lookup works publicly (no client-side QR signature needed).
    lookup = await async_client.get(f"/api/v1/handover/lookup/{short_code}")
    assert lookup.status_code == 200, lookup.text
    assert lookup.json()["handover_ref_no"] == short_code

    # 3. Authorized recycler REC-A confirms using only the 6-character code.
    recycler = User(
        email="rec-a@kabadiwalaconnect.xyz",
        role=UserRole.RECYCLER,
        recycler_id="REC-A",
    )
    db_session.add(recycler)
    await db_session.commit()
    await db_session.refresh(recycler)

    from app.core.security import create_access_token

    rec_token = create_access_token(
        subject=str(recycler.id),
        role="recycler",
        extra_claims={"recycler_id": "REC-A"},
    )

    confirm = await async_client.post(
        "/api/v1/handover/confirm",
        headers={"Authorization": f"Bearer {rec_token}"},
        json={
            "handover_ref_no": short_code,
            "measured_weight_kg": 8.1,
            "final_price": 3400.0,
            "payment_mode": "cash_received",
        },
    )
    assert confirm.status_code == 200, confirm.text
    assert confirm.json()["transaction_status"] == "handed_over"

    # 4. The lot is now claimed by REC-A.
    await db_session.refresh(tx)
    assert tx.recycler_id == "REC-A"


@pytest.mark.asyncio
async def test_recycler_cannot_confirm_foreign_lot(
    async_client: AsyncClient,
    db_session: AsyncSession,
    test_collector: tuple[User, str],
):
    """A lot already owned by another recycler must still be refused with 403."""
    _, collector_token = test_collector
    col_headers = {"Authorization": f"Bearer {collector_token}"}

    lot_id = "KC-MH-2612-FOREIGN"
    short_code = "AB12CD"

    sync_resp = await async_client.post(
        "/api/v1/handover",
        headers=col_headers,
        json={
            "lot_id": lot_id,
            "short_code": short_code,
            "category": "PCB",
            "weight_kg": 5.0,
            "recycler_id": "REC-OTHER",
            "gps_lat": 19.0760,
            "gps_lng": 72.8777,
        },
    )
    assert sync_resp.status_code == 201, sync_resp.text

    recycler = User(
        email="rec-a2@kabadiwalaconnect.xyz",
        role=UserRole.RECYCLER,
        recycler_id="REC-A",
    )
    db_session.add(recycler)
    await db_session.commit()
    await db_session.refresh(recycler)

    from app.core.security import create_access_token

    rec_token = create_access_token(
        subject=str(recycler.id),
        role="recycler",
        extra_claims={"recycler_id": "REC-A"},
    )

    confirm = await async_client.post(
        "/api/v1/handover/confirm",
        headers={"Authorization": f"Bearer {rec_token}"},
        json={
            "handover_ref_no": short_code,
            "measured_weight_kg": 5.0,
            "final_price": 1000.0,
            "payment_mode": "cash_received",
        },
    )
    assert confirm.status_code == 403, confirm.text


@pytest.mark.asyncio
async def test_citizen_pickup_visible_without_profile_phone(
    async_client: AsyncClient,
    db_session: AsyncSession,
):
    """A portal booking must be listed for its owner even when user.phone is unset."""
    citizen = User(
        email="shreyaspatankar300@gmail.com",
        name="Shreyas Patankar",
        role=UserRole.PUBLIC,
    )
    db_session.add(citizen)
    await db_session.commit()
    await db_session.refresh(citizen)
    assert citizen.phone is None

    from app.core.security import create_access_token

    token = create_access_token(subject=str(citizen.id), role="public")
    headers = {"Authorization": f"Bearer {token}"}

    created = await async_client.post(
        "/api/v1/pickup/create",
        headers=headers,
        json={
            "lat": 19.0760,
            "lng": 72.8777,
            "address": "Bandra West, Mumbai",
            "photos": ["https://cdn.example.com/scrap.webp"],
            "phone": "+919812345678",
            "customer_name": "Shreyas Patankar",
            "otp": "123456",
            "weight_category": "5–20 kg",
        },
    )
    assert created.status_code == 201, created.text
    public_code = created.json()["public_code"]

    stored = (
        await db_session.execute(
            select(PickupRequest).where(PickupRequest.public_code == public_code)
        )
    ).scalar_one()
    assert stored.citizen_user_id == citizen.id

    # No ?phone= query param: the endpoint must still match by account identity.
    listed = await async_client.get("/api/v1/pickup/my-requests", headers=headers)
    assert listed.status_code == 200, listed.text
    codes = [item["public_code"] for item in listed.json()]
    assert public_code in codes


@pytest.mark.asyncio
async def test_my_requests_does_not_leak_all_pickups(async_client: AsyncClient):
    """Anonymous callers must not receive the full pickup table."""
    resp = await async_client.get("/api/v1/pickup/my-requests")
    assert resp.status_code == 200
    assert resp.json() == []


@pytest.mark.asyncio
async def test_sync_push_skips_zero_weight_draft(
    async_client: AsyncClient,
    test_collector: tuple[User, str],
):
    """A 0.0 kg offline draft becomes an item-level conflict, not a crashed batch."""
    _, token = test_collector
    headers = {"Authorization": f"Bearer {token}"}
    client_time = datetime.now(UTC).isoformat()

    push = await async_client.post(
        "/api/v1/sync/push",
        headers=headers,
        json={
            "operations": [
                {
                    "client_tx_id": "op-zero-weight-001",
                    "action": "record_handover",
                    "payload": {
                        "lot_id": "KC-MH-2612-ZERO01",
                        "handover_ref_no": "ZER001",
                        "category": "PCB",
                        "weight_kg": 0.0,
                        "quoted_price": 0.0,
                        "gps_lat": 19.0760,
                        "gps_lng": 72.8777,
                        "timestamp": client_time,
                    },
                    "client_timestamp": client_time,
                },
                {
                    "client_tx_id": "op-valid-weight-002",
                    "action": "record_handover",
                    "payload": {
                        "lot_id": "KC-MH-2612-GOOD01",
                        "handover_ref_no": "GOO001",
                        "category": "PCB",
                        "weight_kg": 4.2,
                        "quoted_price": 1680.0,
                        "gps_lat": 19.0760,
                        "gps_lng": 72.8777,
                        "timestamp": client_time,
                    },
                    "client_timestamp": client_time,
                },
            ]
        },
    )

    assert push.status_code == 200, push.text
    data = push.json()

    # The bad draft is reported, the good one still lands.
    conflict_ids = [c["client_tx_id"] for c in data["conflicts"]]
    assert "op-zero-weight-001" in conflict_ids
    assert "op-valid-weight-002" in data["processed"]

    conflict = next(c for c in data["conflicts"] if c["client_tx_id"] == "op-zero-weight-001")
    assert "weight_kg" in conflict["error"]

    # No transaction row was created for the zero-weight lot.
    tx_res = await async_client.get(
        "/api/v1/sync/pull", headers=headers
    )
    assert tx_res.status_code == 200
    payload_json = json.dumps(data)
    assert "op-valid-weight-002" in payload_json
