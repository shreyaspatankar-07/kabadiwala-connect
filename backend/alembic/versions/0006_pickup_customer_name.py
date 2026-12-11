"""Add customer_name to pickup_requests so collectors see the citizen's name.

Revision ID: 0006_pickup_customer_name
Revises: 0005_sync_schema_and_realtime
Create Date: 2026-12-14 12:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import context, op

# revision identifiers, used by Alembic.
revision: str = "0006_pickup_customer_name"
down_revision: str | None = "0005_sync_schema_and_realtime"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    existing_cols = (
        {c["name"] for c in inspector.get_columns("pickup_requests")} if inspector is not None else set()
    )
    if "customer_name" not in existing_cols:
        op.add_column(
            "pickup_requests",
            sa.Column("customer_name", sa.String(length=120), nullable=True),
        )


def downgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    existing_cols = (
        {c["name"] for c in inspector.get_columns("pickup_requests")} if inspector is not None else set()
    )
    if "customer_name" in existing_cols:
        op.drop_column("pickup_requests", "customer_name")
