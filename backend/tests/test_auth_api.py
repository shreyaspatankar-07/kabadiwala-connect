"""Tests for Authentication endpoints (OTP, PIN, Email/Password, Roles)."""

import pytest
from httpx import AsyncClient


@pytest.mark.asyncio
async def test_otp_request_and_verify(async_client: AsyncClient):
    # 1. Request OTP
    req_resp = await async_client.post(
        "/api/v1/auth/otp/request",
        json={"phone": "+919811122233", "language": "mr"},
    )
    assert req_resp.status_code == 200
    data = req_resp.json()
    assert data["status"] == "otp_sent"
    assert data["mock_otp"] == "123456"

    # 2. Verify OTP
    verify_resp = await async_client.post(
        "/api/v1/auth/otp/verify",
        json={
            "phone": "+919811122233",
            "otp": "123456",
            "operating_area": "Pune",
        },
    )
    assert verify_resp.status_code == 200
    verify_data = verify_resp.json()
    assert "access_token" in verify_data
    assert verify_data["role"] == "collector"
    assert verify_data["collector_id"].startswith("KC-C-")
    assert verify_data["has_pin"] is False

    # 3. Verify /auth/me
    token = verify_data["access_token"]
    me_resp = await async_client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert me_resp.status_code == 200
    me_data = me_resp.json()
    assert me_data["phone"] == "+919811122233"
    assert me_data["role"] == "collector"


@pytest.mark.asyncio
async def test_pin_setup_and_login(async_client: AsyncClient, test_collector):
    _, token = test_collector
    headers = {"Authorization": f"Bearer {token}"}

    # 1. Setup PIN
    setup_resp = await async_client.post(
        "/api/v1/auth/pin/setup",
        headers=headers,
        json={"pin": "4321"},
    )
    assert setup_resp.status_code == 200
    assert setup_resp.json() == {"status": "pin_set"}

    # 2. Login with PIN
    login_resp = await async_client.post(
        "/api/v1/auth/pin/login",
        json={"phone": "+919876543210", "pin": "4321"},
    )
    assert login_resp.status_code == 200
    data = login_resp.json()
    assert data["role"] == "collector"
    assert data["has_pin"] is True

    # 3. Invalid PIN fails
    fail_resp = await async_client.post(
        "/api/v1/auth/pin/login",
        json={"phone": "+919876543210", "pin": "9999"},
    )
    assert fail_resp.status_code == 401


@pytest.mark.asyncio
async def test_email_register_and_login(async_client: AsyncClient):
    # 1. Register recycler user
    reg_resp = await async_client.post(
        "/api/v1/auth/register",
        json={
            "email": "testrecycler@kabadiwala.in",
            "password": "securepassword123",
            "role": "recycler",
            "recycler_id": "REC-TEST-REG",
        },
    )
    assert reg_resp.status_code == 201
    assert reg_resp.json()["role"] == "recycler"

    # 2. Login with email
    login_resp = await async_client.post(
        "/api/v1/auth/login",
        json={
            "email": "testrecycler@kabadiwala.in",
            "password": "securepassword123",
        },
    )
    assert login_resp.status_code == 200
    assert "access_token" in login_resp.json()

    # 3. Bad password fails
    bad_resp = await async_client.post(
        "/api/v1/auth/login",
        json={
            "email": "testrecycler@kabadiwala.in",
            "password": "wrongpassword",
        },
    )
    assert bad_resp.status_code == 401


@pytest.mark.asyncio
async def test_public_user_registration_and_hardcoded_logins(async_client: AsyncClient):
    # 1. Register Public citizen user
    pub_resp = await async_client.post(
        "/api/v1/auth/register",
        json={
            "email": "citizen_test@kabadiwala.in",
            "password": "mypassword123",
            "role": "public",
            "name": "Rohan Deshmukh",
            "phone": "+919988776655",
            "address": "Shivaji Nagar, Pune",
        },
    )
    assert pub_resp.status_code == 201
    pub_data = pub_resp.json()
    assert pub_data["role"] == "public"
    assert pub_data["name"] == "Rohan Deshmukh"

    # 2. Hardcoded Recycler login (only REC-A / REC-B / REC-C)
    legacy_resp = await async_client.post(
        "/api/v1/auth/login",
        json={
            "email": "recycler@ecorecycle.in",
            "password": "recycler123",
        },
    )
    assert legacy_resp.status_code == 401

    rec_resp = await async_client.post(
        "/api/v1/auth/login",
        json={
            "email": "recycler-a@kabadiwaconnect.xyz",
            "password": "recycler123",
        },
    )
    assert rec_resp.status_code == 200
    rec_data = rec_resp.json()
    assert rec_data["role"] == "recycler"
    assert rec_data["name"] == "Authorized Recycler A"
    assert "access_token" in rec_data

    # 3. Hardcoded Admin login
    adm_resp = await async_client.post(
        "/api/v1/auth/login",
        json={
            "email": "admin@jnarddc.gov.in",
            "password": "admin123",
        },
    )
    assert adm_resp.status_code == 200
    adm_data = adm_resp.json()
    assert adm_data["role"] == "admin"
    assert "access_token" in adm_data


@pytest.mark.asyncio
async def test_login_returns_real_name_for_legacy_account_without_name(
    async_client: AsyncClient, db_session
):
    """Legacy rows with no stored name derive a clean name from the email prefix."""
    from app.core.security import hash_password
    from app.models.schema import User, UserRole

    db_session.add(
        User(
            email="shreyaspatankar300@gmail.com",
            name=None,
            hashed_password=hash_password("mysecretpass"),
            role=UserRole.PUBLIC,
        )
    )
    await db_session.commit()

    resp = await async_client.post(
        "/api/v1/auth/login",
        json={"email": "shreyaspatankar300@gmail.com", "password": "mysecretpass"},
    )
    assert resp.status_code == 200
    data = resp.json()
    assert data["role"] == "public"
    assert data["email"] == "shreyaspatankar300@gmail.com"
    assert data["name"] == "Shreyaspatankar"
    assert "Sunita" not in (data["name"] or "")


@pytest.mark.asyncio
async def test_register_and_login_preserve_custom_name_and_email(async_client: AsyncClient):
    reg = await async_client.post(
        "/api/v1/auth/register",
        json={
            "email": "shreyaspatankar300@gmail.com",
            "password": "mysecretpass",
            "role": "public",
            "name": "Shreyas Patankar",
        },
    )
    assert reg.status_code == 201
    reg_data = reg.json()
    assert reg_data["name"] == "Shreyas Patankar"
    assert reg_data["email"] == "shreyaspatankar300@gmail.com"

    login = await async_client.post(
        "/api/v1/auth/login",
        json={"email": "shreyaspatankar300@gmail.com", "password": "mysecretpass"},
    )
    assert login.status_code == 200
    login_data = login.json()
    assert login_data["name"] == "Shreyas Patankar"
    assert login_data["email"] == "shreyaspatankar300@gmail.com"


@pytest.mark.asyncio
async def test_register_without_name_derives_clean_display_name(async_client: AsyncClient):
    reg = await async_client.post(
        "/api/v1/auth/register",
        json={
            "email": "shreyas.patankar@gmail.com",
            "password": "mysecretpass",
            "role": "public",
        },
    )
    assert reg.status_code == 201
    data = reg.json()
    assert data["name"] == "Shreyas Patankar"
    assert data["email"] == "shreyas.patankar@gmail.com"
