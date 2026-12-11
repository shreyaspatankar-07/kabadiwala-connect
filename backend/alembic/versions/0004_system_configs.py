"""Add system_configs table with dynamic fraud thresholds.

Revision ID: 0004_system_configs
Revises: 0003_pickup_requests
Create Date: 2026-10-18 10:45:00.000000

"""

from collections.abc import Sequence
import json

import sqlalchemy as sa
from alembic import context, op
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = "0004_system_configs"
down_revision: str | None = "0003_pickup_requests"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    # 1. Create system_configs table if not already present
    table_exists = inspector is not None and inspector.has_table("system_configs")
    if not table_exists:
        op.create_table(
            "system_configs",
            sa.Column("key", sa.String(length=128), nullable=False),
            sa.Column("value", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
            sa.Column("description", sa.Text(), nullable=True),
            sa.PrimaryKeyConstraint("key"),
        )

    # 2. Seed initial configuration payload idempotently (compatible with both online & --sql modes)
    initial_payload = json.dumps(
        {
            "velocity_burst_seconds": 120,
            "max_gps_jump_km": 50.0,
            "weight_tolerance_percent": 10.0,
        }
    )
    description = "Dynamic thresholds for the Isolation Forest and deterministic fraud guards"
    op.execute(
        f"INSERT INTO system_configs (key, value, description) "
        f"VALUES ('fraud_thresholds', '{initial_payload}'::jsonb, '{description}') "
        f"ON CONFLICT (key) DO NOTHING;"
    )


def downgrade() -> None:
    op.drop_table("system_configs")
