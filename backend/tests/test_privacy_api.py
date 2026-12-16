"""Tests for Collector Privacy and Data Deletion (Right to be Forgotten)."""

import pytest
from httpx import AsyncClient


@pytest.mark.asyncio
async def test_delete_collector_data(async_client: AsyncClient, test_admin):
    """Test purging collector records across tables on the backend."""
    _, admin_token = test_admin
    headers = {"Authorization": f"Bearer {admin_token}"}
    collector_id = "KC-C-TEST-99"

    # Call DELETE endpoint (admin-only: collectors may only purge their own record)
    response = await async_client.delete(f"/api/v1/collectors/{collector_id}", headers=headers)
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "deleted"
    assert data["collector_id"] == collector_id
    assert "purged" in data["message"]


@pytest.mark.asyncio
async def test_delete_collector_data_requires_auth(async_client: AsyncClient):
    """An anonymous caller must not be able to purge collector records."""
    response = await async_client.delete("/api/v1/collectors/KC-C-TEST-99")
    assert response.status_code == 401


@pytest.mark.asyncio
async def test_delete_collector_data_rejects_other_collector(async_client: AsyncClient, test_collector):
    """A collector may only purge their own record, not another collector's."""
    _, collector_token = test_collector
    headers = {"Authorization": f"Bearer {collector_token}"}

    response = await async_client.delete("/api/v1/collectors/KC-C-OTHER-99", headers=headers)
    assert response.status_code == 403
