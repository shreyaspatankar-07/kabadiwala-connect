"""API v1 master router aggregating all sub-routers."""

from fastapi import APIRouter

from app.api.v1.auth import router as auth_router
from app.api.v1.collectors import router as collectors_router
from app.api.v1.compliance import router as compliance_router
from app.api.v1.handover import router as handover_router
from app.api.v1.ledger import router as ledger_router
from app.api.v1.lots import router as lots_router
from app.api.v1.matching import router as matching_router
from app.api.v1.materials import router as materials_router
from app.api.v1.ml import router as ml_router
from app.api.v1.pickup import pickups_alias_router, router as pickup_router
from app.api.v1.prices import router as prices_router
from app.api.v1.recyclers import router as recyclers_router
from app.api.v1.safety import router as safety_router
from app.api.v1.sync import router as sync_router
from app.api.v1.verify import router as verify_router
from app.api.v1.voice import router as voice_router

api_v1_router = APIRouter(prefix="/api/v1")

api_v1_router.include_router(auth_router)
api_v1_router.include_router(materials_router)
api_v1_router.include_router(recyclers_router)
api_v1_router.include_router(prices_router)
api_v1_router.include_router(lots_router)
api_v1_router.include_router(ledger_router)
api_v1_router.include_router(sync_router)
api_v1_router.include_router(matching_router)
api_v1_router.include_router(handover_router)
api_v1_router.include_router(verify_router)
api_v1_router.include_router(ml_router)
api_v1_router.include_router(safety_router)
api_v1_router.include_router(collectors_router)
api_v1_router.include_router(compliance_router)
api_v1_router.include_router(pickup_router)
api_v1_router.include_router(pickups_alias_router)
api_v1_router.include_router(voice_router)
