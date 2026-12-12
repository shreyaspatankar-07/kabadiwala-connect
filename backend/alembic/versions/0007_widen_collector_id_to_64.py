"""Widen collector_id columns from VARCHAR(32) to VARCHAR(64) across core tables.

Revision ID: 0007_widen_collector_id_to_64
Revises: 0006_pickup_customer_name
Create Date: 2026-12-13 01:15:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import context, op

revision: str = "0007_widen_collector_id_to_64"
down_revision: str | None = "0006_pickup_customer_name"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_TABLES = (
    ("collectors", False),
    ("transactions", False),
    ("ledger_entries", False),
    ("sync_queue", False),
    ("users", True),
    ("ml_training_samples", False),
)


def _has_collector_id(inspector: sa.Inspector | None, table_name: str) -> bool:
    if inspector is None:
        return True
    if not inspector.has_table(table_name):
        return False
    columns = {col["name"] for col in inspector.get_columns(table_name)}
    return "collector_id" in columns


def upgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    for table_name, nullable in _TABLES:
        if not _has_collector_id(inspector, table_name):
            continue
        op.alter_column(
            table_name,
            "collector_id",
            existing_type=sa.String(length=32),
            type_=sa.String(length=64),
            existing_nullable=nullable,
            nullable=nullable,
        )


def downgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    for table_name, nullable in _TABLES:
        if not _has_collector_id(inspector, table_name):
            continue
        op.alter_column(
            table_name,
            "collector_id",
            existing_type=sa.String(length=64),
            type_=sa.String(length=32),
            existing_nullable=nullable,
            nullable=nullable,
        )