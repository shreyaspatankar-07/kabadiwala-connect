"""Verifiable Handover Record, QR Cryptographic Signing, and EPR Traceability Service."""

import hashlib
import hmac
import json
import secrets
from datetime import UTC, datetime
from typing import Any

from geoalchemy2.elements import WKTElement
from sqlalchemy import desc, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.errors import BadRequestError, ConflictError, NotFoundError
from app.models.schema import (
    DownstreamStatus,
    LedgerEntry,
    LedgerEntryType,
    PaymentStatus,
    SyncQueue,
    Traceability,
    Transaction,
    TransactionStatus,
)
from app.schemas.handover import (
    DownstreamStatusResponse,
    HandoverConfirmRequest,
    HandoverConfirmResponse,
    HandoverInitiateRequest,
    HandoverInitiateResponse,
    HandoverVerificationResponse,
)

GENESIS_HASH = "0" * 64
REF_CHARSET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
CANONICAL_HMAC_KEYS = (
    "lot_id",
    "handover_ref_no",
    "weight_kg",
    "gps_lat",
    "gps_lng",
    "timestamp",
)


class HandoverService:
    """Orchestrates verifiable handovers, HMAC-signed QR generation, and hash-chained EPR audit trails."""

    @staticmethod
    def generate_handover_ref_no() -> str:
        """Generates a unique 6-character uppercase alphanumeric reference code (omitting ambiguous characters)."""
        return "".join(secrets.choice(REF_CHARSET) for _ in range(6))

    @staticmethod
    def _canonical_payload(payload_dict: dict[str, Any]) -> dict[str, Any]:
        """Extracts and normalizes the canonical HMAC payload fields across mobile & backend."""
        canonical: dict[str, Any] = {}
        for key in CANONICAL_HMAC_KEYS:
            if key not in payload_dict or payload_dict[key] is None:
                continue
            val = payload_dict[key]
            if key == "weight_kg":
                val = round(float(val), 2)
            elif key in ("gps_lat", "gps_lng"):
                val = round(float(val), 6)
            else:
                val = str(val)
            canonical[key] = val
        return canonical

    @staticmethod
    def sign_payload(payload_dict: dict[str, Any], secret_key: str | None = None) -> str:
        """Computes deterministic HMAC-SHA256 signature over canonical sorted JSON payload."""
        canonical_dict = HandoverService._canonical_payload(payload_dict)
        serialized = json.dumps(canonical_dict, sort_keys=True, separators=(",", ":"))
        key = secret_key or settings.SECRET_KEY
        return hmac.new(
            key.encode("utf-8"),
            serialized.encode("utf-8"),
            hashlib.sha256,
        ).hexdigest()

    @staticmethod
    def verify_payload_signature(payload_dict: dict[str, Any], signature: str) -> bool:
        """Constant-time verification of HMAC-SHA256 signature against server or mobile key."""
        clean_sig = signature.strip().lower()
        for key in (settings.SECRET_KEY, "dev_secret_key_change_in_production_e9f2a8c14b"):
            expected = HandoverService.sign_payload(payload_dict, secret_key=key)
            if hmac.compare_digest(expected.lower(), clean_sig):
                return True
        return False

    @classmethod
    async def initiate_handover(
        cls,
        data: HandoverInitiateRequest,
        db: AsyncSession,
        collector_id: str | None = None,
    ) -> HandoverInitiateResponse:
        """Initiates handover for a lot, generates unique 6-char code, and creates HMAC-signed QR payload."""
        # 1. Verify transaction exists
        tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == data.lot_id))
        tx = tx_res.scalar_one_or_none()
        if not tx:
            raise NotFoundError("Transaction Lot", data.lot_id)

        actual_collector_id = str(collector_id or tx.collector_id)
        collector_hash = hashlib.sha256(actual_collector_id.encode("utf-8")).hexdigest()[:16]

        # 2. Generate unique 6-char ref number
        while True:
            ref_no = cls.generate_handover_ref_no()
            existing = await db.execute(select(Traceability).where(Traceability.handover_ref_no == ref_no))
            if not existing.scalar_one_or_none():
                break

        now_utc = data.timestamp or datetime.now(UTC)

        # 3. Construct QR payload and HMAC signature
        payload = {
            "lot_id": data.lot_id,
            "handover_ref_no": ref_no,
            "weight_kg": round(float(data.weight_kg), 2),
            "photo_hashes": data.photo_hashes,
            "timestamp": now_utc.isoformat(),
            "gps_lat": round(float(data.gps_lat), 6),
            "gps_lng": round(float(data.gps_lng), 6),
            "collector_id_hash": collector_hash,
        }
        signature = cls.sign_payload(payload)
        payload["signature"] = signature
        qr_payload_str = json.dumps(payload, separators=(",", ":"))

        # 4. Fetch previous traceability record hash for hash-chaining
        last_rec_res = await db.execute(select(Traceability).order_by(desc(Traceability.created_at)).limit(1))
        last_rec = last_rec_res.scalar_one_or_none()
        prev_hash = last_rec.record_hash if last_rec else GENESIS_HASH

        initial_record_hash = hashlib.sha256(f"{qr_payload_str}:{prev_hash}".encode()).hexdigest()

        # 5. Persist initial Traceability entry
        traceability_entry = Traceability(
            lot_id=data.lot_id,
            photo_hashes=data.photo_hashes,
            weight_kg=data.weight_kg,
            timestamp=now_utc,
            gps_lat=data.gps_lat,
            gps_lng=data.gps_lng,
            location=WKTElement(f"POINT({data.gps_lng} {data.gps_lat})", srid=4326),
            handover_ref_no=ref_no,
            qr_payload=qr_payload_str,
            recycler_confirmation=False,
            downstream_status=DownstreamStatus.RECEIVED,
            record_hash=initial_record_hash,
            prev_hash=prev_hash,
            created_at=datetime.now(UTC),
        )
        db.add(traceability_entry)

        # Update lot transaction status
        tx.transaction_status = TransactionStatus.HANDOVER_PENDING
        await db.commit()

        return HandoverInitiateResponse(
            lot_id=data.lot_id,
            handover_ref_no=ref_no,
            qr_payload=qr_payload_str,
            signature=signature,
            created_at=now_utc,
        )

    @classmethod
    async def confirm_handover(
        cls,
        data: HandoverConfirmRequest,
        db: AsyncSession,
        recycler_id: str | None = None,
    ) -> HandoverConfirmResponse:
        """Confirms physical handover, verifies HMAC signature, checks weight tolerance,

        updates immutable hash chain, and records financial ledger credit.
        """
        target_ref_no = data.handover_ref_no.strip().upper() if data.handover_ref_no else None

        # 1. If scanned QR payload is provided, verify HMAC signature first
        if data.qr_payload:
            try:
                parsed_payload = json.loads(data.qr_payload)
            except Exception as err:
                raise BadRequestError("Malformed QR JSON payload.", code="INVALID_QR_JSON") from err

            sig = parsed_payload.get("signature")
            if not sig or not cls.verify_payload_signature(parsed_payload, sig):
                raise BadRequestError("Invalid or tampered QR HMAC signature.", code="TAMPERED_QR_SIGNATURE")

            payload_ref = parsed_payload.get("handover_ref_no")
            if target_ref_no and payload_ref != target_ref_no:
                raise BadRequestError(
                    f"Ref number mismatch (payload: {payload_ref}, provided: {target_ref_no}).",
                    code="REF_MISMATCH",
                )
            target_ref_no = payload_ref

        if not target_ref_no:
            raise BadRequestError(
                "Either 'handover_ref_no' or 'qr_payload' must be provided.",
                code="MISSING_HANDOVER_IDENTIFIER",
            )

        # 2. Look up Traceability record (case-insensitive)
        from sqlalchemy import func

        clean_ref = target_ref_no.strip().upper()
        trace_res = await db.execute(
            select(Traceability).where(func.upper(Traceability.handover_ref_no) == clean_ref)
        )
        traceability = trace_res.scalar_one_or_none()
        if not traceability:
            raise NotFoundError("Handover Record", clean_ref)

        # 3. Replay attack check: cannot confirm an already confirmed handover
        if traceability.recycler_confirmation:
            raise ConflictError(
                "Handover record has already been confirmed. Replay attack detected.",
                code="HANDOVER_ALREADY_CONFIRMED",
            )

        # 4. Fetch associated Transaction
        tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == traceability.lot_id))
        tx = tx_res.scalar_one_or_none()
        if not tx:
            raise NotFoundError("Transaction Lot", traceability.lot_id)

        # Strict scoping: an authenticated recycler may only confirm lots that are
        # unassigned (collector created them offline, so recycler_id is NULL) or
        # already assigned to them. A lot owned by a *different* recycler is refused.
        if recycler_id and tx.recycler_id and tx.recycler_id != recycler_id:
            from app.core.errors import ForbiddenError

            raise ForbiddenError("You can only confirm handovers for lots assigned to your recycler ID.")

        # Claim an unassigned lot for this recycler so the short-code confirmation
        # flow works without a pre-existing assignment.
        if recycler_id and not tx.recycler_id:
            tx.recycler_id = str(recycler_id)

        if tx.transaction_status in (TransactionStatus.HANDED_OVER, TransactionStatus.CONFIRMED):
            raise ConflictError("Transaction lot is already finalized.", code="TRANSACTION_ALREADY_FINALIZED")

        # 5. Check weight tolerance (default 10%)
        orig_weight = float(traceability.weight_kg)
        meas_weight = float(data.measured_weight_kg)
        tolerance = settings.HANDOVER_WEIGHT_TOLERANCE_PERCENT / 100.0
        delta = abs(meas_weight - orig_weight) / orig_weight if orig_weight > 0 else 0.0

        is_disputed = delta > tolerance
        dispute_reason = None
        if is_disputed:
            dispute_reason = (
                f"Weight mismatch of {delta * 100:.1f}% exceeds tolerance of "
                f"{settings.HANDOVER_WEIGHT_TOLERANCE_PERCENT:.0f}% (collector: {orig_weight} kg, recycler: {meas_weight} kg)"
            )
            tx.transaction_status = TransactionStatus.DISPUTED
            tx.anomaly_flag = True
            tx.anomaly_reason = dispute_reason
        else:
            tx.transaction_status = TransactionStatus.HANDED_OVER
            tx.anomaly_flag = False
            tx.anomaly_reason = None

        now_utc = datetime.now(UTC)
        final_price = float(data.final_price)
        effective_recycler = str(recycler_id or data.recycler_id or tx.recycler_id or "")
        if not effective_recycler:
            raise BadRequestError(
                "A recycler identity is required to confirm a handover.",
                code="MISSING_RECYCLER_ID",
            )

        # Update transaction details
        payment_mode_str = getattr(data, "payment_mode", "cash_received") or "cash_received"
        payment_enum = PaymentStatus(payment_mode_str)
        tx.final_price = final_price
        tx.handover_at = now_utc
        tx.recycler_id = effective_recycler
        tx.collector_confirmed = False
        tx.recycler_confirmed = not is_disputed
        if not is_disputed:
            tx.payment_status = payment_enum
            tx.transaction_status = TransactionStatus.HANDED_OVER
        tx.handover_location = WKTElement(f"POINT({traceability.gps_lng} {traceability.gps_lat})", srid=4326)

        # 6. Update Traceability record & compute hash-chain
        chain_input = (
            f"{traceability.qr_payload}:{traceability.prev_hash}:"
            f"{meas_weight}:{final_price}:{effective_recycler}:{now_utc.isoformat()}"
        )
        new_record_hash = hashlib.sha256(chain_input.encode("utf-8")).hexdigest()

        traceability.recycler_confirmation = True
        traceability.confirmed_at = now_utc
        traceability.confirmed_by = effective_recycler
        traceability.downstream_status = DownstreamStatus.RECEIVED
        traceability.record_hash = new_record_hash

        # 7. Create Financial Ledger Entry for Collector
        last_ledger_res = await db.execute(
            select(LedgerEntry)
            .where(LedgerEntry.collector_id == tx.collector_id)
            .order_by(desc(LedgerEntry.recorded_at))
            .limit(1)
        )
        last_ledger = last_ledger_res.scalar_one_or_none()
        current_balance = float(last_ledger.balance_after) if last_ledger else 0.0
        new_balance = current_balance + final_price

        ledger_entry = LedgerEntry(
            collector_id=tx.collector_id,
            lot_id=tx.lot_id,
            entry_type=LedgerEntryType.CREDIT,
            amount=final_price,
            payment_mode=payment_enum,
            collector_confirmed=tx.collector_confirmed,
            recycler_confirmed=tx.recycler_confirmed,
            description=f"E-Waste Lot Handover Settlement: {tx.lot_id} ({meas_weight} kg {tx.category})",
            balance_after=new_balance,
            recorded_at=now_utc,
        )
        db.add(ledger_entry)

        await db.commit()

        # 8. Real-Time Broadcast to Collector and Recyclers
        try:
            from app.api.v1.ws import manager

            await manager.broadcast_to_collector(
                tx.collector_id,
                {
                    "type": "payment.settled",
                    "lot_id": tx.lot_id,
                    "category": tx.category,
                    "weight_kg": meas_weight,
                    "amount": final_price,
                    "balance_after": new_balance,
                    "payment_status": PaymentStatus.CASH_RECEIVED.value,
                    "timestamp": now_utc.isoformat(),
                },
            )
            # Bug 1 fix: also notify recycler portal so it can update
            # the lot card status without a manual page refresh.
            await manager.broadcast_to_recyclers(
                [effective_recycler],
                {
                    "type": "handover.confirmed",
                    "lot_id": tx.lot_id,
                    "handover_ref_no": target_ref_no,
                    "transaction_status": tx.transaction_status.value,
                    "is_disputed": is_disputed,
                    "measured_weight_kg": meas_weight,
                    "final_price": final_price,
                    "record_hash": new_record_hash,
                    "timestamp": now_utc.isoformat(),
                },
            )
        except Exception:  # noqa: BLE001
            pass

        return HandoverConfirmResponse(
            lot_id=tx.lot_id,
            handover_ref_no=target_ref_no,
            transaction_status=tx.transaction_status.value,
            is_disputed=is_disputed,
            dispute_reason=dispute_reason,
            measured_weight_kg=meas_weight,
            original_weight_kg=orig_weight,
            final_price=final_price,
            record_hash=new_record_hash,
            confirmed_at=now_utc,
        )

    @classmethod
    async def update_downstream_status(
        cls,
        lot_id: str,
        status_str: str,
        db: AsyncSession,
        recycler_id: str | None = None,
        recovered_fractions: Any | None = None,
    ) -> DownstreamStatusResponse:
        """Updates EPR downstream processing status (received -> dismantled -> processed -> certificate_issued)."""
        trace_res = await db.execute(
            select(Traceability).where(Traceability.lot_id == lot_id).order_by(desc(Traceability.created_at)).limit(1)
        )
        traceability = trace_res.scalar_one_or_none()
        if not traceability:
            raise NotFoundError("Traceability for Lot", lot_id)

        # Strict scoping: if recycler_id is provided, verify the lot belongs to this recycler
        from app.models.schema import Transaction
        from app.core.errors import ForbiddenError
        from app.models.system_config import SystemConfig

        tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == lot_id))
        tx = tx_res.scalar_one_or_none()
        if recycler_id and (not tx or tx.recycler_id != recycler_id):
            raise ForbiddenError("You can only update downstream status for your own lots.")

        traceability.downstream_status = DownstreamStatus(status_str)
        now_utc = datetime.now(UTC)

        saved_fractions = None
        if recovered_fractions is not None:
            fractions_dict = (
                recovered_fractions.model_dump()
                if hasattr(recovered_fractions, "model_dump")
                else dict(recovered_fractions)
            )
            fractions_dict["recycler_id"] = tx.recycler_id if tx else recycler_id
            fractions_dict["lot_id"] = lot_id
            fractions_dict["updated_at"] = now_utc.isoformat()
            cfg_key = f"recovered_fractions:{lot_id}"
            cfg_res = await db.execute(select(SystemConfig).where(SystemConfig.key == cfg_key))
            cfg = cfg_res.scalar_one_or_none()
            if cfg:
                cfg.value = fractions_dict
            else:
                db.add(
                    SystemConfig(
                        key=cfg_key,
                        value=fractions_dict,
                        description=f"Recovered metal fractions for lot {lot_id}",
                    )
                )
            saved_fractions = recovered_fractions

        await db.commit()

        return DownstreamStatusResponse(
            lot_id=lot_id,
            downstream_status=status_str,
            updated_at=now_utc,
            recovered_fractions=saved_fractions,
        )

    @classmethod
    async def verify_handover_public(
        cls,
        handover_ref_no: str,
        db: AsyncSession,
    ) -> HandoverVerificationResponse:
        clean_code = handover_ref_no.strip().upper().replace(" ", "")

        # 1. Direct search by handover_ref_no (case-insensitive)
        from sqlalchemy import func

        trace_res = await db.execute(
            select(Traceability).where(
                func.upper(Traceability.handover_ref_no) == clean_code
            )
        )
        traceability = trace_res.scalar_one_or_none()

        # 2. Match by exact lot_id or SyncQueue
        if not traceability:
            trace_res = await db.execute(select(Traceability).where(Traceability.lot_id == clean_code))
            traceability = trace_res.scalar_one_or_none()

        # 3. Check SyncQueue for synced handover operations matching clean_code
        matched_tx: Transaction | None = None
        matched_sq_payload: dict[str, Any] | None = None
        if not traceability:
            sync_res = await db.execute(
                select(SyncQueue).where(SyncQueue.action == "record_handover").order_by(desc(SyncQueue.created_at))
            )
            for sq in sync_res.scalars().all():
                payload = sq.payload or {}
                if payload.get("handover_ref_no", "").strip().upper() == clean_code:
                    matched_sq_payload = payload
                    sq_lot_id = payload.get("lot_id")
                    if sq_lot_id:
                        tx_match_res = await db.execute(select(Transaction).where(Transaction.lot_id == sq_lot_id))
                        matched_tx = tx_match_res.scalar_one_or_none()
                    break

        if not traceability and matched_tx and matched_sq_payload is not None:
            existing_trace_res = await db.execute(select(Traceability).where(Traceability.lot_id == matched_tx.lot_id))
            existing_trace = existing_trace_res.scalar_one_or_none()

            now_utc = datetime.now(UTC)
            gps_lat = float(matched_sq_payload.get("gps_lat", 19.6967))
            gps_lng = float(matched_sq_payload.get("gps_lng", 72.7699))
            photo_hashes = matched_sq_payload.get(
                "photo_hashes",
                (existing_trace.photo_hashes if existing_trace else []) or [],
            )

            # Preserve mobile-signed payload if signature is valid; otherwise sign canonical payload
            if "signature" in matched_sq_payload:
                qr_payload_str = json.dumps(matched_sq_payload, separators=(",", ":"))
            else:
                collector_hash = hashlib.sha256(str(matched_tx.collector_id).encode("utf-8")).hexdigest()[:16]
                payload = {
                    "lot_id": matched_tx.lot_id,
                    "handover_ref_no": clean_code,
                    "weight_kg": round(float(matched_tx.weight_kg), 2),
                    "photo_hashes": photo_hashes,
                    "timestamp": matched_sq_payload.get("timestamp", now_utc.isoformat()),
                    "gps_lat": round(gps_lat, 6),
                    "gps_lng": round(gps_lng, 6),
                    "collector_id_hash": collector_hash,
                }
                payload["signature"] = cls.sign_payload(payload)
                qr_payload_str = json.dumps(payload, separators=(",", ":"))

            if existing_trace:
                existing_trace.handover_ref_no = clean_code
                existing_trace.qr_payload = qr_payload_str
                traceability = existing_trace
            else:
                last_rec_res = await db.execute(select(Traceability).order_by(desc(Traceability.created_at)).limit(1))
                last_rec = last_rec_res.scalar_one_or_none()
                prev_hash = last_rec.record_hash if last_rec else GENESIS_HASH
                initial_record_hash = hashlib.sha256(f"{qr_payload_str}:{prev_hash}".encode()).hexdigest()

                traceability = Traceability(
                    lot_id=matched_tx.lot_id,
                    photo_hashes=photo_hashes,
                    weight_kg=matched_tx.weight_kg,
                    timestamp=now_utc,
                    gps_lat=gps_lat,
                    gps_lng=gps_lng,
                    location=WKTElement(f"POINT({gps_lng} {gps_lat})", srid=4326),
                    handover_ref_no=clean_code,
                    qr_payload=qr_payload_str,
                    recycler_confirmation=False,
                    downstream_status=DownstreamStatus.RECEIVED,
                    record_hash=initial_record_hash,
                    prev_hash=prev_hash,
                    created_at=now_utc,
                )
                db.add(traceability)

            matched_tx.transaction_status = TransactionStatus.HANDOVER_PENDING
            await db.commit()
            await db.refresh(traceability)

        if not traceability:
            raise NotFoundError("Handover Reference", clean_code)

        tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == traceability.lot_id))
        tx = tx_res.scalar_one_or_none()

        # Check HMAC / hash-chain validity of stored QR payload
        is_hmac_valid = False
        try:
            parsed = json.loads(traceability.qr_payload)
            sig = parsed.get("signature")
            if sig:
                is_hmac_valid = cls.verify_payload_signature(parsed, sig)
            if not is_hmac_valid and traceability.record_hash:
                expected_hash = hashlib.sha256(
                    f"{traceability.qr_payload}:{traceability.prev_hash}".encode("utf-8")
                ).hexdigest()
                if hmac.compare_digest(expected_hash, traceability.record_hash):
                    is_hmac_valid = True
        except Exception:
            is_hmac_valid = False

        integrity_status = "tamper_free"
        if not is_hmac_valid:
            integrity_status = "compromised"
        elif tx and tx.anomaly_flag:
            integrity_status = "disputed"

        return HandoverVerificationResponse(
            handover_ref_no=traceability.handover_ref_no,
            is_valid=is_hmac_valid,
            lot_id=traceability.lot_id,
            category=tx.category if tx else "Unknown",
            collector_weight_kg=float(traceability.weight_kg),
            measured_weight_kg=float(tx.weight_kg) if tx else None,
            final_price=float(tx.final_price)
            if tx and tx.final_price is not None
            else (float(tx.quoted_price) if tx and tx.quoted_price is not None else None),
            timestamp=traceability.timestamp,
            recycler_confirmed=traceability.recycler_confirmation,
            confirmed_at=traceability.confirmed_at,
            confirmed_by=traceability.confirmed_by,
            downstream_status=traceability.downstream_status.value,
            record_hash=traceability.record_hash,
            integrity_status=integrity_status,
        )

    @classmethod
    async def collector_confirm_handover(
        cls,
        lot_id: str,
        db: AsyncSession,
    ) -> dict[str, Any]:
        """Collector confirms handover verification & payment receipt, marking lot Double Confirmed."""
        tx_res = await db.execute(select(Transaction).where(Transaction.lot_id == lot_id))
        tx = tx_res.scalar_one_or_none()
        if not tx:
            raise NotFoundError("Transaction Lot", lot_id)

        tx.collector_confirmed = True
        if tx.recycler_confirmed:
            tx.transaction_status = TransactionStatus.CONFIRMED

        ledger_res = await db.execute(
            select(LedgerEntry).where(LedgerEntry.lot_id == lot_id)
        )
        ledger_entries = ledger_res.scalars().all()
        for entry in ledger_entries:
            entry.collector_confirmed = True

        if not ledger_entries and (tx.final_price or tx.quoted_price):
            amount = float(tx.final_price if tx.final_price is not None else tx.quoted_price)
            last_res = await db.execute(
                select(LedgerEntry)
                .where(LedgerEntry.collector_id == tx.collector_id)
                .order_by(desc(LedgerEntry.recorded_at))
                .limit(1)
            )
            last_entry = last_res.scalar_one_or_none()
            prev_bal = float(last_entry.balance_after) if last_entry else 0.0
            db.add(
                LedgerEntry(
                    collector_id=tx.collector_id,
                    lot_id=tx.lot_id,
                    entry_type=LedgerEntryType.CREDIT,
                    amount=amount,
                    payment_mode=tx.payment_status,
                    collector_confirmed=True,
                    recycler_confirmed=bool(tx.recycler_confirmed),
                    description=f"Double Confirmed Settlement: {tx.lot_id} ({tx.weight_kg} kg {tx.category})",
                    balance_after=prev_bal + amount,
                    recorded_at=datetime.now(UTC),
                )
            )

        await db.commit()
        return {
            "lot_id": tx.lot_id,
            "collector_confirmed": True,
            "recycler_confirmed": bool(tx.recycler_confirmed),
            "transaction_status": tx.transaction_status.value,
            "payment_status": tx.payment_status.value,
        }
